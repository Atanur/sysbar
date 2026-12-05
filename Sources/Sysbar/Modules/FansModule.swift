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
