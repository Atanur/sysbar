import AppKit
import SysbarCore

/// Keyboard light: turns the MacBook's keyboard backlight on and off from the Command Bar and Settings.
@MainActor
final class KeyboardLightModule: SysbarModule {
    let feature = FeatureID.keyboardLight
    private unowned let host: ModuleHost
    private let controller = KeyboardLightController.shared

    private var isOn: Bool { host.preferences.keyboardLightEnabled }

    init(host: ModuleHost) { self.host = host }

    func panelWillOpen() { controller.refresh() }

    func uninstall() { controller.forgetSavedLevel() }

    func commandItems() -> [CommandItem] {
        guard isOn, KeyboardLightController.isAvailableHere else { return [] }
        controller.refresh()
        let words = ["keyboard", "backlight", "light", "keyboard light", L("Keyboard light")]
        let titleOn = L("Turn Keyboard Light On"), titleOff = L("Turn Keyboard Light Off")
        return [
            sysbarCommand("keyboardLight.toggle", controller.isOn ? titleOff : titleOn, "light.max", keywords: words) { [weak self] in
                self?.controller.toggle()
            },
        ]
    }
}
