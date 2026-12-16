import CoreGraphics
import Foundation
import SysbarCore

/// Runs the keyboard light's modes. It only reads how long ago the keyboard and mouse were last used,
/// which needs no permission and says nothing about which keys were pressed.
///
/// While a mode runs it changes the light, so the level the user had is saved first and put back when
/// the mode ends, when Sysbar quits and, if Sysbar was killed, at the next launch.
@MainActor
final class KeyboardLightDriver {
    private static let baseKey = "keyboardLightBaseLevel"
    private static let idleTick: TimeInterval = 1
    private static let glowTick: TimeInterval = 1.0 / 60
    /// Any kind of input: the all-ones event type CoreGraphics counts every event under.
    fileprivate static let anyInput = CGEventType(rawValue: ~0)!

    private let backlight: KeyboardBacklight
    private let keyboard: KeyboardLightSwitch
    private var timer: Timer?
    private var mode = KeyboardLightMode.manual
    /// Set while the idle mode has put the light out: the level to bring back.
    private var levelBeforeIdle: Float?
    private var glow = TypingGlow(restingPercent: KeyboardLightSettings.defaultResting, typingPercent: KeyboardLightSettings.defaultTyping)
    /// What the light was last told: nil before the mode starts, so the first tick sets it.
    private var isGlowing: Bool?
    private var idleThreshold = KeyboardLightSettings.defaultIdleSeconds
    /// Called after the light changed, so the UI reads it again.
    var onChange: (() -> Void)?
    /// Seconds since the last input of any kind, and since the last key press; read from the system,
    /// and replaced in tests.
    private let secondsSinceInput: () -> Double
    private let secondsSinceKey: () -> Double

    init(
        backlight: KeyboardBacklight, keyboard: KeyboardLightSwitch,
        secondsSinceInput: @escaping () -> Double = {
            CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: KeyboardLightDriver.anyInput)
        },
        secondsSinceKey: @escaping () -> Double = {
            CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown)
        }
    ) {
        self.backlight = backlight
        self.keyboard = keyboard
        self.secondsSinceInput = secondsSinceInput
        self.secondsSinceKey = secondsSinceKey
        recoverAfterCrash()
    }

    /// Starts, changes or stops the mode. Called whenever a setting changes, so the same mode again
    /// only updates its numbers.
    func configure(mode newMode: KeyboardLightMode, idleSeconds: Int, restingPercent: Int, typingPercent: Int) {
        idleThreshold = KeyboardLightSettings.idleSeconds(idleSeconds)
        glow = TypingGlow(restingPercent: restingPercent, typingPercent: typingPercent)
        guard newMode != mode else { return }
        stop()
        mode = newMode
        guard newMode != .manual, backlight.isPresent else { return }
        UserDefaults.standard.set(backlight.level, forKey: Self.baseKey)
        isGlowing = nil
        let interval = newMode == .typingGlow ? Self.glowTick : Self.idleTick
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    /// Ends the mode and puts the light back as the user had it.
    func stop() {
        timer?.invalidate()
        timer = nil
        levelBeforeIdle = nil
        mode = .manual
        restoreBase()
    }

    private func restoreBase() {
        guard let base = UserDefaults.standard.object(forKey: Self.baseKey) as? Float else { return }
        UserDefaults.standard.removeObject(forKey: Self.baseKey)
        if keyboard.canSwitch { backlight.setLevel(base) }
        onChange?()
    }

    /// Sysbar was killed while a mode ran: the light may still be where the mode left it.
    private func recoverAfterCrash() { restoreBase() }

    private func tick() {
        guard keyboard.canSwitch else { return }
        switch mode {
        case .manual: break
        case .offWhenIdle: tickIdle()
        case .typingGlow: tickGlow()
        }
    }

    private func tickIdle() {
        let idle = secondsSinceInput()
        let action = KeyboardLightIdle.action(
            idleSeconds: idle, threshold: idleThreshold, isDimmed: levelBeforeIdle != nil, isLit: keyboard.isOn
        )
        switch action {
        case .dim:
            levelBeforeIdle = backlight.level
            backlight.setLevel(0)
        case .restore:
            if let level = levelBeforeIdle { backlight.setLevel(level) }
            levelBeforeIdle = nil
        case .none: return
        }
        onChange?()
    }

    /// Tells the light only when the typist starts or stops, and leaves the fade to the keyboard.
    private func tickGlow() {
        let glowing = glow.isGlowing(secondsSinceKey: secondsSinceKey())
        guard glowing != isGlowing else { return }
        isGlowing = glowing
        backlight.writeLevel(glow.level(isGlowing: glowing))
    }
}
