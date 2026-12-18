import Combine
import Foundation
import OSLog
import SysbarCore

/// Applies the profile that is on and puts back what it changed when another profile takes over
/// or it ends. The choice of profile is in `ProfileEngine`; this side owns the real settings:
/// keep awake, the keyboard light, the volume and running a shortcut.
@MainActor
final class ProfilesController: ObservableObject {
    /// What a controlled setting looked like before any profile touched it, so it can be put back.
    private enum Baseline {
        /// Keep awake was on with this plan (nil when it was off).
        case keepAwake(wasActive: Bool, plan: KeepAwakeController.Plan?)
        case keyboardLight(isOn: Bool, level: Float)
        /// Nil when the output had no volume to read.
        case volume(Float?)
        case none
    }

    @Published private(set) var activeProfileID: UUID?
    @Published private(set) var manualProfileID: UUID?

    nonisolated private static let log = Logger(subsystem: "com.atanur.sysbar", category: "profiles")
    nonisolated private static let shortcutsTool = URL(fileURLWithPath: "/usr/bin/shortcuts")

    private var engine = ProfileEngine()
    /// The profile whose actions are applied now, with the actions as they were applied; kept even
    /// after the profile is deleted or edited so its changes can be undone.
    private var appliedProfile: Profile?
    private var baselines: [ProfileAction.Kind: Baseline] = [:]
    /// The latest Mac context, so the settings page can turn a profile on or off by hand.
    private var lastContext: ProfileContext?
    private let keepAwake: KeepAwakeController
    private let keyboardLight: KeyboardLightController

    init(keepAwake: KeepAwakeController, keyboardLight: KeyboardLightController) {
        self.keepAwake = keepAwake
        self.keyboardLight = keyboardLight
    }

    /// Whether this profile is the one on now, automatically or by hand.
    func isActive(_ id: UUID) -> Bool { activeProfileID == id }

    /// Whether this profile is on because it was turned on by hand.
    func isManualOverride(_ id: UUID) -> Bool { manualProfileID == id }

    /// Picks the profile that should be on for `context` and applies any change.
    func evaluate(profiles: [Profile], context: ProfileContext) {
        lastContext = context
        apply(engine.evaluate(profiles: profiles, context: context), profiles: profiles)
    }

    /// Turns a profile on by hand, or lets go of the manual override with nil.
    func setManual(_ id: UUID?, profiles: [Profile], context: ProfileContext) {
        lastContext = context
        apply(engine.setManual(id, profiles: profiles, context: context), profiles: profiles)
    }

    /// Turns a profile on by hand, or lets go of the manual override with nil, using the latest
    /// context the module evaluated.
    func setManual(_ id: UUID?, profiles: [Profile]) {
        setManual(id, profiles: profiles, context: lastContext ?? ProfileContext())
    }

    /// Called when the settings changed. If the applied profile's actions changed, it is put back
    /// and applied again with the new actions; otherwise only the winner is worked out again.
    func update(profiles: [Profile], context: ProfileContext) {
        lastContext = context
        if let applied = appliedProfile {
            if let current = profiles.first(where: { $0.id == applied.id }) {
                if current.actions != applied.actions {
                    _ = engine.invalidateActive()
                    restoreAll()
                    appliedProfile = nil
                } else {
                    appliedProfile = current
                }
            }
        }
        evaluate(profiles: profiles, context: context)
        publish()
    }

    /// Ends the manual override and what is applied, putting everything back. Called when Profiles
    /// is turned off, removed or Sysbar quits.
    func reset() {
        apply(engine.reset(), profiles: [])
    }

    private func apply(_ transition: ProfileTransition, profiles: [Profile]) {
        guard transition.isChanged else {
            publish()
            return
        }
        let newProfile = transition.activated.flatMap { id in profiles.first { $0.id == id } }
        let newActions = newProfile?.actions ?? []
        let newKinds = Set(newActions.map(\.kind))

        // Put back every kind the new profile does not control anymore.
        for kind in Array(baselines.keys) where !newKinds.contains(kind) {
            restore(kind)
        }
        // Record what a newly controlled setting looked like before touching it.
        for kind in newKinds where baselines[kind] == nil {
            baselines[kind] = captureBaseline(kind)
        }
        // Applies only when a profile starts or changes; leaving a profile just restores.
        if transition.activated != nil {
            for action in newActions { apply(action) }
        }
        appliedProfile = newProfile
        publish()
    }

    private func publish() {
        activeProfileID = engine.activeProfileID
        manualProfileID = engine.manualProfileID
    }

    private func restoreAll() {
        for kind in Array(baselines.keys) { restore(kind) }
    }

    private func captureBaseline(_ kind: ProfileAction.Kind) -> Baseline {
        switch kind {
        case .keepAwake:
            switch keepAwake.state {
            case .off:
                return .keepAwake(wasActive: false, plan: nil)
            case .on(let plan, _):
                return .keepAwake(wasActive: true, plan: plan)
            case .outside:
                // Set outside Sysbar: putting it back as an ordinary keep-awake is as close as it gets.
                return .keepAwake(wasActive: true, plan: .duration(.untilOff))
            }
        case .keyboardLight:
            keyboardLight.refresh()
            return .keyboardLight(isOn: keyboardLight.isOn, level: keyboardLight.level)
        case .volume:
            return .volume(SystemVolume.volume)
        case .runShortcut:
            return .none
        }
    }

    private func restore(_ kind: ProfileAction.Kind) {
        guard let baseline = baselines.removeValue(forKey: kind) else { return }
        switch baseline {
        case .keepAwake(let wasActive, let plan):
            if wasActive, let plan {
                keepAwake.start(plan)
            } else if keepAwake.isActive {
                keepAwake.stop()
            }
        case .keyboardLight(let isOn, let level):
            if isOn {
                _ = keyboardLight.setLevel(level)
            } else {
                _ = keyboardLight.setOn(false)
            }
        case .volume(let volume):
            if let volume { _ = SystemVolume.set(volume) }
        case .none:
            break
        }
    }

    private func apply(_ action: ProfileAction) {
        switch action {
        case .keepAwake(let choice):
            switch choice {
            case .off:
                if keepAwake.isActive { keepAwake.stop() }
            case .untilTurnedOff:
                keepAwake.start(.duration(.untilOff))
            case .whilePluggedIn:
                keepAwake.start(.whileCharging)
            case .oneHour:
                keepAwake.start(.duration(.oneHour))
            case .fourHours:
                keepAwake.start(.duration(.fourHours))
            }
        case .keyboardLight(let light):
            switch light {
            case .off:
                _ = keyboardLight.setOn(false)
            case .on(let percent):
                _ = keyboardLight.setLevel(Float(min(max(percent, 1), 100)) / 100)
            }
        case .volume(let percent):
            _ = SystemVolume.set(Float(min(max(percent, 0), 100)) / 100)
        case .runShortcut(let name):
            runShortcut(name)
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
