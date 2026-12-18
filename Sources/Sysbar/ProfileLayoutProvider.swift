import Foundation
import SysbarCore

extension ProfileAppearance {
    /// Every field filled in from how Sysbar looks now, for "Use current settings" and for putting it back.
    @MainActor
    static func current(of preferences: Preferences) -> ProfileAppearance {
        ProfileAppearance(
            placement: preferences.sysbarPlacement.rawValue, notchDisplays: preferences.notchDisplays.rawValue,
            notchVisibility: preferences.notchVisibility.rawValue, notchOpening: preferences.notchOpening.rawValue,
            notchBackground: preferences.notchBackground.rawValue, notchIconStyle: preferences.notchIconStyle.rawValue,
            notchIconSize: preferences.notchIconSize.rawValue, menuBarStyle: preferences.menuBarStyle.rawValue,
            showsApps: preferences.showsApps
        )
    }

    /// Sets what is filled in. A name this version does not know is skipped, and a value already
    /// there is not written again, so nothing redraws for no reason.
    @MainActor
    func apply(to preferences: Preferences) {
        func set<Value: Equatable>(_ keyPath: ReferenceWritableKeyPath<Preferences, Value>, _ value: Value?) {
            if let value, preferences[keyPath: keyPath] != value { preferences[keyPath: keyPath] = value }
        }
        set(\.sysbarPlacement, placement.flatMap(SysbarPlacement.init(rawValue:)))
        set(\.notchDisplays, notchDisplays.flatMap(NotchDisplayChoice.init(rawValue:)))
        set(\.notchVisibility, notchVisibility.flatMap(NotchIslandVisibility.init(rawValue:)))
        set(\.notchOpening, notchOpening.flatMap(NotchOpening.init(rawValue:)))
        set(\.notchBackground, notchBackground.flatMap(NotchBackground.init(rawValue:)))
        set(\.notchIconStyle, notchIconStyle.flatMap(NotchIconStyle.init(rawValue:)))
        set(\.notchIconSize, notchIconSize.flatMap(NotchIconSize.init(rawValue:)))
        set(\.menuBarStyle, menuBarStyle.flatMap(MenuBarStyle.init(rawValue:)))
        set(\.showsApps, showsApps)
    }
}

extension Preferences {
    /// The extensions a profile can switch: every one that has a switch and exists on this Mac.
    static var profileSwitchableFeatures: [FeatureID] {
        FeatureID.allCases.filter { $0 != .devices && $0.isOfferedHere }
    }

    /// The extensions that are on now, among those a profile can switch.
    func enabledSwitchableFeatures() -> Set<FeatureID> {
        Set(Self.profileSwitchableFeatures.filter { isOn($0) })
    }
}

/// Lends a profile the extensions that are on and the look of the notch or menu bar. They are
/// settings Sysbar keeps, so what they were is also written to disk while a profile has changed
/// them: a crash or a force quit then cannot leave the profile's choices in place of the user's own.
@MainActor
final class LayoutProfileProvider: ProfileActionProvider {
    private struct Saved: Codable {
        var extensions: [FeatureID]?
        var appearance: ProfileAppearance?
    }

    private static let savedKey = "profileLayoutBaseline"

    private let preferences: Preferences
    private let defaults: UserDefaults

    init(preferences: Preferences, defaults: UserDefaults = .standard) {
        self.preferences = preferences
        self.defaults = defaults
        restoreInterruptedChanges()
    }

    var profileActionOptions: [ProfileActionOption] {
        [
            ProfileActionOption(
                id: "extensions", action: .extensionSet(preferences.enabledSwitchableFeatures()),
                title: L("Extensions that are on"),
                subtitle: L("Only the extensions you choose are on; the others are off"),
                symbol: "puzzlepiece.extension", group: .layout, order: 0
            ),
            ProfileActionOption(
                id: "appearance", action: .appearance(ProfileAppearance.current(of: preferences)),
                title: L("Notch and menu bar"),
                subtitle: L("Where Sysbar sits, when its island shows and whether apps are listed"),
                symbol: "rectangle.topthird.inset.filled", group: .layout, order: 1
            ),
        ]
    }

    func handles(_ action: ProfileAction) -> Bool {
        switch action {
        case .extensionSet, .appearance: true
        default: false
        }
    }

    func captureProfileBaseline(for action: ProfileAction) -> ProfileBaseline {
        switch action {
        case .extensionSet:
            let before = Array(preferences.enabledSwitchableFeatures())
            save { $0.extensions = before }
            return ProfileBaseline { [weak self] in
                self?.setExtensions(Set(before))
                self?.save { $0.extensions = nil }
            }
        case .appearance:
            let before = ProfileAppearance.current(of: preferences)
            save { $0.appearance = before }
            return ProfileBaseline { [weak self] in
                guard let self else { return }
                before.apply(to: self.preferences)
                self.save { $0.appearance = nil }
            }
        default:
            return .none
        }
    }

    func applyProfileAction(_ action: ProfileAction) {
        switch action {
        case .extensionSet(let features): setExtensions(features)
        case .appearance(let appearance): appearance.apply(to: preferences)
        default: break
        }
    }

    private func setExtensions(_ on: Set<FeatureID>) {
        for feature in Preferences.profileSwitchableFeatures {
            let wanted = on.contains(feature)
            if preferences.isOn(feature) != wanted { preferences.setOn(feature, wanted) }
        }
    }

    // MARK: Surviving a crash

    private func save(_ change: (inout Saved) -> Void) {
        var saved = loadSaved() ?? Saved()
        change(&saved)
        if saved.extensions == nil, saved.appearance == nil {
            defaults.removeObject(forKey: Self.savedKey)
        } else if let data = try? JSONEncoder().encode(saved) {
            defaults.set(data, forKey: Self.savedKey)
        }
    }

    private func loadSaved() -> Saved? {
        defaults.data(forKey: Self.savedKey).flatMap { try? JSONDecoder().decode(Saved.self, from: $0) }
    }

    /// Sysbar was closed without ending the profile: put back what it saved, before profiles run again.
    private func restoreInterruptedChanges() {
        guard let saved = loadSaved() else { return }
        defaults.removeObject(forKey: Self.savedKey)
        if let features = saved.extensions { setExtensions(Set(features)) }
        saved.appearance?.apply(to: preferences)
    }
}
