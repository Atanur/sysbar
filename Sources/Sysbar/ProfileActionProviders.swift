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
    case mac, extensions, advanced

    var id: String { rawValue }

    var title: String {
        switch self {
        case .mac: L("On this Mac")
        case .extensions: L("Extensions")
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
                symbol: "speaker.wave.2", group: .mac, order: 4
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
        case .volume, .runShortcut: true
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
        default:
            break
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

/// Turns any of Sysbar's extensions on or off through its switch, as the Extensions page does.
@MainActor
final class ExtensionSwitchProfileProvider: ProfileActionProvider {
    private let preferences: Preferences

    init(preferences: Preferences) {
        self.preferences = preferences
    }

    var profileActionOptions: [ProfileActionOption] {
        FeatureID.allCases
            .filter { $0 != .devices }
            .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
            .map { feature in
                ProfileActionOption(
                    id: "extension:\(feature.rawValue)",
                    action: .switchExtension(feature: feature, isOn: true),
                    title: feature.title,
                    subtitle: L("Turn this extension on or off"),
                    symbol: feature.symbol,
                    group: .extensions
                )
            }
    }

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
