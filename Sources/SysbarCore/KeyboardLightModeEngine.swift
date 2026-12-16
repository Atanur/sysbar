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
    private let backlight: KeyboardBacklight
    private let keyboard: KeyboardLightSwitch
    private let store: KeyboardLightBaseStore

    public private(set) var mode = KeyboardLightMode.manual
    /// Set while the idle mode has put the light out: the level to bring back.
    private var levelBeforeIdle: Float?
    private var glow = TypingGlow(restingPercent: KeyboardLightSettings.defaultResting, typingPercent: KeyboardLightSettings.defaultTyping)
    /// What the light was last told: nil when it must be told again at the next tick.
    private var isGlowing: Bool?
    private var typing = TypingTracker()
    private var idleThreshold = KeyboardLightSettings.defaultIdleSeconds
    private var couldSwitch = true

    public init(backlight: KeyboardBacklight, keyboard: KeyboardLightSwitch, store: KeyboardLightBaseStore) {
        self.backlight = backlight
        self.keyboard = keyboard
        self.store = store
    }

    /// No mode runs, but the user's level could not be put back yet (the lid is closed).
    public var hasPendingRestore: Bool { mode == .manual && store.baseLevel != nil }

    /// Starts, changes or stops the mode. The same mode again only takes the new numbers.
    public func configure(mode newMode: KeyboardLightMode, idleSeconds: Int, restingPercent: Int, typingPercent: Int) {
        idleThreshold = KeyboardLightSettings.idleSeconds(idleSeconds)
        let newGlow = TypingGlow(restingPercent: restingPercent, typingPercent: typingPercent)
        if newGlow != glow { isGlowing = nil }
        glow = newGlow
        guard newMode != mode else { return }
        stop()
        guard backlight.isPresent else { return }
        mode = newMode
        typing = TypingTracker()
    }

    /// Ends the mode and puts the light back as the user had it, if macOS will take it now.
    public func stop() {
        levelBeforeIdle = nil
        isGlowing = nil
        mode = .manual
        restoreBase()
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
        guard mode != .typingGlow else { return }
        levelBeforeIdle = nil
        store.baseLevel = nil
    }

    /// One step of the running mode. Returns whether it changed the light.
    @discardableResult
    public func tick(secondsSinceInput: () -> Double, anyKeyDown: () -> Bool, now: Double) -> Bool {
        guard mode != .manual else { return false }
        let canSwitch = keyboard.canSwitch
        defer { couldSwitch = canSwitch }
        guard canSwitch else { return false }
        // The lid was closed: whatever the light was told then did not reach it.
        if !couldSwitch { isGlowing = nil }
        switch mode {
        case .manual: return false
        case .offWhenIdle: return tickIdle(secondsSinceInput())
        case .typingGlow: return tickGlow(anyKeyDown: anyKeyDown(), now: now)
        }
    }

    private func tickIdle(_ idleSeconds: Double) -> Bool {
        let action = KeyboardLightIdle.action(
            idleSeconds: idleSeconds, threshold: idleThreshold, isDimmed: levelBeforeIdle != nil, isLit: keyboard.isOn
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
    private func tickGlow(anyKeyDown: Bool, now: Double) -> Bool {
        let glowing = typing.isTyping(anyKeyDown: anyKeyDown, now: now, hold: glow.holdSeconds)
        guard glowing != isGlowing else { return false }
        saveBase(backlight.level)
        isGlowing = glowing
        backlight.writeLevel(glow.level(isGlowing: glowing), fadeMilliseconds: glow.fadeMilliseconds(isGlowing: glowing))
        return true
    }

    private func saveBase(_ level: Float) {
        if store.baseLevel == nil { store.baseLevel = level }
    }
}
