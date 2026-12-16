import AppKit
import OSLog
import SysbarCore

/// Whether a key is being typed right now, for Typing glow.
///
/// macOS hides the state of keys that type text from an app without the Accessibility permission, so
/// asking "is a key down" alone only ever sees keys such as the arrows and Delete. With the permission
/// Sysbar is told when a key goes down or up in any app. It notes that one did and forgets which: the
/// key codes are held only while the keys are, to know when the last one is released.
@MainActor
final class TypingMonitor: ObservableObject {
    static let shared = TypingMonitor()

    /// A key seen down this long ago with nothing since is taken as released: its release was missed.
    /// Longer than the longest wait before a held key starts repeating.
    private static let staleSeconds = 2.5
    private static let accessWatchSeconds = 120
    /// How often, while it cannot listen, it looks whether the permission has been given in System Settings.
    private static let accessCheckSeconds = 2.0
    /// Whether it listens and whether anything arrives, never what (Console, subsystem com.atanur.sysbar).
    private static let log = Logger(subsystem: "com.atanur.sysbar", category: "keyboard-light")

    /// Whether Sysbar may see typing in other apps.
    @Published private(set) var hasAccess = AXIsProcessTrusted()
    private var globalMonitor: Any?
    private var localMonitor: Any?
    private var pressed = Set<UInt16>()
    private var lastEvent = 0.0
    /// How many keys went down since `activity` was last asked: a tap can be shorter than the time between two asks.
    private var keyDowns = 0
    /// Whether a key was down at the last ask, for counting presses without the permission.
    private var wasDownWhenPolled = false
    private var accessWatch: Task<Void, Never>?
    private var hasLoggedAnEvent = false
    private var lastAccessCheck = 0.0

    private init() {}

    /// Starts listening, if Sysbar is allowed to. Safe to call again, and after the permission is given.
    func start() {
        hasAccess = AXIsProcessTrusted()
        guard hasAccess, globalMonitor == nil else { return }
        Self.log.notice("Typing monitor: Accessibility allowed, listening")
        hasLoggedAnEvent = false
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.keyDown, .keyUp]) { [weak self] event in
            MainActor.assumeIsolated { self?.note(event) }
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { [weak self] event in
            MainActor.assumeIsolated { self?.note(event) }
            return event
        }
    }

    func stop() {
        accessWatch?.cancel()
        removeMonitors()
    }

    private func removeMonitors() {
        for monitor in [globalMonitor, localMonitor].compactMap({ $0 }) { NSEvent.removeMonitor(monitor) }
        globalMonitor = nil
        localMonitor = nil
        pressed.removeAll()
        keyDowns = 0
    }

    /// Whether a key other than a modifier is down, and how many went down since this was last asked.
    func activity() -> KeyActivity {
        let now = ProcessInfo.processInfo.systemUptime
        if now - lastAccessCheck > Self.accessCheckSeconds {
            lastAccessCheck = now
            let trusted = AXIsProcessTrusted()
            if trusted, globalMonitor == nil {
                start()
            } else if !trusted, globalMonitor != nil {
                // The permission was taken away: macOS sends nothing more, so fall back to asking.
                removeMonitors()
                hasAccess = false
            }
        }
        var presses = keyDowns
        keyDowns = 0
        if !pressed.isEmpty, now - lastEvent > Self.staleSeconds { pressed.removeAll() }
        // Without the permission this still sees the keys that type no text.
        let polledDown = TypingKeys.all.contains { !TypingKeys.isModifier($0) && CGEventSource.keyState(.hidSystemState, key: $0) }
        if globalMonitor == nil, polledDown, !wasDownWhenPolled { presses += 1 }
        wasDownWhenPolled = polledDown
        return KeyActivity(anyKeyDown: !pressed.isEmpty || polledDown, presses: presses)
    }

    /// Asks macOS for the permission; it shows its own prompt the first time only, so the settings open too.
    func requestAccess() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        if AXIsProcessTrustedWithOptions(options) { return start() }
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
        accessWatch?.cancel()
        accessWatch = Task { [weak self] in
            for _ in 0..<Self.accessWatchSeconds {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let self else { return }
                if AXIsProcessTrusted() { return self.start() }
            }
        }
    }

    private func note(_ event: NSEvent) {
        guard !TypingKeys.isModifier(event.keyCode) else { return }
        lastEvent = ProcessInfo.processInfo.systemUptime
        if !hasLoggedAnEvent {
            hasLoggedAnEvent = true
            Self.log.notice("Typing monitor: key events are arriving")
        }
        if event.type == .keyDown {
            pressed.insert(event.keyCode)
            if !event.isARepeat { keyDowns += 1 }
        } else {
            pressed.remove(event.keyCode)
        }
    }
}
