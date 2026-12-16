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

    /// Runs the chosen mode while the extension is on, and ends it, putting the light back, when it is off.
    func sync() {
        let prefs = host.preferences
        guard isOn, KeyboardLightController.isAvailableHere else { return controller.stopMode() }
        controller.configureMode(
            prefs.keyboardLightMode, idleSeconds: prefs.keyboardLightIdleSeconds,
            restingPercent: prefs.keyboardLightResting, typingPercent: prefs.keyboardLightTyping
        )
    }

    func appWillTerminate() { controller.stopMode() }

    func notchFeature(_ snapshot: Snapshot) -> NotchFeature? {
        guard isOn, KeyboardLightController.isAvailableHere else { return nil }
        // Typing glow turns the light on and off with every burst of typing: the icon shows the mode instead.
        let glows = host.preferences.keyboardLightMode == .typingGlow
        let value = glows ? L("Typing glow") : controller.isOn ? L("On") : L("Off")
        return NotchFeature(section: .keyboardLight, kind: .keyboardLight(isOn: glows || controller.isOn), value: value)
    }

    func uninstall() {
        controller.stopMode()
        controller.forgetSavedLevel()
    }

    func commandItems() -> [CommandItem] {
        // Typing glow sets the light itself, so there is nothing to switch by hand.
        guard isOn, KeyboardLightController.isAvailableHere, host.preferences.keyboardLightMode != .typingGlow else { return [] }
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
