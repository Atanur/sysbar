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
