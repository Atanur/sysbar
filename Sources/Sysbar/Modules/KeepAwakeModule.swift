import AppKit
import SysbarCore

/// Keep awake: keeps the Mac from sleeping for a while, until turned off, while charging or while an
/// app is open; with the lid closed through the helper, and by moving the pointer now and then.
@MainActor
final class KeepAwakeModule: SysbarModule {
    let feature = FeatureID.keepAwake
    private unowned let host: ModuleHost
    let controller: KeepAwakeController

    private var preferences: Preferences { host.preferences }
    private var isOn: Bool { preferences.showsKeepAwakeButton }

    init(host: ModuleHost, helper: HelperConnection) {
        self.host = host
        controller = KeepAwakeController(helper: helper)
        controller.mouseWait = { [weak self] in self?.preferences.keepAwakeMouseIdle ?? MouseWander.idleSecondsBeforeMoving }
        // A setting an earlier run left behind is turned off, or shown if someone else set it.
        controller.refreshFromSystem()
    }

    /// Turned off, nothing is left to see or end what it started, so that ends with it.
    func sync() {
        if !isOn, case .on = controller.state { controller.stop() }
    }

    func appWillTerminate() { controller.appWillTerminate() }

    func receive(_ snapshot: Snapshot) {
        controller.evaluate(battery: snapshot.battery, lowBatteryPercent: preferences.keepAwakeLowBattery)
    }

    func panelWillOpen() { controller.refreshFromSystem() }

    func uninstall() {
        controller.stop()
        for key in ["keepAwakeSetBySysbar", "keepAwakeMovesMouse"] { UserDefaults.standard.removeObject(forKey: key) }
    }

    func notchFeature(_ snapshot: Snapshot) -> NotchFeature? {
        guard isOn else { return nil }
        let value = controller.isActive
            ? (KeepAwakeController.hasLid ? L("Lid closed, Mac awake") : L("Mac kept awake"))
            : L("Off")
        return NotchFeature(section: .keepAwake, kind: .keepAwake(isActive: controller.isActive), value: value)
    }

    func commandItems() -> [CommandItem] {
        guard isOn else { return [] }
        let words = ["keep awake", "caffeinate", "awake", L("Keep awake")]
        let start: (KeepAwakeDuration) -> @MainActor () -> Void = { duration in { [weak self] in self?.controller.start(.duration(duration)) } }
        var items = [
            sysbarCommand("awake.1h", L("Keep Awake for 1 Hour"), "cup.and.saucer", keywords: words, perform: start(.oneHour)),
            sysbarCommand("awake.4h", L("Keep Awake for 4 Hours"), "cup.and.saucer", keywords: words, perform: start(.fourHours)),
            sysbarCommand("awake.on", L("Keep Awake Until Turned Off"), "cup.and.saucer", keywords: words, perform: start(.untilOff)),
        ]
        if controller.isActive {
            items.append(sysbarCommand("awake.stop", L("Stop Keeping Awake"), "moon.zzz", keywords: words) { [weak self] in
                self?.controller.stop()
            })
        }
        return items
    }
}

extension KeepAwakeModule: ProfileActionProvider {
    var profileActionProvider: ProfileActionProvider? { self }

    var profileActionOptions: [ProfileActionOption] {
        [ProfileActionOption(
            id: "keepAwake", action: .keepAwake(.untilTurnedOff), title: L("Keep awake"),
            subtitle: L("Keep the Mac awake (until turned off, while plugged in, for 1 or 4 hours), or turn it off"),
            symbol: KeepAwakeController.hasLid ? "laptopcomputer" : "cup.and.saucer", group: .mac, order: 0
        )]
    }

    func handles(_ action: ProfileAction) -> Bool {
        if case .keepAwake = action { return true }
        return false
    }

    func captureProfileBaseline(for action: ProfileAction) -> ProfileBaseline {
        switch controller.state {
        case .off:
            return ProfileBaseline { [weak self] in
                guard let self, self.controller.isActive else { return }
                self.controller.stop()
            }
        case .on(let plan, _):
            return ProfileBaseline { [weak self] in self?.controller.start(plan) }
        case .outside:
            // Set outside Sysbar: putting it back as an ordinary keep-awake is as close as it gets.
            return ProfileBaseline { [weak self] in self?.controller.start(.duration(.untilOff)) }
        }
    }

    func applyProfileAction(_ action: ProfileAction) {
        guard case .keepAwake(let choice) = action else { return }
        switch choice {
        case .off:
            if controller.isActive { controller.stop() }
        case .untilTurnedOff:
            controller.start(.duration(.untilOff))
        case .whilePluggedIn:
            controller.start(.whileCharging)
        case .oneHour:
            controller.start(.duration(.oneHour))
        case .fourHours:
            controller.start(.duration(.fourHours))
        }
    }
}
