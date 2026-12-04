import AppKit
import os

/// The Mac's own commands, for the command bar: lock, sleep, dark mode, mute, empty the trash,
/// restart, shut down and log out. Those that end the session or delete are confirmed before they get here.
enum SystemCommand: String, CaseIterable {
    case lockScreen, sleep, sleepDisplays, toggleDarkMode, toggleMute, emptyTrash, restart, shutDown, logOut

    private static let log = Logger(subsystem: "com.atanur.sysbar", category: "command-bar")

    /// Whether Return has to be pressed a second time, for what cannot be taken back.
    var needsConfirmation: Bool {
        switch self {
        case .emptyTrash, .restart, .shutDown, .logOut: true
        default: false
        }
    }

    @MainActor
    func run() {
        switch self {
        case .lockScreen: Self.lock()
        case .sleep: Self.pmset("sleepnow")
        case .sleepDisplays: Self.pmset("displaysleepnow")
        case .toggleDarkMode: Self.toggleDarkMode()
        case .toggleMute: if !SystemVolume.setMuted(!(SystemVolume.isMuted ?? false)) { NSSound.beep() }
        case .emptyTrash: Self.appleScript(#"tell application "Finder" to empty trash"#)
        // The events loginwindow answers without asking again: the command bar has asked already.
        case .restart: Self.appleScript(#"tell application "loginwindow" to «event aevtrest»"#)
        case .shutDown: Self.appleScript(#"tell application "loginwindow" to «event aevtshut»"#)
        case .logOut: Self.appleScript(#"tell application "loginwindow" to «event aevtrlgo»"#)
        }
    }

    /// Locks at once, as ⌃⌘Q does, through the login framework; if that is missing, the displays sleep,
    /// which locks when a password is asked for straight after sleep.
    private static func lock() {
        typealias LockFunction = @convention(c) () -> Void
        if let handle = dlopen("/System/Library/PrivateFrameworks/login.framework/Versions/Current/login", RTLD_LAZY),
           let symbol = dlsym(handle, "SACLockScreenImmediate") {
            unsafeBitCast(symbol, to: LockFunction.self)()
        } else {
            pmset("displaysleepnow")
        }
    }

    /// Flips the system appearance through SkyLight, which needs no permission; through System
    /// Events, which asks once, if that is missing.
    private static func toggleDarkMode() {
        typealias Getter = @convention(c) () -> Bool
        typealias Setter = @convention(c) (Bool) -> Void
        let path = "/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight"
        if let handle = dlopen(path, RTLD_LAZY),
           let get = dlsym(handle, "SLSGetAppearanceThemeLegacy"),
           let set = dlsym(handle, "SLSSetAppearanceThemeLegacy") {
            let isDark = unsafeBitCast(get, to: Getter.self)()
            unsafeBitCast(set, to: Setter.self)(!isDark)
        } else {
            appleScript(#"tell application "System Events" to tell appearance preferences to set dark mode to not dark mode"#)
        }
    }

    private static func pmset(_ argument: String) {
        run("/usr/bin/pmset", [argument])
    }

    /// Through osascript, off the main thread: macOS asks once for leave to control Finder or the system.
    private static func appleScript(_ source: String) {
        run("/usr/bin/osascript", ["-e", source])
    }

    private static func run(_ tool: String, _ arguments: [String]) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        let errors = Pipe()
        process.standardError = errors
        process.terminationHandler = { finished in
            guard finished.terminationStatus != 0 else { return }
            let message = String(data: errors.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            log.error("\(tool, privacy: .public) failed: \(message, privacy: .public)")
            DispatchQueue.main.async { NSSound.beep() }
        }
        do {
            try process.run()
        } catch {
            log.error("Could not start \(tool, privacy: .public): \(error.localizedDescription, privacy: .public)")
            NSSound.beep()
        }
    }
}
