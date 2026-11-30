import AppKit
import ApplicationServices

/// Which windows and apps were used most recently, newest first, for the switcher's order. macOS keeps
/// no such list: the apps' order comes from activations, and the windows' from each app saying its
/// focused window changed. Watching apps needs the Accessibility permission; without it, only the
/// apps' order is kept.
@MainActor
final class WindowRecency {
    /// How many windows are remembered; older ones fall back to the window server's order.
    private static let limit = 200

    private(set) var windows: [CGWindowID] = []
    private(set) var apps: [pid_t] = []
    private var observers: [pid_t: AXObserver] = [:]
    private var tokens: [NSObjectProtocol] = []
    private var keyToken: NSObjectProtocol?

    func start() {
        guard tokens.isEmpty else { return }
        if let front = NSWorkspace.shared.frontmostApplication { touch(app: front.processIdentifier) }
        let center = NSWorkspace.shared.notificationCenter
        tokens = [
            center.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
                guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
                let pid = app.processIdentifier
                MainActor.assumeIsolated { self?.activated(pid) }
            },
            center.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.watchApps() }
            },
            center.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] note in
                guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
                let pid = app.processIdentifier
                MainActor.assumeIsolated { self?.terminated(pid) }
            },
        ]
        // Sysbar's own windows, which are not watched through accessibility.
        keyToken = NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main) { [weak self] note in
            guard let window = note.object as? NSWindow, SwitcherController.isSwitchable(window) else { return }
            let number = CGWindowID(window.windowNumber)
            MainActor.assumeIsolated { self?.touch(window: number) }
        }
        watchApps()
    }

    func stop() {
        tokens.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        tokens = []
        if let keyToken { NotificationCenter.default.removeObserver(keyToken) }
        keyToken = nil
        observers.keys.forEach(unwatch)
    }

    /// Puts the window first, as when the switcher brings it forward.
    func touch(window: CGWindowID) {
        windows = Array(([window] + windows.filter { $0 != window }).prefix(Self.limit))
    }

    func touch(app pid: pid_t) {
        apps = [pid] + apps.filter { $0 != pid }
    }

    /// Notes the front app's focused window now, so the switcher starts from the right one even if a
    /// change was missed.
    func noteFront() {
        guard let front = NSWorkspace.shared.frontmostApplication else { return }
        touch(app: front.processIdentifier)
        if let window = Self.focusedWindow(of: front.processIdentifier) { touch(window: window) }
    }

    /// Watches every app in the Dock that is not watched yet; does nothing without the permission.
    func watchApps() {
        guard AXIsProcessTrusted() else { return }
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            watch(app.processIdentifier)
        }
    }

    private func activated(_ pid: pid_t) {
        touch(app: pid)
        if let window = Self.focusedWindow(of: pid) { touch(window: window) }
    }

    private func terminated(_ pid: pid_t) {
        apps.removeAll { $0 == pid }
        unwatch(pid)
    }

    private func watch(_ pid: pid_t) {
        guard observers[pid] == nil, pid != ProcessInfo.processInfo.processIdentifier else { return }
        var observer: AXObserver?
        let callback: AXObserverCallback = { _, element, _, context in
            guard let context, let number = WindowServer.windowNumber(of: element) else { return }
            let recency = Unmanaged<WindowRecency>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { recency.touch(window: number) }
        }
        guard AXObserverCreate(pid, callback, &observer) == .success, let observer else { return }
        let context = Unmanaged.passUnretained(self).toOpaque()
        let app = AXUIElementCreateApplication(pid)
        // An app still starting up may refuse; it is asked again the next time the switcher opens.
        guard AXObserverAddNotification(observer, app, kAXFocusedWindowChangedNotification as CFString, context) == .success
        else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
        observers[pid] = observer
    }

    private func unwatch(_ pid: pid_t) {
        guard let observer = observers.removeValue(forKey: pid) else { return }
        CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
    }

    /// The app's focused window. Sysbar's own is read from AppKit: asked through accessibility, the
    /// question would wait for the main thread, which is the one asking.
    private static func focusedWindow(of pid: pid_t) -> CGWindowID? {
        if pid == ProcessInfo.processInfo.processIdentifier {
            return NSApp.keyWindow.flatMap { SwitcherController.isSwitchable($0) ? CGWindowID($0.windowNumber) : nil }
        }
        var value: CFTypeRef?
        let app = AXUIElementCreateApplication(pid)
        guard AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXUIElementGetTypeID()
        else { return nil }
        return WindowServer.windowNumber(of: value as! AXUIElement)
    }
}
