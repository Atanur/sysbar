import AppKit
import os
import SysbarCore

/// The extensions on this Mac: the ones installed in Sysbar's folder and the folders loaded for
/// development. It runs the ones turned on, reloads a development folder when a file in it changes,
/// keeps each one's log, and hands their commands to the Command Bar.
@MainActor
final class ExtensionManager: ObservableObject {
    static let shared = ExtensionManager()

    struct Entry: Identifiable {
        /// The manifest's id, or the folder's path when its manifest can't be read.
        let id: String
        let folder: URL
        /// Loaded from a folder of its own for development, rather than installed.
        let isDeveloper: Bool
        let manifest: ExtensionManifest?
        let script: String?
        /// Why it can't run, in words for the one writing it.
        let problem: String?
    }

    @Published private(set) var entries: [Entry] = []
    @Published private(set) var logs: [String: [ExtensionLogLine]] = [:]
    @Published private(set) var commands: [String: [ExtensionCommand]] = [:]
    /// What each running extension shows beside the notch, by id.
    @Published private(set) var islands: [String: ExtensionIslandValue] = [:]
    /// The running extensions that have a part on the Extensions tab.
    @Published private(set) var panelIDs: Set<String> = []
    /// What each one's part shows, from its last render.
    @Published private(set) var panels: [String: Result<[ExtensionPanelSection], ExtensionPanelError>] = [:]
    /// What each extension was allowed, by id: having an entry is being on.
    @Published private(set) var grants: [String: Set<ExtensionPermission>]

    private var runtimes: [String: ExtensionRuntime] = [:]
    /// Extensions that are on but asleep: nothing of theirs is on screen, so their script was let go
    /// after a minute without use, and their commands are kept to wake them.
    private var sleeping: Set<String> = []
    private var lastUse: [String: Date] = [:]
    /// What waits for a waking extension to register before it runs.
    private var waiting: [String: [() -> Void]] = [:]
    /// The newest change in each folder when it was last read.
    private var stamps: [URL: Date] = [:]
    private var watcher: Timer?

    /// When each extension shows on the island, by id; one not here shows while it has something to show.
    @Published private(set) var islandVisibilities: [String: NotchVisibility]
    static let islandChoices: [NotchVisibility] = [.always, .activeOrOpen, .whenOpen, .hidden]
    private static let islandVisibilityKey = "extensionIslandVisibility"

    private static let foldersKey = "extensionDeveloperFolders"
    private static let grantsKey = "extensionGrants"
    private static let maxLogLines = 300
    private static let maxScriptBytes = 2 * 1024 * 1024
    private static let watchInterval: TimeInterval = 1
    /// How long an extension with nothing on screen stays loaded after it was last used.
    private static let sleepAfter: TimeInterval = 60

    static var installFolder: URL { StorageLocation.defaultParent.appendingPathComponent("Extensions", isDirectory: true) }
    static var dataFolder: URL { StorageLocation.defaultParent.appendingPathComponent("ExtensionData", isDirectory: true) }

    private init() {
        let stored = UserDefaults.standard.dictionary(forKey: Self.grantsKey) as? [String: [String]] ?? [:]
        grants = stored.mapValues { Set($0.compactMap(ExtensionPermission.init(rawValue:))) }
        let visibilities = UserDefaults.standard.dictionary(forKey: Self.islandVisibilityKey) as? [String: String] ?? [:]
        islandVisibilities = visibilities.compactMapValues(NotchVisibility.init(rawValue:))
    }

    private var developerFolders: [URL] {
        get { (UserDefaults.standard.stringArray(forKey: Self.foldersKey) ?? []).map { URL(fileURLWithPath: $0, isDirectory: true) } }
        set { UserDefaults.standard.set(newValue.map(\.path), forKey: Self.foldersKey) }
    }

    func start() {
        scan()
        watcher = Timer.scheduledTimer(withTimeInterval: Self.watchInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.reloadChanged()
                self?.sleepIdle()
            }
        }
    }

    // MARK: State

    func islandVisibility(for id: String) -> NotchVisibility { islandVisibilities[id] ?? .activeOrOpen }

    func setIslandVisibility(_ visibility: NotchVisibility, for id: String) {
        islandVisibilities[id] = visibility == .activeOrOpen ? nil : visibility
        UserDefaults.standard.set(islandVisibilities.mapValues(\.rawValue), forKey: Self.islandVisibilityKey)
    }

    func isOn(_ entry: Entry) -> Bool {
        guard let manifest = entry.manifest, let granted = grants[manifest.id] else { return false }
        return granted.isSuperset(of: manifest.askedPermissions)
    }

    /// It was on, and a newer manifest asks for more than was allowed then.
    func needsApproval(_ entry: Entry) -> Bool {
        guard let manifest = entry.manifest, let granted = grants[manifest.id] else { return false }
        return !granted.isSuperset(of: manifest.askedPermissions)
    }

    func isRunning(_ entry: Entry) -> Bool { runtimes[entry.id] != nil || sleeping.contains(entry.id) }

    // MARK: Turning on and off

    /// Turning one on asks first when it wants anything, listing what and why.
    func setOn(_ on: Bool, for entry: Entry) {
        guard let manifest = entry.manifest else { return }
        if on {
            guard approve(manifest) else { return }
            grants[manifest.id] = Set(manifest.askedPermissions)
        } else {
            grants[manifest.id] = nil
        }
        saveGrants()
        apply()
    }

    private func approve(_ manifest: ExtensionManifest) -> Bool {
        let asked = manifest.askedPermissions
        guard !asked.isEmpty else { return true }
        let alert = NSAlert()
        alert.messageText = L("Turn on %@?", manifest.name)
        let lines = asked.map { permission in
            var line = "• \(permission.title): \(manifest.permissions[permission] ?? "")"
            if permission == .network { line += "\n   " + manifest.hosts.joined(separator: ", ") }
            return line
        }
        alert.informativeText = L("It asks to:") + "\n" + lines.joined(separator: "\n")
        alert.addButton(withTitle: L("Turn On"))
        alert.addButton(withTitle: L("Cancel"))
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal() == .alertFirstButtonReturn
    }

    private func saveGrants() {
        UserDefaults.standard.set(grants.mapValues { $0.map(\.rawValue).sorted() }, forKey: Self.grantsKey)
    }

    // MARK: Folders

    func addDeveloperFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.message = L("Choose a folder with a manifest.json")
        panel.prompt = L("Load")
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let folder = panel.url?.standardizedFileURL else { return }
        guard FileManager.default.fileExists(atPath: folder.appendingPathComponent(ExtensionManifest.fileName).path) else {
            let alert = NSAlert()
            alert.messageText = L("This folder has no manifest.json.")
            alert.runModal()
            return
        }
        if !developerFolders.contains(folder) { developerFolders.append(folder) }
        scan()
    }

    func openInstallFolder() {
        try? FileManager.default.createDirectory(at: Self.installFolder, withIntermediateDirectories: true)
        NSWorkspace.shared.open(Self.installFolder)
    }

    func reveal(_ entry: Entry) {
        NSWorkspace.shared.activateFileViewerSelecting([entry.folder])
    }

    /// A development folder is only forgotten; an installed one goes to the Trash with its data.
    func remove(_ entry: Entry) {
        let name = entry.manifest?.name ?? entry.folder.lastPathComponent
        let alert = NSAlert()
        alert.messageText = L("Remove %@?", name)
        alert.informativeText = entry.isDeveloper
            ? L("Sysbar stops loading it; the folder isn't touched.")
            : L("It goes to the Trash, and what it kept on this Mac is deleted.")
        alert.addButton(withTitle: L("Remove"))
        alert.addButton(withTitle: L("Cancel"))
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        if entry.isDeveloper {
            developerFolders.removeAll { $0 == entry.folder }
        } else {
            NSWorkspace.shared.recycle([entry.folder])
            if let id = entry.manifest?.id {
                try? FileManager.default.removeItem(at: Self.dataFolder.appendingPathComponent("\(id).json"))
            }
        }
        if let id = entry.manifest?.id {
            grants[id] = nil
            saveGrants()
        }
        scan()
    }

    func reload(_ entry: Entry) {
        stop(entry.id)
        appendLog(entry.id, ExtensionLogLine(date: Date(), isError: false, text: "Reloaded."))
        scan()
    }

    func clearLog(_ entry: Entry) { logs[entry.id] = [] }

    // MARK: Commands

    /// Its commands, for the Command Bar.
    func commandItems() -> [CommandItem] {
        entries.compactMap { entry -> [CommandItem]? in
            guard let manifest = entry.manifest, isRunning(entry) else { return nil }
            return (commands[entry.id] ?? []).map { command in
                CommandItem(
                    id: "extension:\(manifest.id):\(command.id)", title: command.title,
                    subtitle: command.subtitle.isEmpty ? manifest.name : command.subtitle,
                    icon: .symbol(command.symbol ?? manifest.symbol ?? "puzzlepiece.extension"),
                    keywords: command.keywords + [manifest.name],
                    action: .mode { [weak self] in
                        ExtensionCommandMode(manager: self, extensionID: manifest.id, command: command, symbol: manifest.symbol)
                    },
                    section: .extensions
                )
            }
        }.flatMap { $0 }
    }

    func run(extensionID: String, command: String, completion: @escaping @MainActor @Sendable (ExtensionResult) -> Void) {
        whenAwake(extensionID, missing: { completion(.failed(L("The extension isn't running."))) }) {
            $0.run(command: command, completion: completion)
        }
    }

    func run(extensionID: String, row: String, completion: @escaping @MainActor @Sendable (ExtensionResult) -> Void) {
        whenAwake(extensionID, missing: { completion(.failed(L("The extension isn't running."))) }) {
            $0.run(row: row, completion: completion)
        }
    }

    /// Runs `work` on the extension's runtime, waking it first if it is asleep.
    private func whenAwake(_ id: String, missing: () -> Void, _ work: @escaping (ExtensionRuntime) -> Void) {
        lastUse[id] = Date()
        if sleeping.contains(id), let entry = entries.first(where: { $0.id == id }) {
            sleeping.remove(id)
            appendLog(id, ExtensionLogLine(date: Date(), isError: false, text: "Woke up."))
            start(entry)
        }
        guard let runtime = runtimes[id] else { return missing() }
        if waiting[id] != nil {
            waiting[id]?.append { work(runtime) }
        } else {
            work(runtime)
        }
    }

    /// The minute an idle extension stays loaded; a test can shorten it with the `extensionSleepAfter` default.
    private var sleepAfter: TimeInterval {
        let custom = UserDefaults.standard.double(forKey: "extensionSleepAfter")
        return custom > 0 ? custom : Self.sleepAfter
    }

    /// Lets go of the script of each extension that shows nothing beside the notch and hasn't been
    /// used for a minute: its tab, while open, asks it every half minute and so keeps it awake.
    private func sleepIdle() {
        let now = Date()
        for id in runtimes.keys where islands[id] == nil && waiting[id] == nil {
            guard now.timeIntervalSince(lastUse[id] ?? now) >= sleepAfter else { continue }
            runtimes.removeValue(forKey: id)?.stop()
            sleeping.insert(id)
            panels[id] = nil
            appendLog(id, ExtensionLogLine(date: now, isError: false, text: "Asleep until one of its commands runs."))
        }
    }

    // MARK: The island and the Extensions tab

    /// The running extensions in list order, with their names, for the island and the tab.
    var running: [(id: String, manifest: ExtensionManifest)] {
        entries.compactMap { entry in
            guard isRunning(entry), let manifest = entry.manifest else { return nil }
            return (entry.id, manifest)
        }
    }

    /// The running extensions that show something, in list order: each has its own item on the
    /// island and its own tab.
    var tabIDs: [String] { running.map(\.id).filter { islands[$0] != nil || panelIDs.contains($0) } }

    var hasSurface: Bool { !tabIDs.isEmpty }

    func manifest(for id: String) -> ExtensionManifest? {
        entries.first { $0.id == id }?.manifest
    }

    /// Asks every extension with a part on the tab what it shows now.
    func refreshPanels() {
        panelIDs.forEach(refreshPanel)
    }

    /// A row of the tab chosen: opens or copies at once, or runs its function and shows the part again.
    func choose(_ row: ExtensionRow, of id: String) {
        switch row.action {
        case .open(let url): NSWorkspace.shared.open(url)
        case .copy(let text): ExtensionRuntime.copy(text)
        case .run(let rowID):
            runtimes[id]?.run(row: rowID) { [weak self] _ in self?.refreshPanel(id) }
        case .none: break
        }
    }

    /// Asks the extension what its tab shows now, waking it if it is asleep.
    func refreshPanel(_ id: String) {
        whenAwake(id, missing: {}) { runtime in
            runtime.renderPanel { [weak self] result in
                guard let self, runtimes[id] != nil else { return }
                panels[id] = result
            }
        }
    }

    // MARK: Loading

    /// Reads every folder again, and starts or stops what changed.
    private func scan() {
        var found: [Entry] = []
        var ids = Set<String>()
        let installed = (try? FileManager.default.contentsOfDirectory(
            at: Self.installFolder, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]
        )) ?? []
        let folders = developerFolders.map { ($0, true) }
            + installed.filter { $0.hasDirectoryPath }.sorted { $0.path < $1.path }.map { ($0, false) }
        for (folder, isDeveloper) in folders {
            var entry = Self.read(folder, isDeveloper: isDeveloper)
            if let manifest = entry.manifest, ids.contains(manifest.id) {
                entry = Entry(
                    id: folder.path, folder: folder, isDeveloper: isDeveloper, manifest: nil, script: nil,
                    problem: "Another extension already uses the id \"\(manifest.id)\"."
                )
            }
            ids.insert(entry.id)
            stamps[folder] = Self.newestChange(in: folder)
            found.append(entry)
        }
        entries = found
        apply()
    }

    /// Runs what is on, with its script as it is now, and stops the rest.
    private func apply() {
        let wanted = Dictionary(uniqueKeysWithValues: entries.filter(isOn).map { ($0.id, $0) })
        for id in runtimes.keys where wanted[id] == nil { stop(id) }
        for id in sleeping where wanted[id] == nil { sleeping.remove(id) }
        for (id, entry) in wanted where runtimes[id] == nil && !sleeping.contains(id) {
            start(entry)
        }
    }

    /// Loads an extension's script; what asks for it before it has registered waits until then.
    private func start(_ entry: Entry) {
        let id = entry.id
        guard let manifest = entry.manifest, let script = entry.script else { return }
        let runtime = ExtensionRuntime(
            manifest: manifest, script: script, granted: grants[id] ?? [],
            storage: ExtensionStorage(file: Self.dataFolder.appendingPathComponent("\(id).json")),
            onLog: { [weak self] line in self?.appendLog(id, line) },
            onRegister: { [weak self] found, hasPanel in
                guard let self, runtimes[id] != nil else { return }
                commands[id] = found
                if hasPanel { panelIDs.insert(id) } else { panelIDs.remove(id) }
                lastUse[id] = Date()
                let ready = waiting.removeValue(forKey: id) ?? []
                ready.forEach { $0() }
            },
            onIsland: { [weak self] value in
                guard let self, runtimes[id] != nil else { return }
                islands[id] = value
            }
        )
        runtimes[id] = runtime
        waiting[id] = []
        lastUse[id] = Date()
        runtime.start()
    }

    private func stop(_ id: String) {
        runtimes.removeValue(forKey: id)?.stop()
        sleeping.remove(id)
        waiting[id] = nil
        lastUse[id] = nil
        commands[id] = nil
        islands[id] = nil
        panelIDs.remove(id)
        panels[id] = nil
    }

    /// Restarts each extension whose folder changed since it was read.
    private func reloadChanged() {
        let changed = entries.filter { entry in
            guard let stamp = Self.newestChange(in: entry.folder) else { return false }
            return stamp != stamps[entry.folder]
        }
        let installedNow = (try? FileManager.default.contentsOfDirectory(atPath: Self.installFolder.path))?.filter { !$0.hasPrefix(".") }.count ?? 0
        let installedBefore = entries.filter { !$0.isDeveloper }.count
        guard !changed.isEmpty || installedNow != installedBefore else { return }
        for entry in changed where runtimes[entry.id] != nil {
            stop(entry.id)
            appendLog(entry.id, ExtensionLogLine(date: Date(), isError: false, text: "A file changed; reloaded."))
        }
        scan()
    }

    private static let log = Logger(subsystem: "com.atanur.sysbar", category: "extensions")

    private func appendLog(_ id: String, _ line: ExtensionLogLine) {
        // Also in Console.app, under the "extensions" category, for when Settings isn't open.
        if line.isError {
            Self.log.error("\(id, privacy: .public): \(line.text, privacy: .public)")
        } else {
            Self.log.info("\(id, privacy: .public): \(line.text, privacy: .public)")
        }
        var lines = logs[id] ?? []
        lines.append(line)
        if lines.count > Self.maxLogLines { lines.removeFirst(lines.count - Self.maxLogLines) }
        logs[id] = lines
    }

    private static func read(_ folder: URL, isDeveloper: Bool) -> Entry {
        func failed(_ problem: String) -> Entry {
            Entry(id: folder.path, folder: folder, isDeveloper: isDeveloper, manifest: nil, script: nil, problem: problem)
        }
        guard let data = try? Data(contentsOf: folder.appendingPathComponent(ExtensionManifest.fileName)) else {
            return failed("There is no manifest.json in this folder.")
        }
        let manifest: ExtensionManifest
        do {
            manifest = try ExtensionManifest.parse(data)
        } catch {
            return failed(error.description)
        }
        let scriptURL = folder.appendingPathComponent(manifest.main)
        let size = (try? scriptURL.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        guard size <= maxScriptBytes, let script = try? String(contentsOf: scriptURL, encoding: .utf8) else {
            return Entry(
                id: manifest.id, folder: folder, isDeveloper: isDeveloper, manifest: manifest, script: nil,
                problem: "\(manifest.main) can't be read, or is over 2 MB."
            )
        }
        return Entry(id: manifest.id, folder: folder, isDeveloper: isDeveloper, manifest: manifest, script: script, problem: nil)
    }

    /// The latest change to the manifest or the script.
    private static func newestChange(in folder: URL) -> Date? {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.contentModificationDateKey], options: [.skipsHiddenFiles]
        )) ?? []
        return files.filter { ["json", "js"].contains($0.pathExtension) }
            .compactMap { try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate }
            .max()
    }
}

extension ExtensionPermission {
    var title: String {
        switch self {
        case .network: L("Internet")
        case .clipboardRead: L("Read the clipboard")
        case .clipboardWrite: L("Copy to the clipboard")
        case .notifications: L("Notifications")
        }
    }

    var symbol: String {
        switch self {
        case .network: "globe"
        case .clipboardRead: "doc.on.clipboard"
        case .clipboardWrite: "doc.on.doc"
        case .notifications: "bell"
        }
    }
}
