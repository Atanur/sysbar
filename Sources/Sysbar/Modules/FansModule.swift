import AppKit
import SysbarCore

/// Temperatures and fans: each part's temperature, the heat warning, and the fans set by hand
/// through the helper.
@MainActor
final class FansModule: SysbarModule {
    let feature = FeatureID.fans
    private unowned let host: ModuleHost
    let controller: FanController

    private var isOn: Bool { host.preferences.showsFanButton }

    init(host: ModuleHost, helper: HelperConnection) {
        self.host = host
        controller = FanController(helper: helper)
    }

    /// Turned off, nothing is left to see or end fans set by hand, so they go back to automatic.
    func sync() {
        if !isOn, controller.mode.isManual { controller.setAutomatic() }
    }

    func uninstall() {
        if controller.mode.isManual { controller.setAutomatic() }
    }

    func notchFeature(_ snapshot: Snapshot) -> NotchFeature? {
        guard isOn, let thermal = snapshot.thermal else { return nil }
        let speeds = thermal.fans.map(\.rpm)
        let state = FanState(isManual: controller.mode.isManual, rpm: speeds.isEmpty ? nil : speeds.reduce(0, +) / Double(speeds.count))
        let heat = host.heatWarning
        return NotchFeature(
            section: .fans, kind: .fans(state: state, load: thermal.fanFraction ?? 0, heat: heat?.level),
            value: [heat?.text, state.accessibilityText].compactMap { $0 }.joined(separator: ", ")
        )
    }
}

extension FansModule: ProfileActionProvider {
    var profileActionProvider: ProfileActionProvider? { self }

    var profileActionOptions: [ProfileActionOption] {
        let here = FanController.macHasFans
        return [
            ProfileActionOption(
                id: "fan.automatic", action: .fan(.automatic), title: L("Automatic"),
                subtitle: L("Let macOS control the fans"), symbol: "fan", group: .fans,
                order: 0, isAvailable: here
            ),
            ProfileActionOption(
                id: "fan.manual", action: .fan(.manual(percent: 60)), title: L("Manual"),
                subtitle: L("At a speed you choose"), symbol: "fan.fill", group: .fans,
                order: 1, isAvailable: here
            ),
        ]
    }

    func handles(_ action: ProfileAction) -> Bool {
        if case .fan = action { return true }
        return false
    }

    func captureProfileBaseline(for action: ProfileAction) -> ProfileBaseline {
        let mode = controller.mode
        return ProfileBaseline { [weak self] in
            guard let self else { return }
            switch mode {
            case .automatic: self.controller.setAutomatic()
            case .manual(let fraction): self.controller.setManual(fraction)
            }
        }
    }

    func applyProfileAction(_ action: ProfileAction) {
        guard case .fan(let choice) = action else { return }
        switch choice {
        case .automatic:
            controller.setAutomatic()
        case .manual(let percent):
            controller.setManual(Double(min(max(percent, 0), 100)) / 100)
        }
    }
}
