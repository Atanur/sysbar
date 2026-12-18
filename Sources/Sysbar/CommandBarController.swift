import AppKit
import SwiftUI
import SysbarCore

/// The command bar: a shortcut opens a search under the notch (or at the top of the screen) that finds
/// apps, files, Sysbar's actions, system commands and Settings pages, does sums and conversions, and opens
/// the parts that ask for more (Translate, Currency, processes, ports) in its own place. Each part is
/// turned on or off in Settings. It takes the keyboard without bringing Sysbar forward, so window
/// commands still act on the app that was in front.
@MainActor
final class CommandBarController {
    private let preferences: Preferences
    /// Sysbar's own actions for the features turned on now, asked for at each opening.
    private let actions: () -> [CommandItem]
    private let catalog = AppCatalog()
    private let files = FileSearch()
    private let model = CommandBarModel()
    private lazy var panel = NotchPopup(
        content: NSHostingView(rootView: CommandBarView(
            model: model,
            onPick: { [weak self] in self?.run($0) },
            onHover: { [weak self] in self?.model.selection = $0 },
            onBack: { [weak self] in self?.leaveMode() },
            onAction: { [weak self] in self?.runAction($0) },
            onToggleActions: { [weak self] in self?.toggleActions() },
            onQuickApp: { [weak self] in self?.openSlot($0) },
            onToggleFolders: { [weak self] in self?.toggleFolders() },
            onLeaveScope: { [weak self] in self?.leaveFolderScope() }
        )),
        label: L("Command Bar")
    )
    private var fixedItems: [CommandItem] = []
    private var keyMonitor: Any?
    private var clickMonitors: [Any] = []
    private var shownSize: CGSize = .zero
    private(set) var isOpen = false

    var openSettings: (SettingsPage) -> Void = { _ in }
    /// Starts a countdown of the given seconds; nil while Timers are off.
    var startCountdown: ((TimeInterval) -> Void)?

    init(preferences: Preferences, actions: @escaping () -> [CommandItem]) {
        self.preferences = preferences
        self.actions = actions
        catalog.onChange = { [weak self] in self?.rebuild() }
        files.onChange = { [weak self] in self?.search() }
        model.onQueryChange = { [weak self] in self?.queryChanged() }
    }

    func toggle() {
        isOpen ? close() : open()
    }

    func open() {
        if on(.apps) { catalog.refreshIfStale() }
        model.reset()
        model.quickModifiers = (preferences.commandBarShortcut ?? .commandSpace).display.replacingOccurrences(of: "Space", with: "")
        model.quickApps = quickApps()
        model.canSearchFolders = on(.files)
        isOpen = true
        rebuild()
        guard let screen = Self.pointerScreen() else { return }
        shownSize = layoutSize
        panel.present(on: screen, size: shownSize, background: preferences.notchBackground)
        panel.makeKey()
        watchKeys()
    }

    func close() {
        guard isOpen else { return }
        isOpen = false
        files.stop()
        model.mode = nil
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        clickMonitors.forEach(NSEvent.removeMonitor)
        clickMonitors = []
        panel.dismiss()
    }

    /// The app in quick key `slot`, opened straight from its shortcut or its icon in the bar.
    func openSlot(_ slot: Int) {
        close()
        let slots = preferences.commandBarAppSlots
        guard slots.indices.contains(slot), !slots[slot].isEmpty else { return NSSound.beep() }
        let url = URL(fileURLWithPath: slots[slot])
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()) { _, error in
            guard error != nil else { return }
            DispatchQueue.main.async { NSSound.beep() }
        }
    }

    /// For screenshots: puts text in the search as if typed.
    func type(_ text: String) {
        model.query = text
    }

    /// For testing: opens ⌘K's actions for the chosen row.
    func showActionsForTesting() { toggleActions() }

    /// For testing: runs the chosen row, as Return does.
    func runSelectedForTesting() {
        if let selected = model.selected { run(selected) }
    }

    private func on(_ module: CommandModule) -> Bool { preferences.isCommandModuleOn(module) }

    // MARK: Searching

    /// Everything that can be found by name, gathered again when the apps or the features change.
    private func rebuild() {
        guard isOpen else { return }
        var items: [CommandItem] = []
        if on(.sysbar) { items += actions() + settingsItems() }
        if on(.system) { items += SystemCommand.allCases.map(\.item) }
        items += ExtensionManager.shared.commandItems()
        items += CommandBarSources.modeItems(preferences: preferences, isOn: on)
        if on(.snippets) { items += CommandBarSources.snippetItems(preferences.commandBarSnippets) }
        if on(.web) { items += CommandBarSources.linkItems(preferences.commandBarQuickLinks) }
        if on(.apps) { items += appItems() }
        fixedItems = items
        model.canSearchFolders = on(.files)
        search()
    }

    private func appItems() -> [CommandItem] {
        catalog.apps.map { app in
            CommandItem(
                id: "app:\(app.bundleID ?? app.url.path)", title: app.name, subtitle: L("Application"),
                icon: .file(app.url.resolvingSymlinksInPath()), keywords: [app.url.deletingPathExtension().lastPathComponent],
                action: .open(app.url), popularity: app.uses, section: .apps
            )
        }
    }

    /// An app's name as Finder shows it, from its path.
    private static func appName(_ path: String) -> String {
        (FileManager.default.displayName(atPath: path) as NSString).deletingPathExtension
    }

    private func settingsItems() -> [CommandItem] {
        SettingsPage.all(deviceIDs: []).filter { $0 != .findDevices && $0 != .thisMac && preferences.lists($0) }.map { page in
            CommandItem(
                id: "settings:\(page)", title: page.title, subtitle: L("Sysbar Settings"), icon: .symbol(page.symbol),
                keywords: ["settings", L("Settings")], action: .perform { [weak self] in self?.openSettings(page) }
            )
        }
    }

    private func queryChanged() {
        updateFileSearch()
        search()
    }

    /// Sends the current text, folder filter and folder scope to Spotlight.
    private func updateFileSearch() {
        guard isOpen else { return }
        files.search(fileSearchRequest())
    }

    private func fileSearchRequest() -> FileSearch.Request {
        let settings = preferences.commandBarFileSearch
        guard on(.files), !model.query.hasPrefix(":") else {
            return FileSearch.Request(text: "", foldersOnly: false, scope: nil, settings: settings)
        }
        let parsed = CommandFolderFilter.parse(model.query, toggleOn: model.foldersOnly)
        return FileSearch.Request(text: parsed.text, foldersOnly: parsed.foldersOnly, scope: model.folderScope, settings: settings)
    }

    private func search() {
        guard isOpen else { return }
        let query = model.query
        let parsed = CommandFolderFilter.parse(query, toggleOn: model.foldersOnly)
        let typedText = parsed.text
        let filesOn = on(.files) && !query.hasPrefix(":")
        let request = fileSearchRequest()
        let fileMatches = filesOn && files.request == request
        if parsed.foldersOnly, filesOn {
            searchFoldersOnly(typedText: typedText, fileMatches: fileMatches)
            return
        }
        if let scope = model.folderScope, filesOn {
            searchInside(scope: scope, typedText: typedText, fileMatches: fileMatches)
            return
        }
        let byID = Dictionary(fixedItems.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let ranked = CommandRanking.ranked(
            fixedItems.map(\.candidate), query: query, usage: preferences.commandBarUsage, aliases: preferences.commandBarAliases
        ).compactMap { byID[$0] }.map(withQuickKey)
        if typedText.isEmpty {
            model.results = emptyResults(recent: ranked)
            model.fileState = .idle
        } else {
            let typed = CommandBarSources.typedItems(
                for: query, preferences: preferences, isOn: on, startCountdown: startCountdown,
                onRates: { [weak self] in self?.search() }
            )
            let found = fileMatches ? files.results.map { CommandBarSources.fileItem($0.url, isFolder: $0.isFolder) } : []
            let fallback = on(.web) && !query.hasPrefix(":") ? [CommandBarSources.webSearchItem(query)] : []
            model.results = typed + Self.grouped(ranked + found + fallback)
            model.fileState = fileMatches ? files.state : .idle
        }
        model.hint = model.results.isEmpty ? (query.isEmpty ? L("Search apps, Sysbar's actions and system commands") : L("No matches")) : nil
        resize()
    }

    /// Folder mode shows folders and nothing else: pinned and recently used ones when nothing is typed,
    /// otherwise Spotlight's folder matches.
    private func searchFoldersOnly(typedText: String, fileMatches: Bool) {
        if typedText.isEmpty {
            let pinned = existingPinnedFolders()
            let remaining = max(preferences.commandBarFileSearch.maxResults - pinned.count, 0)
            let recent = recentFolders(limit: remaining, excluding: Set(pinned))
            let paths = pinned + recent
            model.results = paths.map { CommandBarSources.fileItem(URL(fileURLWithPath: $0), isFolder: true, foldersOnly: true) }
            model.fileState = .idle
            model.hint = model.results.isEmpty ? L("Type a folder name") : nil
        } else {
            let found = fileMatches ? files.results.map(\.url.path) : []
            let paths = CommandFileFilter.pinnedFirst(found, pinned: preferences.commandBarPinnedFolders)
            model.results = paths.map { CommandBarSources.fileItem(URL(fileURLWithPath: $0), isFolder: true, foldersOnly: true) }
            model.fileState = fileMatches ? files.state : .idle
            model.hint = model.results.isEmpty ? L("No folders") : nil
        }
        resize()
    }

    /// Inside a folder only files and folders in its path are searched.
    private func searchInside(scope: URL, typedText: String, fileMatches: Bool) {
        if typedText.isEmpty {
            model.results = []
            model.fileState = .idle
            model.hint = L("Type to search in “%@”", FileManager.default.displayName(atPath: scope.path))
        } else {
            let found = fileMatches ? files.results.map { CommandBarSources.fileItem($0.url, isFolder: $0.isFolder) } : []
            model.results = found
            model.fileState = fileMatches ? files.state : .idle
            model.hint = found.isEmpty ? L("No matches") : nil
        }
        resize()
    }

    private func existingPinnedFolders() -> [String] {
        preferences.commandBarPinnedFolders.filter { path in
            var isDirectory: ObjCBool = false
            return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) && isDirectory.boolValue
        }
    }

    /// Folders opened or searched before, latest first, for folder mode with nothing typed.
    private func recentFolders(limit: Int, excluding: Set<String>) -> [String] {
        guard limit > 0 else { return [] }
        return preferences.commandBarUsage.entries
            .filter { $0.key.hasPrefix("folder:") && !excluding.contains(String($0.key.dropFirst("folder:".count))) }
            .sorted { $0.value.last > $1.value.last }
            .compactMap { entry -> String? in
                let path = String(entry.key.dropFirst("folder:".count))
                var isDirectory: ObjCBool = false
                guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory), isDirectory.boolValue else { return nil }
                return path
            }
            .prefix(limit)
            .map { $0 }
    }

    private func toggleFolders() {
        let parsed = CommandFolderFilter.parse(model.query, toggleOn: model.foldersOnly)
        if parsed.foldersOnly {
            model.foldersOnly = false
            if CommandFolderFilter.hasPrefix(model.query) {
                model.query = parsed.text
                return
            }
        } else {
            model.foldersOnly = true
        }
        updateFileSearch()
        search()
    }

    private func enterFolder(_ url: URL) {
        preferences.commandBarUsage = preferences.commandBarUsage.recording("folder:\(url.path)", query: model.query)
        model.actions = nil
        model.folderFilterBeforeEntering.append(model.foldersOnly)
        model.folderScopes.append(url)
        model.foldersOnly = false
        let hadQuery = !model.query.isEmpty
        model.query = ""
        model.focusSearch()
        if !hadQuery {
            updateFileSearch()
            search()
        }
        resize()
    }

    private func leaveFolderScope() {
        guard !model.folderScopes.isEmpty else { return }
        model.actions = nil
        model.folderScopes.removeLast()
        if let restore = model.folderFilterBeforeEntering.popLast() { model.foldersOnly = restore }
        let hadQuery = !model.query.isEmpty
        model.query = ""
        model.focusSearch()
        if !hadQuery {
            updateFileSearch()
            search()
        }
        resize()
    }

    /// With nothing typed: what was used lately. The quick keys' apps sit beside the search field.
    /// The profiles first, the ones chosen most and latest at the top, then what was used before.
    private func emptyResults(recent: [CommandItem]) -> [CommandItem] {
        let usage = preferences.commandBarUsage
        let now = Date()
        let profiles = fixedItems.enumerated().filter { $0.element.section == .profiles }.sorted { left, right in
            let (l, r) = (usage.boost(left.element.id, now: now), usage.boost(right.element.id, now: now))
            return l != r ? l > r : left.offset < right.offset
        }.map(\.element)
        return profiles + recent.filter { $0.section != .profiles }.map { item -> CommandItem in
            var item = item
            item.section = .recent
            return item
        }
    }

    /// The apps on the quick keys, in order, for the icons beside the search field.
    private func quickApps() -> [CommandBarModel.QuickApp] {
        preferences.commandBarAppSlots.enumerated().compactMap { slot, path in
            guard !path.isEmpty, FileManager.default.fileExists(atPath: path) else { return nil }
            let name = FileManager.default.displayName(atPath: path)
            return CommandBarModel.QuickApp(
                slot: slot, url: URL(fileURLWithPath: path), name: name.hasSuffix(".app") ? String(name.dropLast(4)) : name
            )
        }
    }

    /// The rows kept in their order inside each section, and the sections in the order their best row came.
    private static func grouped(_ items: [CommandItem]) -> [CommandItem] {
        var order: [CommandSection] = []
        var groups: [CommandSection: [CommandItem]] = [:]
        for item in items {
            if groups[item.section] == nil { order.append(item.section) }
            groups[item.section, default: []].append(item)
        }
        return order.flatMap { groups[$0] ?? [] }
    }

    /// The row with the quick key that opens it, when its app is on one.
    private func withQuickKey(_ item: CommandItem) -> CommandItem {
        guard item.isApp, let path = item.fileURL?.path,
              let slot = preferences.commandBarAppSlots.firstIndex(of: path) else { return item }
        var item = item
        item.quickKey = slot + 1
        return item
    }


    private static func pointerScreen() -> NSScreen? {
        let pointer = NSEvent.mouseLocation
        return NSScreen.screens.first { $0.frame.contains(pointer) } ?? NSScreen.main
    }

    private var layoutSize: CGSize {
        if let mode = model.mode { return CommandBarLayout.size(modeHeight: mode.height) }
        let headers = zip(model.results, [nil] + model.results.map(Optional.some)).filter { $0.section != $1?.section }.count
        return CommandBarLayout.size(
            rows: model.results.count, headers: headers, hint: model.hint != nil, actions: model.actions?.count ?? 0
        )
    }

    private func resize() {
        let size = layoutSize
        guard isOpen, size != shownSize, let screen = panel.screen ?? Self.pointerScreen() else { return }
        shownSize = size
        panel.present(on: screen, size: size, background: preferences.notchBackground)
    }

    // MARK: Running

    private func run(_ item: CommandItem) {
        if item.needsConfirmation, model.confirming != item.id {
            model.confirming = item.id
            return
        }
        if item.counts {
            preferences.commandBarUsage = preferences.commandBarUsage.recording(item.id, query: model.query)
        }
        switch item.action {
        case .mode(let make):
            return enter(make())
        case .search(let text):
            model.query = text
            return
        default:
            break
        }
        close()
        switch item.action {
        case .open(let url):
            if url.pathExtension == "app" {
                NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()) { _, error in
                    guard error != nil else { return }
                    DispatchQueue.main.async { NSSound.beep() }
                }
            } else if !NSWorkspace.shared.open(url) {
                NSSound.beep()
            }
        case .openURL(let url):
            if !NSWorkspace.shared.open(url) { NSSound.beep() }
        case .system(let command):
            command.run()
        case .copy(let text):
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
        case .type(let text):
            // After the panel has let go of the keyboard, so the text goes where the cursor was.
            let value = text()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { TextInserter.insert(value) }
        case .perform(let work):
            // After the panel has let go of the keyboard, so a window command finds the front window.
            DispatchQueue.main.async { work() }
        case .mode, .search:
            break
        }
    }

    private func enter(_ mode: CommandMode) {
        mode.close = { [weak self] in self?.close() }
        mode.back = { [weak self] in self?.leaveMode() }
        files.stop()
        model.mode = mode
        resize()
        mode.start()
    }

    private func leaveMode() {
        model.mode = nil
        model.focusSearch()
        rebuild()
        resize()
    }

    // MARK: Actions on a row

    /// ⌘K: what can be done with the chosen row besides running it, in a panel at the bar's lower right.
    private func toggleActions() {
        if model.actions != nil {
            model.actions = nil
            return resize()
        }
        guard let item = model.selected else { return NSSound.beep() }
        var actions = [CommandAction(id: "run", title: model.verb(for: item), symbol: "return", keys: "↩") { [weak self] in self?.run(item) }]
        if let url = item.fileURL {
            actions.append(CommandAction(id: "finder", title: L("Show in Finder"), symbol: "folder", keys: "⌘↩") { [weak self] in
                self?.close()
                NSWorkspace.shared.activateFileViewerSelecting([url])
            })
            actions.append(CommandAction(id: "path", title: L("Copy Path"), symbol: "doc.on.doc") { [weak self] in
                self?.close()
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(url.path, forType: .string)
            })
        }
        if item.isFolder, let url = item.fileURL {
            let path = url.path
            let pinned = preferences.commandBarPinnedFolders.contains(path)
            actions.append(CommandAction(id: "enter", title: L("Search Inside"), symbol: "magnifyingglass") { [weak self] in
                self?.enterFolder(url)
            })
            actions.append(CommandAction(id: "parent", title: L("Reveal Parent"), symbol: "folder") { [weak self] in
                self?.close()
                NSWorkspace.shared.activateFileViewerSelecting([url.deletingLastPathComponent()])
            })
            actions.append(CommandAction(id: "pin", title: pinned ? L("Unpin Folder") : L("Pin Folder"), symbol: "pin", isOn: pinned) { [weak self] in
                guard let self else { return }
                if pinned {
                    self.preferences.commandBarPinnedFolders.removeAll { $0 == path }
                } else if !self.preferences.commandBarPinnedFolders.contains(path) {
                    self.preferences.commandBarPinnedFolders.append(path)
                }
                self.search()
            })
            actions.append(CommandAction(id: "move", title: L("Move Finder Selection Here"), symbol: "tray.and.arrow.down") { [weak self] in
                self?.close()
                FinderSelectionReader.read { urls in
                    guard !urls.isEmpty else {
                        NSSound.beep()
                        return
                    }
                    let outcome = FolderMove.move(urls, into: url)
                    if !outcome.failed.isEmpty || outcome.moved.isEmpty { NSSound.beep() }
                }
            })
        }
        if item.isApp, let url = item.fileURL {
            for slot in 0..<Preferences.appSlotCount {
                let current = preferences.commandBarAppSlots[slot]
                let assigned = current == url.path
                let key = "\(model.quickModifiers)\(slot + 1)"
                // A key that opens another app says which, as choosing it takes the key from that app.
                let title = if assigned {
                    L("Remove from %@", key)
                } else if !current.isEmpty {
                    L("Open with %1$@ instead of %2$@", key, Self.appName(current))
                } else {
                    L("Open with %@", key)
                }
                actions.append(CommandAction(
                    id: "slot\(slot)", title: title,
                    symbol: "\(slot + 1).square", keys: "\(model.quickModifiers)\(slot + 1)", isOn: assigned
                ) { [weak self] in self?.assign(assigned ? nil : url, slot: slot) })
            }
        }
        if item.counts {
            let hasAlias = preferences.commandBarAliases.values.contains(item.id)
            actions.append(CommandAction(id: "alias", title: hasAlias ? L("Change Alias…") : L("Set Alias…"), symbol: "character.cursor.ibeam") { [weak self] in
                guard let self else { return }
                self.enter(AliasMode(preferences: self.preferences, commandID: item.id, commandTitle: item.title))
            })
        }
        if item.counts, preferences.commandBarUsage.entries[item.id] != nil {
            actions.append(CommandAction(id: "forget", title: L("Remove from Recent"), symbol: "clock.badge.xmark") { [weak self] in
                guard let self else { return }
                self.preferences.commandBarUsage = self.preferences.commandBarUsage.forgetting(item.id)
                self.search()
            })
        }
        model.actions = actions
        model.actionSelection = 0
        resize()
    }

    private func runAction(_ action: CommandAction) {
        model.actions = nil
        resize()
        action.run()
    }


    /// Puts the app on quick key `slot`, or takes the slot's app off it with nil.
    private func assign(_ url: URL?, slot: Int) {
        var slots = preferences.commandBarAppSlots
        // One app per slot, and each app in one slot.
        if let url { for index in slots.indices where slots[index] == url.path { slots[index] = "" } }
        slots[slot] = url?.path ?? ""
        preferences.commandBarAppSlots = slots
        model.quickApps = quickApps()
        search()
    }

    // MARK: Keys and clicks

    private func watchKeys() {
        if keyMonitor == nil {
            keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                MainActor.assumeIsolated { self?.handle(event) ?? false } ? nil : event
            }
        }
        guard clickMonitors.isEmpty else { return }
        let mask: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.close() }
        }) { clickMonitors.append(monitor) }
        if let monitor = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self] event in
            MainActor.assumeIsolated {
                // A click in the bar or in its ⌘K menu keeps it open.
                guard let self, event.window !== self.panel, event.window?.level != .popUpMenu else { return }
                self.close()
            }
            return event
        }) { clickMonitors.append(monitor) }
    }

    /// Escape, the arrows, Return and ⌘K; everything else goes to the focused field.
    private func handle(_ event: NSEvent) -> Bool {
        guard isOpen, event.window === panel else { return false }
        if (panel.firstResponder as? NSTextView)?.hasMarkedText() == true { return false }
        if let mode = model.mode {
            if event.keyCode == 53 {
                if mode.handleEscape() { return true }
                leaveMode()
                return true
            }
            return mode.handle(event)
        }
        let chord = CommandMode.chord(event)
        // The quick keys work only while the bar is open: its own modifiers with 1 to 5.
        let quickModifiers = NSEvent.ModifierFlags(rawValue: (preferences.commandBarShortcut ?? .commandSpace).modifiers)
        if chord == quickModifiers, let slot = ShelfHotKeys.digitKeyCodes.firstIndex(of: event.keyCode) {
            openSlot(slot)
            return true
        }
        if let actions = model.actions {
            switch event.keyCode {
            case 53: toggleActions()
            case 40 where chord == .command: toggleActions()
            case 125: model.actionSelection = min(model.actionSelection + 1, actions.count - 1)
            case 126: model.actionSelection = max(model.actionSelection - 1, 0)
            case 36, 76: if actions.indices.contains(model.actionSelection) { runAction(actions[model.actionSelection]) }
            default: return true
            }
            return true
        }
        if event.keyCode == 53, model.folderScope != nil {
            leaveFolderScope()
            return true
        }
        switch event.keyCode {
        case 53:
            close()
        case 125:
            model.move(by: 1)
        case 126:
            model.move(by: -1)
        case 40 where chord == .command:
            toggleActions()
        case 36, 76:
            guard let selected = model.selected else {
                NSSound.beep()
                return true
            }
            if chord == .command, let url = selected.fileURL {
                close()
                NSWorkspace.shared.activateFileViewerSelecting([url])
            } else {
                run(selected)
            }
        default:
            return false
        }
        return true
    }
}

/// What the panel shows: the search, its results, which is chosen, and a mode when one is open.
@MainActor
final class CommandBarModel: ObservableObject {
    @Published var query = "" {
        didSet { if query != oldValue { selection = 0; confirming = nil; actions = nil; onQueryChange() } }
    }
    @Published var results: [CommandItem] = [] {
        didSet { selection = min(selection, max(results.count - 1, 0)) }
    }
    @Published var selection = 0 {
        didSet { if selection != oldValue { confirming = nil; actions = nil } }
    }
    /// The row waiting for Return a second time, for a command that cannot be taken back.
    @Published var confirming: String?
    /// A line in place of the list: what to type, or that nothing matches.
    @Published var hint: String?
    @Published var mode: CommandMode?
    /// ⌘K's actions for the chosen row, while their panel is open.
    @Published var actions: [CommandAction]?
    @Published var actionSelection = 0
    @Published var fileState = FileSearch.State.idle
    /// The folder toggle in the search line: folders only until turned off.
    @Published var foldersOnly = false
    /// Folders entered with "Search Inside"; the last one is the current scope. Escape pops one.
    @Published var folderScopes: [URL] = []
    /// Whether the Files module is on, so the folder toggle is shown.
    @Published var canSearchFolders = false
    /// Restores folder mode when a folder scope is left, one per entry.
    var folderFilterBeforeEntering: [Bool] = []
    /// Counts the times the search field should take the keyboard: each opening, and back from a mode.
    @Published private(set) var presentations = 0
    var onQueryChange: () -> Void = {}

    var selected: CommandItem? { results.indices.contains(selection) ? results[selection] : nil }
    /// The modifiers the quick keys are held with, as glyphs: "⌥".
    var quickModifiers = "⌥"

    var folderScope: URL? { folderScopes.last }
    var foldersOnlyActive: Bool {
        CommandFolderFilter.parse(query, toggleOn: foldersOnly).foldersOnly
    }

    /// An app on a quick key, shown as an icon beside the search field.
    struct QuickApp: Identifiable {
        let slot: Int
        let url: URL
        let name: String
        var id: Int { slot }
    }

    @Published var quickApps: [QuickApp] = []

    func verb(for item: CommandItem) -> String {
        if item.isFolder { return L("Open in Finder") }
        return switch item.action {
        case .open, .openURL, .mode: L("Open")
        case .copy: L("Copy")
        case .type: L("Type")
        case .search: L("Search")
        case .system, .perform: L("Run")
        }
    }

    func reset() {
        mode = nil
        actions = nil
        query = ""
        selection = 0
        confirming = nil
        foldersOnly = false
        folderScopes = []
        folderFilterBeforeEntering = []
        presentations += 1
    }

    func focusSearch() { presentations += 1 }

    func move(by step: Int) {
        guard !results.isEmpty else { return }
        selection = min(max(selection + step, 0), results.count - 1)
    }
}
