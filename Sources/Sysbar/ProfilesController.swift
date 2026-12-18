import Combine
import Foundation
import SysbarCore

/// Applies the profile that is on and puts back what it changed when another profile takes over
/// or it ends. The choice of profile is in `ProfileEngine`; the actions themselves come from the
/// providers of the extensions that offer them (keep awake, keyboard light, fans, timers,
/// extensions' switches) and from Sysbar's own volume and shortcut actions.
@MainActor
final class ProfilesController: ObservableObject {
    @Published private(set) var activeProfileID: UUID?

    private var engine = ProfileEngine()
    /// The profile whose actions are applied now, with the actions as they were applied; kept even
    /// after the profile is deleted or edited so its changes can be undone.
    private var appliedProfile: Profile?
    private var baselines: [ProfileAction.Target: ProfileBaseline] = [:]
    private let providers: [ProfileActionProvider]

    init(providers: [ProfileActionProvider]) {
        self.providers = providers
    }

    /// Whether this profile is the one on now.
    func isActive(_ id: UUID) -> Bool { activeProfileID == id }

    /// Every action the features and extensions offer right now, for the Add action picker.
    var actionOptions: [ProfileActionOption] {
        providers.flatMap(\.profileActionOptions).filter(\.isAvailable).sorted { lhs, rhs in
            if lhs.order != rhs.order { return lhs.order < rhs.order }
            return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
        }
    }

    /// Picks the profile that should be on for `context` and applies any change.
    func evaluate(profiles: [Profile], context: ProfileContext) {
        apply(engine.evaluate(profiles: profiles, context: context), profiles: profiles)
    }

    /// Called when the settings changed. If the applied profile's actions changed, it is put back
    /// and applied again with the new actions; otherwise only the winner is worked out again.
    func update(profiles: [Profile], context: ProfileContext) {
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

    /// Turns a profile on by hand, or back to the automatic choice when it already was.
    func toggleByHand(_ id: UUID, profiles: [Profile], context: ProfileContext) {
        let transition = engine.isPinned(id)
            ? engine.unpin(profiles: profiles, context: context)
            : engine.pin(id, profiles: profiles, context: context)
        apply(transition, profiles: profiles)
    }

    /// Ends what is applied, putting everything back. Called when Sysbar quits.
    func reset() {
        apply(engine.reset(), profiles: [])
    }

    private func provider(for action: ProfileAction) -> ProfileActionProvider? {
        providers.first { $0.handles(action) }
    }

    private func apply(_ transition: ProfileTransition, profiles: [Profile]) {
        guard transition.isChanged else {
            publish()
            return
        }
        let newProfile = transition.activated.flatMap { id in profiles.first { $0.id == id } }
        let newActions = newProfile?.actions ?? []
        let newTargets = Set(newActions.map(\.target))

        // Put back every setting the new profile does not control anymore.
        for target in Array(baselines.keys) where !newTargets.contains(target) {
            baselines.removeValue(forKey: target)?.restore()
        }
        // Record what a newly controlled setting looked like before touching it.
        for action in newActions where baselines[action.target] == nil {
            guard let provider = provider(for: action) else { continue }
            baselines[action.target] = provider.captureProfileBaseline(for: action)
        }
        // Applies only when a profile starts or changes; leaving a profile just restores.
        if transition.activated != nil {
            for action in newActions.sorted(by: { $0.applyOrder < $1.applyOrder }) {
                provider(for: action)?.applyProfileAction(action)
            }
        }
        appliedProfile = newProfile
        publish()
    }

    private func publish() {
        activeProfileID = engine.activeProfileID
    }

    private func restoreAll() {
        for target in Array(baselines.keys) {
            baselines.removeValue(forKey: target)?.restore()
        }
    }
}
