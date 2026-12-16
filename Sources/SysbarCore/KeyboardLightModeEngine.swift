import Foundation

/// Where the level the user had is kept while a mode changes the light, so it survives Sysbar being killed.
public protocol KeyboardLightBaseStore: AnyObject {
    var baseLevel: Float? { get set }
}

/// Runs the keyboard light's modes, one tick at a time. It owns no timer and reads no input itself:
/// the app ticks it and tells it how long the Mac was left alone and whether a key is down.
///
/// While a mode has changed the light, the level the user had is in the store. It is saved only when
/// none is saved already, so a level left by an earlier run or by a closed lid is never replaced by a
/// mode's own level, and it is put back only when macOS will take it.
public final class KeyboardLightModeEngine {
    /// How often each thing needs a tick.
    private static let fastTick = 1.0 / 60
    private static let slowTick = 0.1
    private static let idleTick = 1.0

    private let backlight: KeyboardBacklight
    private let keyboard: KeyboardLightSwitch
    private let store: KeyboardLightBaseStore

    public private(set) var mode = KeyboardLightMode.manual
    private var settings = KeyboardLightModeSettings(
        idleSeconds: KeyboardLightSettings.defaultIdleSeconds,
        restingPercent: KeyboardLightSettings.defaultResting, typingPercent: KeyboardLightSettings.defaultTyping,
        breathLowPercent: KeyboardLightSettings.defaultBreathLow, breathHighPercent: KeyboardLightSettings.defaultBreathHigh,
        breathSeconds: KeyboardLightSettings.defaultBreathSeconds
    )
    /// Set while the idle mode has put the light out: the level to bring back.
    private var levelBeforeIdle: Float?
    /// What each mode last told the light: nil when it must be told again at the next tick.
    private var isGlowing: Bool?
    private var breathStep: Int?
    private var speedLevel: Float?
    private var lastSpeedWrite = -Double.infinity
    private var typing = TypingTracker()
    private var speed = TypingSpeedMeter()
    private var couldSwitch = true

    /// A flash that is running: when it began and how many blinks it has.
    private var flash: (start: Double, count: Int)?
    private var signals = Set<KeyboardLightSignal>()
    /// What a signal last told the light, and whether one has the light now.
    private var signalStep: String?
    private var signalHasLight = false

    public init(backlight: KeyboardBacklight, keyboard: KeyboardLightSwitch, store: KeyboardLightBaseStore) {
        self.backlight = backlight
        self.keyboard = keyboard
        self.store = store
    }

    /// Nothing runs, but the user's level could not be put back yet (the lid is closed).
    public var hasPendingRestore: Bool { mode == .manual && !isSignalling && !signalHasLight && store.baseLevel != nil }

    private var isSignalling: Bool { flash != nil || !signals.isEmpty }

    /// How often it wants a tick now; nil when it has nothing to do.
    public var tickInterval: Double? {
        if flash != nil || mode == .typingGlow || mode == .typingSpeed { return Self.fastTick }
        if !signals.isEmpty || signalHasLight || mode == .breathing { return Self.slowTick }
        return mode == .offWhenIdle ? Self.idleTick : nil
    }

    /// Starts, changes or stops the mode. The same mode again only takes the new numbers.
    public func configure(mode newMode: KeyboardLightMode, settings newSettings: KeyboardLightModeSettings) {
        if newSettings != settings { tellAgain() }
        settings = newSettings
        guard newMode != mode else { return }
        stop()
        guard backlight.isPresent else { return }
        mode = newMode
        typing = TypingTracker()
        speed = TypingSpeedMeter()
    }

    /// Ends the mode and puts the light back as the user had it, if macOS will take it now and no
    /// signal has the light.
    public func stop() {
        levelBeforeIdle = nil
        tellAgain()
        mode = .manual
        if !isSignalling { restoreBase() }
    }

    /// Puts the saved level back. False while the lid is closed: it stays saved, to try again.
    @discardableResult
    public func restoreBase() -> Bool {
        guard let base = store.baseLevel else { return true }
        guard keyboard.canSwitch else { return false }
        backlight.setLevel(base)
        store.baseLevel = nil
        return true
    }

    /// The user set the light by hand: that is now the level to keep, whatever was saved before.
    public func userChangedLevel() {
        guard !mode.setsBrightnessItself, !isSignalling else { return }
        levelBeforeIdle = nil
        store.baseLevel = nil
    }

    // MARK: Signals

    /// Blinks the light `count` times, then gives it back to the mode.
    public func flash(count: Int, now: Double) {
        guard backlight.isPresent, count > 0 else { return }
        flash = (now, count)
    }

    public func setSignal(_ signal: KeyboardLightSignal, active: Bool) {
        guard backlight.isPresent else { return }
        if active { signals.insert(signal) } else { signals.remove(signal) }
    }

    /// Ends every signal at once, as the extension is turned off.
    public func clearSignals() {
        flash = nil
        signals.removeAll()
        if signalHasLight { handBack() }
    }

    // MARK: Ticks

    /// One step of whatever runs. Returns whether it changed the light.
    @discardableResult
    public func tick(secondsSinceInput: () -> Double, keys: () -> KeyActivity, now: Double) -> Bool {
        guard mode != .manual || isSignalling || signalHasLight else { return false }
        let canSwitch = keyboard.canSwitch
        defer { couldSwitch = canSwitch }
        guard canSwitch else { return false }
        // The lid was closed: whatever the light was told then did not reach it.
        if !couldSwitch {
            tellAgain()
            signalStep = nil
        }
        if let changed = tickSignal(now: now) { return changed }
        switch mode {
        case .manual: return false
        case .offWhenIdle: return tickIdle(secondsSinceInput())
        case .typingGlow: return tickGlow(keys(), now: now)
        case .breathing: return tickBreathing(now: now)
        case .typingSpeed: return tickSpeed(keys(), now: now)
        }
    }

    /// Drives the signal that has the light, most urgent first. Nil when none does, so the mode runs.
    private func tickSignal(now: Double) -> Bool? {
        if let running = flash {
            let step = Int(((now - running.start) / KeyboardLightSignals.flashStepSeconds).rounded(.down))
            if step < running.count * 2 {
                return signal("flash:\(step)", level: step % 2 == 0 ? 1 : 0, fade: KeyboardLightSignals.flashFadeMilliseconds)
            }
            flash = nil
        }
        if signals.contains(.heat) {
            let half = KeyboardLightSignals.heatPulseSeconds / 2
            let step = Int((now / half).rounded(.down))
            let level = step % 2 == 0 ? KeyboardLightSignals.heatHigh : KeyboardLightSignals.heatLow
            return signal("heat:\(step)", level: level, fade: Int(half * 1000))
        }
        if signals.contains(.recording) {
            return signal("recording", level: KeyboardLightSignals.recordingLevel, fade: KeyboardLightSignals.recordingFadeMilliseconds)
        }
        guard signalHasLight else { return nil }
        handBack()
        return true
    }

    private func signal(_ step: String, level: Float, fade: Int) -> Bool {
        guard step != signalStep else { return false }
        saveBase(backlight.level)
        signalStep = step
        signalHasLight = true
        backlight.writeLevel(level, fadeMilliseconds: fade)
        return true
    }

    /// The last signal ended: the mode tells the light its level again, or the user's level comes back.
    private func handBack() {
        signalStep = nil
        signalHasLight = false
        tellAgain()
        switch mode {
        case .manual:
            restoreBase()
        case .offWhenIdle:
            if levelBeforeIdle != nil { backlight.setLevel(0) } else { restoreBase() }
        case .typingGlow, .breathing, .typingSpeed:
            break
        }
    }

    /// Makes every mode send its level at the next tick, as if it had just started.
    private func tellAgain() {
        isGlowing = nil
        breathStep = nil
        speedLevel = nil
    }

    private func tickIdle(_ idleSeconds: Double) -> Bool {
        let threshold = KeyboardLightSettings.idleSeconds(settings.idleSeconds)
        let action = KeyboardLightIdle.action(
            idleSeconds: idleSeconds, threshold: threshold, isDimmed: levelBeforeIdle != nil, isLit: keyboard.isOn
        )
        switch action {
        case .dim:
            let level = backlight.level
            levelBeforeIdle = level
            saveBase(level)
            backlight.setLevel(0)
        case .restore:
            if let level = levelBeforeIdle { backlight.setLevel(level) }
            levelBeforeIdle = nil
            store.baseLevel = nil
        case .none:
            return false
        }
        return true
    }

    /// Tells the light only when the typist starts or stops, with how long the keyboard is to take
    /// getting there. A key pressed while it falls starts the rise from where the light is.
    private func tickGlow(_ keys: KeyActivity, now: Double) -> Bool {
        let glow = TypingGlow(restingPercent: settings.restingPercent, typingPercent: settings.typingPercent)
        let glowing = typing.isTyping(anyKeyDown: keys.anyKeyDown || keys.presses > 0, now: now, hold: glow.holdSeconds)
        guard glowing != isGlowing else { return false }
        saveBase(backlight.level)
        isGlowing = glowing
        backlight.writeLevel(glow.level(isGlowing: glowing), fadeMilliseconds: glow.fadeMilliseconds(isGlowing: glowing))
        return true
    }

    private func tickBreathing(now: Double) -> Bool {
        let breath = Breathing(lowPercent: settings.breathLowPercent, highPercent: settings.breathHighPercent, seconds: settings.breathSeconds)
        let step = breath.step(at: now)
        guard step != breathStep else { return false }
        saveBase(backlight.level)
        breathStep = step
        backlight.writeLevel(breath.level(step: step), fadeMilliseconds: breath.fadeMilliseconds)
        return true
    }

    private func tickSpeed(_ keys: KeyActivity, now: Double) -> Bool {
        let rate = speed.keysPerSecond(presses: keys.presses, now: now)
        let level = TypingSpeed(restingPercent: settings.restingPercent, typingPercent: settings.typingPercent).level(keysPerSecond: rate)
        guard level != speedLevel, now - lastSpeedWrite >= TypingSpeed.minimumSecondsBetweenLevels else { return false }
        saveBase(backlight.level)
        speedLevel = level
        lastSpeedWrite = now
        backlight.writeLevel(level, fadeMilliseconds: TypingSpeed.fadeMilliseconds)
        return true
    }

    private func saveBase(_ level: Float) {
        if store.baseLevel == nil { store.baseLevel = level }
    }
}
