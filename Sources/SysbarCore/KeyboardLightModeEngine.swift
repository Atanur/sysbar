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
    private var breathLevel: Float?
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
    /// When this spell of heat began pulsing, and whether it is over with for this spell.
    private var heatStart: Double?
    private var heatIsDone = false
    /// The recording going on is not shown: the light was off or dim already, or a mode follows typing.
    private var recordingIsSkipped = false

    public init(backlight: KeyboardBacklight, keyboard: KeyboardLightSwitch, store: KeyboardLightBaseStore) {
        self.backlight = backlight
        self.keyboard = keyboard
        self.store = store
    }

    /// Nothing runs, but the user's level could not be put back yet (the lid is closed).
    public var hasPendingRestore: Bool { mode == .manual && !ownsLight && !hasSignalToShow && store.baseLevel != nil }

    /// A flash or a signal has the light now: what the light shows is not the user's level.
    public var isShowingSignal: Bool { ownsLight }
    private var ownsLight: Bool { flash != nil || signalHasLight }
    /// A signal that lasts is on and has not been shown, or skipped, yet.
    private var hasSignalToShow: Bool {
        (signals.contains(.heat) && !heatIsDone) || (signals.contains(.recording) && !recordingIsSkipped)
    }
    private var followsTyping: Bool { mode == .typingGlow || mode == .typingSpeed }

    /// How often it wants a tick now; nil when it has nothing to do.
    public var tickInterval: Double? {
        if flash != nil || followsTyping { return Self.fastTick }
        if mode == .breathing { return Breathing.stepSeconds }
        if hasSignalToShow || signalHasLight { return Self.slowTick }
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
        if !ownsLight { restoreBase() }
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
        // With the lid closed nothing was changed, and a level waiting to be put back still is.
        guard !mode.setsBrightnessItself, keyboard.canSwitch else { return }
        levelBeforeIdle = nil
        // While a signal has the light, what the user set is what comes back after it.
        store.baseLevel = ownsLight ? backlight.level : nil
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
        guard !active else { return }
        // The next spell of heat, or the next recording, is looked at afresh.
        switch signal {
        case .heat:
            heatStart = nil
            heatIsDone = false
        case .recording:
            recordingIsSkipped = false
        }
    }

    /// Ends every signal at once, as the extension is turned off.
    public func clearSignals() {
        flash = nil
        signals.removeAll()
        heatStart = nil
        heatIsDone = false
        recordingIsSkipped = false
        if signalHasLight { handBack(isIdle: true) }
    }

    // MARK: Ticks

    /// One step of whatever runs. Returns whether it changed the light.
    @discardableResult
    public func tick(secondsSinceInput: () -> Double, keys: () -> KeyActivity, now: Double) -> Bool {
        guard mode != .manual || ownsLight || hasSignalToShow else { return false }
        // Read every tick, so keys typed while the mode does not have the light are not counted later.
        let activity = followsTyping ? keys() : KeyActivity(anyKeyDown: false, presses: 0)
        let canSwitch = keyboard.canSwitch
        defer { couldSwitch = canSwitch }
        guard canSwitch else { return false }
        // The lid was closed: whatever the light was told then did not reach it.
        if !couldSwitch {
            tellAgain()
            signalStep = nil
            typing = TypingTracker()
            speed = TypingSpeedMeter()
        }
        let isIdle = { secondsSinceInput() >= Double(KeyboardLightSettings.idleSeconds(self.settings.idleSeconds)) }
        if let changed = tickSignal(now: now, isIdle: isIdle) { return changed }
        switch mode {
        case .manual: return false
        case .offWhenIdle: return tickIdle(secondsSinceInput())
        case .typingGlow: return tickGlow(activity, now: now)
        case .breathing: return tickBreathing(now: now)
        case .typingSpeed: return tickSpeed(activity, now: now)
        }
    }

    /// The level the user has, whatever a signal is showing: off counts as their choice too.
    private var usersLevel: Float {
        if signalHasLight { return store.baseLevel ?? backlight.level }
        return levelBeforeIdle != nil ? 0 : backlight.level
    }

    /// Drives the signal that has the light, most urgent first. Nil when none does, so the mode runs.
    ///
    /// A flash always shows: it says something just happened. Heat and a recording last, so they leave
    /// alone a keyboard the user has turned off, heat stops after a few pulses, and a recording only
    /// ever dims the light and never takes it from a mode that follows typing.
    private func tickSignal(now: Double, isIdle: () -> Bool) -> Bool? {
        if let running = flash {
            let step = Int((max(now - running.start, 0) / KeyboardLightSignals.flashStepSeconds).rounded(.down))
            if step < running.count * 2 {
                return signal("flash:\(step)", level: step % 2 == 0 ? 1 : 0, fade: KeyboardLightSignals.flashFadeMilliseconds)
            }
            flash = nil
        }
        if signals.contains(.heat), !heatIsDone {
            if heatStart == nil {
                if mode.setsBrightnessItself || usersLevel > KeyboardLightSwitch.offThreshold { heatStart = now } else { heatIsDone = true }
            }
            let half = KeyboardLightSignals.heatPulseSeconds / 2
            if let start = heatStart {
                let step = Int((max(now - start, 0) / half).rounded(.down))
                if step < KeyboardLightSignals.heatPulses * 2 {
                    let level = step % 2 == 0 ? KeyboardLightSignals.heatHigh : KeyboardLightSignals.heatLow
                    return signal("heat:\(step)", level: level, fade: Int(half * 1000))
                }
                heatIsDone = true
            }
        }
        if signals.contains(.recording), !recordingIsSkipped {
            if signalStep != "recording", followsTyping || usersLevel <= KeyboardLightSignals.recordingLevel {
                recordingIsSkipped = true
            } else {
                return signal("recording", level: KeyboardLightSignals.recordingLevel, fade: KeyboardLightSignals.recordingFadeMilliseconds)
            }
        }
        guard signalHasLight else { return nil }
        handBack(isIdle: isIdle())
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
    private func handBack(isIdle: Bool) {
        signalStep = nil
        signalHasLight = false
        tellAgain()
        // What was typed while the signal had the light is not typing now.
        typing = TypingTracker()
        speed = TypingSpeedMeter()
        switch mode {
        case .manual:
            restoreBase()
        case .offWhenIdle:
            // Still left alone: dark again. The user is there: their level, and nothing is dimmed any more.
            if levelBeforeIdle != nil, isIdle {
                backlight.setLevel(0)
            } else {
                levelBeforeIdle = nil
                restoreBase()
            }
        case .typingGlow, .breathing, .typingSpeed:
            break
        }
    }

    /// Makes every mode send its level at the next tick, as if it had just started.
    private func tellAgain() {
        isGlowing = nil
        breathLevel = nil
        speedLevel = nil
    }

    private func tickIdle(_ idleSeconds: Double) -> Bool {
        let threshold = KeyboardLightSettings.idleSeconds(settings.idleSeconds)
        let action = KeyboardLightIdle.action(
            idleSeconds: idleSeconds, threshold: threshold, isDimmed: levelBeforeIdle != nil, isLit: keyboard.isOn
        )
        switch action {
        case .dim:
            // A level still waiting to be put back is the user's; the light may be where an earlier mode left it.
            let level = store.baseLevel ?? backlight.level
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
        let level = breath.level(at: now)
        if let last = breathLevel, abs(level - last) < Breathing.minimumChange { return false }
        saveBase(backlight.level)
        breathLevel = level
        backlight.writeLevel(level, fadeMilliseconds: Breathing.stepFadeMilliseconds)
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
