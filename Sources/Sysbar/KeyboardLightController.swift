import Combine
import Foundation
import SysbarCore

/// The keyboard backlight's on/off state for the UI. One for the app: the Settings page and the
/// Command Bar commands share it, and it re-reads macOS whenever either asks.
@MainActor
final class KeyboardLightController: ObservableObject {
    static let shared = KeyboardLightController()
    private static let lastLevelKey = "keyboardLightLastLevel"

    @Published private(set) var isOn = false
    /// 0 to 1, as the light is now.
    @Published private(set) var level: Float = 0
    @Published private(set) var canSwitch = false
    private let keyboard: KeyboardLightSwitch
    private let driver: KeyboardLightDriver

    /// Whether this Mac has a keyboard backlight at all; the feature is only offered where it does.
    static var isAvailableHere: Bool { KeyboardBacklightClient.shared.isPresent }

    private init() {
        let saved = UserDefaults.standard.object(forKey: Self.lastLevelKey) as? Float
        keyboard = KeyboardLightSwitch(
            backlight: KeyboardBacklightClient.shared, lastOnLevel: saved ?? KeyboardLightSwitch.defaultLevel
        )
        driver = KeyboardLightDriver(backlight: KeyboardBacklightClient.shared, keyboard: keyboard)
        driver.onChange = { [weak self] in self?.refresh() }
        refresh()
    }

    /// Runs the mode the settings name, or ends it.
    func configureMode(_ mode: KeyboardLightMode, idleSeconds: Int, restingPercent: Int, typingPercent: Int) {
        driver.configure(mode: mode, idleSeconds: idleSeconds, restingPercent: restingPercent, typingPercent: typingPercent)
        refresh()
    }

    /// Ends the mode and puts the light back, as the extension is turned off or Sysbar quits.
    func stopMode() {
        driver.stop()
        refresh()
    }

    /// Reads the light again, for a change made with the brightness keys or the lid.
    func refresh() {
        isOn = keyboard.isOn
        level = keyboard.level
        canSwitch = keyboard.canSwitch
    }

    @discardableResult
    func setOn(_ on: Bool) -> Bool {
        let done = keyboard.setOn(on)
        driver.userChangedLevel()
        UserDefaults.standard.set(keyboard.lastOnLevel, forKey: Self.lastLevelKey)
        refresh()
        return done
    }

    @discardableResult
    func setLevel(_ level: Float) -> Bool {
        let done = keyboard.setLevel(level)
        driver.userChangedLevel()
        UserDefaults.standard.set(keyboard.lastOnLevel, forKey: Self.lastLevelKey)
        refresh()
        return done
    }

    @discardableResult
    func toggle() -> Bool { setOn(!keyboard.isOn) }

    func forgetSavedLevel() { UserDefaults.standard.removeObject(forKey: Self.lastLevelKey) }
}

extension FeatureID {
    /// Whether this Mac can use the feature at all: Keyboard light needs a built-in backlight.
    var isOfferedHere: Bool { self != .keyboardLight || KeyboardBacklightClient.shared.isPresent }
}
