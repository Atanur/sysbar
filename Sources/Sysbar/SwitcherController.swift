import AppKit
import ApplicationServices
import SwiftUI
import SysbarCore

/// The window switcher: hold the shortcut's modifiers and press its key to open it under the notch,
/// press the key again (with ⇧ to go back) to move down the windows, and let go to bring the chosen
/// one forward, on whichever Space it is. While it is open, Q, W, M and H quit, close, minimize and
/// hide, other letters search, and Escape gives up.
///
/// With ⌘Tab as the shortcut the system's own switcher is turned off, and turned back on whenever
/// Sysbar stops wanting it: the feature or shortcut changing, another app holding the shortcut,
/// Sysbar quitting or being told to, or at the next launch after a crash.
@MainActor
final class SwitcherController {
    /// A press and release quicker than this switches without the panel ever showing.
    private static let showDelay: Duration = .milliseconds(90)
    /// How often the held modifiers are checked while it is open.
    private static let releaseCheck: TimeInterval = 0.016
    /// The longest a quick switch waits for the first look at the windows before using the last one.
    private static let commitWait: Duration = .milliseconds(400)
    private static let escapeKey: CGKeyCode = 53
    /// Remembers across launches that Sysbar turned the system's ⌘Tab off, so it can be turned back on.
    static let ownsCommandTabKey = "switcherOwnsCommandTab"

    private let preferences: Preferences
    private let inventory = WindowInventory()
    private let recency = WindowRecency()
    private let model = SwitcherModel()
    private let previews = WindowPreviews()
    private lazy var panel = NotchPopup(
        content: NSHostingView(rootView: SwitcherView(
            model: model,
            onHover: { [weak self] in self?.hovered($0) },
            onPick: { [weak self] in self?.picked($0) },
            onAllow: { [weak self] in self?.askForAccess() }
        )),
        label: L("Switcher")
    )
    /// The last windows found, shown at once on the next opening while fresher ones are looked for.
    private var lastList = WindowList()
    private var elements: [CGWindowID: AXUIElement] = [:]
    private(set) var isOpen = false
    /// The user has moved the choice, so a fresher list keeps it instead of starting over.
    private var stepped = false
    /// This opening's first look at the windows has come in; until then a switch waits for it.
    private var isFresh = false
    private var commitsWhenFresh = false
    private var held: NSEvent.ModifierFlags = []
    /// The shortcut's key while it is held after a press, and when it next steps by itself.
    private var repeatKey: CGKeyCode?
    private var nextRepeat = Date.distantFuture
    private var releaseTimer: Timer?
    private var showTask: Task<Void, Never>?
    private var commitTask: Task<Void, Never>?
    private var keyMonitor: Any?
    private var clickMonitor: Any?
    /// Where the pointer was at the last opening or key: a row is chosen by pointing only once the
    /// pointer itself moves, not when the list moves under it.
    private var restingPointer: NSPoint = .zero
    private var screen: NSScreen?
    private var running = false
    /// Only the system's ⌘⇧Tab is off, for a ⌘⇧Tab shortcut.
    private var ownsBackwardOnly = false

    private static var ownPID: pid_t { ProcessInfo.processInfo.processIdentifier }

    /// One of Sysbar's own windows that ⌘Tab would bring forward, such as Settings: titled, and not a panel.
    static func isSwitchable(_ window: NSWindow) -> Bool {
        window.styleMask.contains(.titled) && !(window is NSPanel) && (window.isVisible || window.isMiniaturized)
    }

    /// Sysbar's own windows, read from AppKit; the inventory looks only at other apps.
    private func ownItems() -> [SwitcherItem] {
        NSApp.windows.filter(Self.isSwitchable).map {
            SwitcherItem(window: CGWindowID($0.windowNumber), pid: Self.ownPID, appName: "Sysbar", title: $0.title, isMinimized: $0.isMiniaturized, isHidden: NSApp.isHidden)
        }
    }

    init(preferences: Preferences) {
        self.preferences = preferences
        // A crash while Sysbar had the system's ⌘Tab off would otherwise leave it off.
        if UserDefaults.standard.bool(forKey: Self.ownsCommandTabKey) { setOwnsCommandTab(false) }
    }

    /// The shortcuts to register while it is on: forward, and the same with ⇧ for backward.
    var shortcuts: (forward: KeyShortcut, backward: KeyShortcut?)? {
        guard preferences.switcherEnabled, let shortcut = preferences.switcherShortcut else { return nil }
        return (shortcut, shortcut.backward)
    }

    /// Starts or stops it to match Settings, taking or giving back the system's ⌘Tab. `registered`
    /// says whether its shortcut could be registered; if another app holds it, ⌘Tab stays the system's.
    func sync(registered: Bool) {
        let enabled = preferences.switcherEnabled
        if enabled != running {
            running = enabled
            if enabled { recency.start() } else { recency.stop(); close() }
        }
        let wanted = registered ? shortcuts?.forward : nil
        let owns = UserDefaults.standard.bool(forKey: Self.ownsCommandTabKey)
        let wantsToOwn = wanted?.usesCommandTab == true
        let backwardOnly = wanted?.usesOnlyCommandShiftTab ?? false
        if wantsToOwn != owns || wantsToOwn && backwardOnly != ownsBackwardOnly {
            setOwnsCommandTab(wantsToOwn, backwardOnly: backwardOnly)
        }
    }

    func appWillTerminate() {
        if UserDefaults.standard.bool(forKey: Self.ownsCommandTabKey) { setOwnsCommandTab(false) }
    }

    private func setOwnsCommandTab(_ owns: Bool, backwardOnly: Bool = false) {
        // From ⌘⇧Tab to ⌘Tab or back: both on first, then off what is in the way.
        if owns { WindowServer.setCommandTabEnabled(true) }
        WindowServer.setCommandTabEnabled(!owns, backwardOnly: backwardOnly)
        ownsBackwardOnly = owns && backwardOnly
        UserDefaults.standard.set(owns, forKey: Self.ownsCommandTabKey)
        if owns { CommandTabRestorer.install() }
    }

    // MARK: Opening and stepping

    /// The shortcut, or with `backward` its ⇧ variant, was pressed.
    func pressed(backward: Bool) {
        guard running else { return }
        if isOpen {
            step(backward ? -1 : 1)
        } else {
            open(backward: backward)
        }
        // Held down, the key goes on stepping at the keyboard's repeat rate, once the repeat delay is over.
        repeatKey = preferences.switcherShortcut.map { CGKeyCode($0.keyCode) }
        nextRepeat = Date().addingTimeInterval(NSEvent.keyRepeatDelay)
    }

    /// The island's button: opens the switcher with no keys held, so it stays open until a row is
    /// clicked or Return or Escape is pressed; closes it when it is already open.
    func openFromClick() {
        guard running else { return }
        guard !isOpen else { return close() }
        open(backward: false)
        held = []
        repeatKey = nil
    }

    private func step(_ offset: Int) {
        stepped = true
        restingPointer = NSEvent.mouseLocation
        model.step(offset)
    }

    private func open(backward: Bool) {
        isOpen = true
        stepped = backward
        isFresh = false
        commitsWhenFresh = false
        held = NSEvent.ModifierFlags(rawValue: preferences.switcherShortcut?.heldModifiers ?? 0)
        restingPointer = NSEvent.mouseLocation
        screen = NSScreen.screens.first { $0.frame.contains(restingPointer) } ?? NSScreen.main
        recency.watchApps()
        recency.noteFront()
        model.needsPermission = !AXIsProcessTrusted()
        model.showsPreviews = preferences.switcherPreviews && WindowPreviews.isAllowed
        model.previews = previews.images
        model.start(arranged(lastList.items + ownItems()), backward: backward)
        elements = lastList.elements
        inventory.scan(apps()) { [weak self] list in self?.received(list) }
        watchRelease()
        showTask = Task { [weak self] in
            try? await Task.sleep(for: Self.showDelay)
            guard !Task.isCancelled else { return }
            self?.show()
        }
    }

    /// The running apps ⌘Tab offers, the most recently used first.
    private func apps() -> [SwitcherApp] {
        let order = Dictionary(recency.apps.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        return NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
            .sorted { (order[$0.processIdentifier] ?? .max) < (order[$1.processIdentifier] ?? .max) }
            .map { SwitcherApp(pid: $0.processIdentifier, name: $0.localizedName ?? "", isHidden: $0.isHidden) }
    }

    private func arranged(_ items: [SwitcherItem]) -> [SwitcherItem] {
        let hidden = hiddenApps()
        let shown = SwitcherOrder.withoutIdle(items, alwaysRunning: Self.alwaysRunning()).filter { !hidden.contains($0.pid) }
        return SwitcherOrder.arranged(shown, recent: recency.windows)
    }

    /// The running apps Settings leaves out of the switcher.
    private func hiddenApps() -> Set<pid_t> {
        let identifiers = Set(preferences.switcherHiddenApps)
        guard !identifiers.isEmpty else { return [] }
        return Set(NSWorkspace.shared.runningApplications
            .filter { $0.bundleIdentifier.map(identifiers.contains) ?? false }
            .map(\.processIdentifier))
    }

    /// Finder draws the desktop and is never meant to be quit, so it is offered only for its windows.
    private static let finder = "com.apple.finder"

    private static func alwaysRunning() -> Set<Int32> {
        Set(NSRunningApplication.runningApplications(withBundleIdentifier: finder).map(\.processIdentifier))
    }

    private func received(_ list: WindowList) {
        lastList = list
        guard isOpen else { return }
        isFresh = true
        elements = list.elements
        model.replace(arranged(list.items + ownItems()), keepingChoice: stepped)
        if commitsWhenFresh { return commit() }
        if model.showsPreviews {
            let windows = model.all.compactMap(\.window)
            previews.keep(only: Set(windows))
            previews.capture(windows) { [weak self] in
                guard let self, self.isOpen else { return }
                self.model.previews = self.previews.images
            }
        }
        if panel.isVisible { resize() }
    }

    private func show() {
        guard isOpen, !commitsWhenFresh else { return }
        resize()
        panel.makeKey()
        if keyMonitor == nil {
            keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                MainActor.assumeIsolated { self?.handle(event) ?? false } ? nil : event
            }
        }
        if clickMonitor == nil {
            clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
                MainActor.assumeIsolated { self?.close() }
            }
        }
    }

    private func resize() {
        guard let screen = screen ?? NSScreen.main else { return }
        let size = SwitcherLayout.size(
            count: model.rows.count, searching: !model.query.isEmpty, needsPermission: model.needsPermission,
            previews: model.showsPreviews, limit: screen.frame.width - 2 * SwitcherLayout.inset
        )
        panel.present(on: screen, size: size, background: preferences.notchBackground)
    }

    /// Watches the keys while it is open: letting go of the held modifiers chooses the row (a shortcut
    /// without modifiers stays open until Return, a click or Escape), and the shortcut's key held down
    /// steps on by itself. It runs while the pointer drags too, in every run loop mode.
    private func watchRelease() {
        releaseTimer?.invalidate()
        let timer = Timer(timeInterval: Self.releaseCheck, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkKeys() }
        }
        RunLoop.main.add(timer, forMode: .common)
        releaseTimer = timer
    }

    private func checkKeys() {
        // ⌘Esc never reaches the panel as a key, so Escape held with the shortcut's keys is read here.
        if CGEventSource.keyState(.combinedSessionState, key: Self.escapeKey) { return close() }
        if !held.isEmpty, !NSEvent.modifierFlags.contains(held) { return commit() }
        guard let key = repeatKey else { return }
        guard CGEventSource.keyState(.combinedSessionState, key: key) else {
            repeatKey = nil
            return
        }
        let now = Date()
        guard now >= nextRepeat else { return }
        nextRepeat = now.addingTimeInterval(NSEvent.keyRepeatInterval)
        let backward = NSEvent.modifierFlags.contains(.shift) && preferences.switcherShortcut?.backward != nil
        step(backward ? -1 : 1)
    }

    // MARK: Closing

    /// Switches to the chosen row. A switch made before the windows were first looked at waits for
    /// that look, briefly, so a quick press and release goes to the right window.
    private func commit() {
        guard isOpen else { return }
        guard isFresh else {
            guard !commitsWhenFresh else { return }
            commitsWhenFresh = true
            releaseTimer?.invalidate()
            releaseTimer = nil
            commitTask = Task { [weak self] in
                try? await Task.sleep(for: Self.commitWait)
                guard !Task.isCancelled, let self, self.isOpen else { return }
                self.isFresh = true
                self.commit()
            }
            return
        }
        let chosen = model.selected
        // The panel leaves at once: left key while it retracts, it would keep the focus from the app chosen.
        close(animated: chosen == nil)
        if let chosen { focus(chosen) }
    }

    func close(animated: Bool = true) {
        guard isOpen else { return }
        isOpen = false
        commitsWhenFresh = false
        showTask?.cancel()
        showTask = nil
        commitTask?.cancel()
        commitTask = nil
        releaseTimer?.invalidate()
        releaseTimer = nil
        repeatKey = nil
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        clickMonitor = nil
        previews.cancel()
        panel.dismiss(animated: animated)
    }

    // MARK: Pointer and keys

    private func hovered(_ index: Int) {
        let pointer = NSEvent.mouseLocation
        guard pointer != restingPointer else { return }
        restingPointer = pointer
        stepped = true
        model.choose(index)
    }

    private func picked(_ index: Int) {
        model.choose(index)
        commit()
    }

    /// Answers every key while it is open, so none reaches the app underneath. The actions go by the
    /// letter typed, so they are the same keys on every keyboard layout.
    private func handle(_ event: NSEvent) -> Bool {
        guard isOpen else { return false }
        switch event.keyCode {
        case 53: perform(.cancel)
        case 36, 76: commit()
        case 125, 124: step(1)
        case 126, 123: step(-1)
        // A held Tab already steps by itself; its own repeats would step twice.
        case 48: if !event.isARepeat { step(event.modifierFlags.contains(.shift) ? -1 : 1) }
        case 51: model.deleteBackward()
        default: act(on: event.charactersIgnoringModifiers?.lowercased() ?? "")
        }
        if isOpen, panel.isVisible { resize() }
        return true
    }

    private func act(on text: String) {
        stepped = true
        if let action = SwitcherAction.allCases.first(where: { $0 != .cancel && $0.key.lowercased() == text }) {
            return perform(action)
        }
        // A number goes straight to that window, as numbered on the icons; letters search.
        if let position = SwitcherSelection.position(ofDigit: text) {
            guard model.rows.indices.contains(position) else { return NSSound.beep() }
            model.choose(position)
            return commit()
        }
        guard !text.isEmpty, text.unicodeScalars.allSatisfy({ CharacterSet.alphanumerics.contains($0) || $0 == " " })
        else { return }
        model.type(text)
    }

    /// What a key or its button does to the chosen window.
    private func perform(_ action: SwitcherAction) {
        switch action {
        case .quit: quitSelected()
        case .close: closeSelected()
        case .minimize: minimizeSelected()
        case .hide: hideSelected()
        case .cancel: close()
        }
        if isOpen, panel.isVisible { resize() }
    }

    private func quitSelected() {
        guard let item = model.selected else { return }
        if item.pid == Self.ownPID {
            close()
            return NSApp.terminate(nil)
        }
        // Quitting Finder would take the desktop with it.
        guard !Self.alwaysRunning().contains(item.pid) else { return NSSound.beep() }
        NSRunningApplication(processIdentifier: item.pid)?.terminate()
        model.update { $0.removeAll { $0.pid == item.pid } }
    }

    private func closeSelected() {
        if let item = model.selected, let window = ownWindow(item) {
            window.performClose(nil)
            return model.update { $0.removeAll { $0.window == item.window } }
        }
        guard let item = model.selected, let window = item.window, let element = elements[window] else { return }
        var button: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXCloseButtonAttribute as CFString, &button) == .success,
              let button, CFGetTypeID(button) == AXUIElementGetTypeID()
        else { return NSSound.beep() }
        AXUIElementPerformAction(button as! AXUIElement, kAXPressAction as CFString)
        model.update { $0.removeAll { $0.window == window } }
    }

    private func minimizeSelected() {
        if let item = model.selected, let window = ownWindow(item) {
            let minimized = !window.isMiniaturized
            if minimized { window.miniaturize(nil) } else { window.deminiaturize(nil) }
            return model.update { items in
                for index in items.indices where items[index].window == item.window { items[index].isMinimized = minimized }
            }
        }
        guard let item = model.selected, let window = item.window, let element = elements[window] else { return }
        let minimized = !item.isMinimized
        AXUIElementSetAttributeValue(element, kAXMinimizedAttribute as CFString, minimized as CFBoolean)
        model.update { items in
            for index in items.indices where items[index].window == window { items[index].isMinimized = minimized }
        }
    }

    private func hideSelected() {
        if let item = model.selected, item.pid == Self.ownPID {
            let hidden = !NSApp.isHidden
            if hidden { NSApp.hide(nil) } else { NSApp.unhide(nil) }
            return model.update { items in
                for index in items.indices where items[index].pid == item.pid { items[index].isHidden = hidden }
            }
        }
        guard let item = model.selected, let app = NSRunningApplication(processIdentifier: item.pid) else { return }
        let hidden = !item.isHidden
        _ = hidden ? app.hide() : app.unhide()
        model.update { items in
            for index in items.indices where items[index].pid == item.pid { items[index].isHidden = hidden }
        }
    }

    // MARK: Focusing

    /// Brings the window forward, out of the Dock or a hidden app and over to its Space if need be;
    /// an app without windows is just activated.
    private func focus(_ item: SwitcherItem) {
        if item.pid == Self.ownPID { return focusOwn(item) }
        guard let app = NSRunningApplication(processIdentifier: item.pid) else { return }
        recency.touch(app: item.pid)
        if item.isHidden { app.unhide() }
        guard let window = item.window, let element = elements[window] else {
            reopen(app)
            return
        }
        recency.touch(window: window)
        if item.isMinimized {
            AXUIElementSetAttributeValue(element, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
        }
        if !WindowServer.focus(window: window, pid: item.pid) { app.activate() }
        AXUIElementPerformAction(element, kAXRaiseAction as CFString)
    }

    /// An app that is running with no window (WhatsApp with its window closed) does not show one when
    /// merely activated; opening it again sends the reopen request the Dock sends, which makes it open one.
    private func reopen(_ app: NSRunningApplication) {
        app.activate()
        guard let url = app.bundleURL else { return }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: configuration)
    }

    private func focusOwn(_ item: SwitcherItem) {
        guard let number = item.window, let window = NSApp.window(withWindowNumber: Int(number)) else { return }
        recency.touch(window: number)
        if window.isMiniaturized { window.deminiaturize(nil) }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    /// One of Sysbar's own windows, for the keys that act on the chosen row.
    private func ownWindow(_ item: SwitcherItem) -> NSWindow? {
        guard item.pid == Self.ownPID, let number = item.window else { return nil }
        return NSApp.window(withWindowNumber: Int(number))
    }

    private func askForAccess() {
        close()
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        if !AXIsProcessTrustedWithOptions(options),
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }
}

/// Turns the system's ⌘Tab back on if Sysbar is told to stop, or crashes, while it has it off: the
/// setting outlives the process. Only a forced kill escapes this; the next launch catches that.
enum CommandTabRestorer {
    private nonisolated(unsafe) static var sources: [DispatchSourceSignal] = []
    /// The Command Bar has Spotlight's ⌘Space, which a quit or a crash gives back too.
    nonisolated(unsafe) static var holdsSpotlight = false

    @MainActor
    static func install() {
        guard sources.isEmpty else { return }
        // Requests to quit: give ⌘Tab back, then quit the usual way so everything else is put away too.
        for number in [SIGTERM, SIGINT, SIGHUP] {
            signal(number, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
            source.setEventHandler {
                WindowServer.setCommandTabEnabled(true)
                if CommandTabRestorer.holdsSpotlight {
                    WindowServer.setSpotlightShortcutEnabled(true)
                    UserDefaults.standard.set(false, forKey: CommandBarModule.ownsSpotlightKey)
                }
                UserDefaults.standard.set(false, forKey: SwitcherController.ownsCommandTabKey)
                MainActor.assumeIsolated { NSApp.terminate(nil) }
            }
            source.resume()
            sources.append(source)
        }
        // Crashes: put it back, then let the crash happen as it would have. The call it makes was
        // looked up when ⌘Tab was turned off, so nothing is loaded here.
        for number in [SIGTRAP, SIGABRT, SIGSEGV, SIGBUS, SIGILL] {
            signal(number) { number in
                WindowServer.setCommandTabEnabled(true)
                if CommandTabRestorer.holdsSpotlight { WindowServer.setSpotlightShortcutEnabled(true) }
                signal(number, SIG_DFL)
                raise(number)
            }
        }
        NSSetUncaughtExceptionHandler { _ in
            WindowServer.setCommandTabEnabled(true)
            if CommandTabRestorer.holdsSpotlight { WindowServer.setSpotlightShortcutEnabled(true) }
        }
    }
}
