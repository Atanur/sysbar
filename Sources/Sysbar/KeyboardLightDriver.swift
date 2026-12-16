import CoreGraphics
import Foundation
import SysbarCore

/// Ticks the keyboard light's modes and feeds them what they need from the system. "Off when idle"
/// reads how long ago the keyboard and mouse were last used; "Typing glow" and "Typing speed" ask
/// `TypingMonitor` only whether a key is down and how many went down. None keeps which keys were pressed. The modes themselves are in
/// `KeyboardLightModeEngine`.
@MainActor
final class KeyboardLightDriver {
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
    private var timerInterval: Double?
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
    func configure(mode: KeyboardLightMode, settings: KeyboardLightModeSettings) {
        engine.configure(mode: mode, settings: settings)
        let listens = engine.mode == .typingGlow || engine.mode == .typingSpeed
        if listens { TypingMonitor.shared.start() } else { TypingMonitor.shared.stop() }
        updateTimer()
    }

    /// Ends the mode and every signal, and puts the light back as the user had it.
    func stop() {
        TypingMonitor.shared.stop()
        engine.clearSignals()
        engine.stop()
        updateTimer()
    }

    /// The user set the light by hand, from Sysbar.
    func userChangedLevel() { engine.userChangedLevel() }

    /// Blinks the light, then gives it back to the mode.
    func flash(count: Int) {
        engine.flash(count: count, now: ProcessInfo.processInfo.systemUptime)
        updateTimer()
    }

    func setSignal(_ signal: KeyboardLightSignal, active: Bool) {
        engine.setSignal(signal, active: active)
        updateTimer()
    }

    /// Runs the timer as often as the engine needs now, or not at all.
    private func updateTimer() {
        let interval = engine.tickInterval
        guard interval != timerInterval else { return }
        timer?.invalidate()
        timer = nil
        timerInterval = interval
        finishRestore()
        guard let interval else { return }
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        timer.tolerance = interval / 10
        // Common modes, so it keeps running while one of Sysbar's own sliders or menus is tracked.
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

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
            keys: { TypingMonitor.shared.activity() },
            now: ProcessInfo.processInfo.systemUptime
        )
        // The modes that set the brightness themselves change it all the time, and so does a signal: the
        // UI shows the mode and the user's own level, not each change.
        if changed, !engine.mode.setsBrightnessItself, !engine.isShowingSignal { onChange?() }
        updateTimer()
    }
}
