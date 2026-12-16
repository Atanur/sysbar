import CoreGraphics
import Foundation
import SysbarCore

/// Ticks the keyboard light's modes and feeds them what they need from the system. "Off when idle"
/// reads how long ago the keyboard and mouse were last used; "Typing glow" asks `TypingMonitor` only
/// whether any key is down right now. Neither keeps which keys were pressed. The modes themselves are in
/// `KeyboardLightModeEngine`.
@MainActor
final class KeyboardLightDriver {
    private static let idleTick: TimeInterval = 1
    private static let glowTick: TimeInterval = 1.0 / 60
    /// How often a level that could not be put back (the lid was closed) is tried again.
    private static let restoreRetry: TimeInterval = 2
    /// Any kind of input: the all-ones event type CoreGraphics counts every event under.
    private static let anyInput = CGEventType(rawValue: ~0)!

    /// The level the user had, kept in the settings so it survives Sysbar being killed.
    private final class DefaultsStore: KeyboardLightBaseStore {
        private static let key = "keyboardLightBaseLevel"

        var baseLevel: Float? {
            get { UserDefaults.standard.object(forKey: Self.key) as? Float }
            set {
                if let newValue { UserDefaults.standard.set(newValue, forKey: Self.key) } else { UserDefaults.standard.removeObject(forKey: Self.key) }
            }
        }
    }

    private let engine: KeyboardLightModeEngine
    private var timer: Timer?
    private var restoreTimer: Timer?
    /// Called after the light changed, so the UI reads it again.
    var onChange: (() -> Void)?

    init(backlight: KeyboardBacklight, keyboard: KeyboardLightSwitch) {
        engine = KeyboardLightModeEngine(backlight: backlight, keyboard: keyboard, store: DefaultsStore())
        // Sysbar was killed while a mode ran: the light may still be where the mode left it.
        finishRestore()
    }

    var mode: KeyboardLightMode { engine.mode }

    /// Starts, changes or stops the mode. Called whenever a setting changes.
    func configure(mode newMode: KeyboardLightMode, idleSeconds: Int, restingPercent: Int, typingPercent: Int) {
        let oldMode = engine.mode
        engine.configure(mode: newMode, idleSeconds: idleSeconds, restingPercent: restingPercent, typingPercent: typingPercent)
        guard engine.mode != oldMode else { return }
        timer?.invalidate()
        timer = nil
        finishRestore()
        if engine.mode == .typingGlow { TypingMonitor.shared.start() } else { TypingMonitor.shared.stop() }
        guard engine.mode != .manual else { return }
        let interval = engine.mode == .typingGlow ? Self.glowTick : Self.idleTick
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        timer.tolerance = interval / 10
        // Common modes, so it keeps running while one of Sysbar's own sliders or menus is tracked.
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// Ends the mode and puts the light back as the user had it.
    func stop() {
        timer?.invalidate()
        timer = nil
        TypingMonitor.shared.stop()
        engine.stop()
        finishRestore()
    }

    /// The user set the light by hand, from Sysbar.
    func userChangedLevel() { engine.userChangedLevel() }

    /// Keeps trying to put the user's level back while the lid is closed, and tells the UI when it is.
    private func finishRestore() {
        restoreTimer?.invalidate()
        restoreTimer = nil
        guard engine.hasPendingRestore else { return }
        if engine.restoreBase() { onChange?(); return }
        let timer = Timer(timeInterval: Self.restoreRetry, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.finishRestore() }
        }
        RunLoop.main.add(timer, forMode: .common)
        restoreTimer = timer
    }

    private func tick() {
        let changed = engine.tick(
            secondsSinceInput: { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: Self.anyInput) },
            anyKeyDown: { TypingMonitor.shared.anyKeyDown() },
            now: ProcessInfo.processInfo.systemUptime
        )
        // Typing glow changes the light with every burst of typing; the UI shows the mode, not each flip.
        if changed, engine.mode == .offWhenIdle { onChange?() }
    }
}
