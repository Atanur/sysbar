import Foundation
import OSLog
import SysbarCore

/// One action an extension or a core part of Sysbar offers to Profiles, as the picker lists it.
struct ProfileActionOption: Identifiable, Equatable {
    /// Stable id of the option in the picker, such as "keyboardLight" or "extension:stash".
    let id: String
    /// The action inserted when this option is chosen.
    let action: ProfileAction
    let title: String
    let subtitle: String
    let symbol: String
    let group: ProfileActionGroup
    /// Position inside its group, smallest first; equal orders sort by title.
    var order = 0
    /// False when this Mac cannot do it right now (no fans, no keyboard light).
    var isAvailable = true

    var target: ProfileAction.Target { action.target }
}

/// How the Add action picker groups what it offers.
enum ProfileActionGroup: String, CaseIterable, Identifiable {
    case layout, keepAwake, keyboardLight, fans, timers, connections, displays, soundOutput, soundInput, mac, advanced

    var id: String { rawValue }

    /// Each extension's own group carries its name, so its variants read as what that extension can do.
    var title: String {
        switch self {
        case .layout: L("Extensions and look")
        case .keepAwake: L("Keep awake")
        case .keyboardLight: L("Keyboard light")
        case .fans: L("Fans")
        case .timers: L("Timers")
        case .connections: L("Wi-Fi and Bluetooth")
        case .displays: L("Displays")
        case .soundOutput: L("Sound output")
        case .soundInput: L("Sound input")
        case .mac: L("On this Mac")
        case .advanced: L("Advanced")
        }
    }
}

/// How to put back what an action changed, captured before the action was applied.
struct ProfileBaseline {
    let restore: @MainActor () -> Void

    init(_ restore: @escaping @MainActor () -> Void) {
        self.restore = restore
    }

    static let none = ProfileBaseline {}
}

/// A feature that lends its actions to Profiles: what it can do, how to remember the old state,
/// and how to apply the action. Modules conform to this so each extension defines its own actions.
@MainActor
protocol ProfileActionProvider: AnyObject {
    /// The actions this feature offers in the Add action picker.
    var profileActionOptions: [ProfileActionOption] { get }
    func handles(_ action: ProfileAction) -> Bool
    /// The state to put back when the profile ends. Called before `applyProfileAction`.
    func captureProfileBaseline(for action: ProfileAction) -> ProfileBaseline
    /// Changes the Mac or the extension to match the action.
    func applyProfileAction(_ action: ProfileAction)
}

/// Sysbar's own actions that belong to no extension: the output volume and running a shortcut.
@MainActor
final class SystemProfileProvider: ProfileActionProvider {
    nonisolated private static let log = Logger(subsystem: "com.atanur.sysbar", category: "profiles")
    nonisolated private static let shortcutsTool = URL(fileURLWithPath: "/usr/bin/shortcuts")

    var profileActionOptions: [ProfileActionOption] {
        [
            ProfileActionOption(
                id: "volume", action: .volume(percent: 50), title: L("Volume"),
                subtitle: L("Set the Mac's output volume to a percentage"),
                symbol: "speaker.wave.2", group: .mac
            ),
            ProfileActionOption(
                id: "runScripts", action: .runScripts([""]), title: L("Run scripts"),
                subtitle: L("Run commands or script files, one per line, when the profile turns on (not undone)"),
                symbol: "terminal", group: .advanced, order: 1
            ),
            ProfileActionOption(
                id: "runShortcut", action: .runShortcut(""), title: L("Run a shortcut"),
                subtitle: L("Run a shortcut from the Shortcuts app when the profile turns on (not undone)"),
                symbol: "arrow.up.forward.app", group: .advanced
            ),
        ]
    }

    func handles(_ action: ProfileAction) -> Bool {
        switch action {
        case .volume, .runShortcut, .runScripts: true
        default: false
        }
    }

    func captureProfileBaseline(for action: ProfileAction) -> ProfileBaseline {
        switch action {
        case .volume:
            let current = SystemVolume.volume
            return ProfileBaseline {
                if let current { _ = SystemVolume.set(current) }
            }
        default:
            return .none
        }
    }

    func applyProfileAction(_ action: ProfileAction) {
        switch action {
        case .volume(let percent):
            _ = SystemVolume.set(Float(min(max(percent, 0), 100)) / 100)
        case .runShortcut(let name):
            runShortcut(name)
        case .runScripts(let lines):
            runScripts(lines)
        default:
            break
        }
    }

    /// Runs each non-empty line with the shell, one after the other, off the main thread. Like
    /// shortcuts, scripts cannot be undone, so they only run when a profile turns on.
    private func runScripts(_ lines: [String]) {
        let commands = lines.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        guard !commands.isEmpty else { return }
        Task.detached {
            for command in commands {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/bin/zsh")
                process.arguments = ["-c", command]
                process.standardOutput = FileHandle.nullDevice
                let errors = Pipe()
                process.standardError = errors
                do {
                    try process.run()
                    process.waitUntilExit()
                    guard process.terminationStatus != 0 else { continue }
                    let message = String(data: errors.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
                    Self.log.error("The script \(command, privacy: .public) exited with \(process.terminationStatus): \(message, privacy: .public)")
                } catch {
                    Self.log.error("Could not run the script \(command, privacy: .public): \(error.localizedDescription, privacy: .public)")
                }
            }
        }
    }

    /// Shortcuts cannot be undone, so this only runs when a profile turns on.
    private func runShortcut(_ name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        Task.detached {
            let process = Process()
            process.executableURL = Self.shortcutsTool
            process.arguments = ["run", trimmed]
            let errors = Pipe()
            process.standardError = errors
            do {
                try process.run()
                process.waitUntilExit()
                guard process.terminationStatus != 0 else { return }
                let message = String(data: errors.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
                Self.log.error("Running the shortcut \(trimmed, privacy: .public) failed: \(message, privacy: .public)")
            } catch {
                Self.log.error("Could not run the shortcut \(trimmed, privacy: .public): \(error.localizedDescription, privacy: .public)")
            }
        }
    }
}

/// Applies and undoes extension switches that profiles saved earlier still hold; it offers none.
@MainActor
final class ExtensionSwitchProfileProvider: ProfileActionProvider {
    private let preferences: Preferences

    init(preferences: Preferences) {
        self.preferences = preferences
    }

    /// Nothing is offered: profiles use what an extension can do, not its on/off switch. Only
    /// profiles saved with a switch before still apply and undo it.
    var profileActionOptions: [ProfileActionOption] { [] }

    func handles(_ action: ProfileAction) -> Bool {
        if case .switchExtension = action { return true }
        return false
    }

    func captureProfileBaseline(for action: ProfileAction) -> ProfileBaseline {
        guard case .switchExtension(let feature, _) = action else { return .none }
        let wasOn = preferences.isOn(feature)
        return ProfileBaseline { [weak preferences] in
            preferences?.setOn(feature, wasOn)
        }
    }

    func applyProfileAction(_ action: ProfileAction) {
        guard case .switchExtension(let feature, let isOn) = action else { return }
        preferences.setOn(feature, isOn)
    }
}
