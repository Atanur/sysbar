import Foundation

/// What drives the keyboard light.
public enum KeyboardLightMode: String, CaseIterable, Codable, Sendable {
    /// Only the user: the switch and the brightness.
    case manual
    /// Off while the keyboard and mouse are left alone, back on when they are used.
    case offWhenIdle
    /// Rests dim, brightens while typing, fades back when typing stops.
    case typingGlow
    /// Slowly rises and falls.
    case breathing
    /// The faster the typing, the brighter.
    case typingSpeed

    /// The mode decides the brightness all the time, so there is nothing to set by hand while it runs.
    public var setsBrightnessItself: Bool { self == .typingGlow || self == .breathing || self == .typingSpeed }
}

/// The numbers the modes take from the settings.
public struct KeyboardLightModeSettings: Equatable, Sendable {
    public var idleSeconds: Int
    public var restingPercent: Int
    public var typingPercent: Int
    public var breathLowPercent: Int
    public var breathHighPercent: Int
    public var breathSeconds: Int

    public init(idleSeconds: Int, restingPercent: Int, typingPercent: Int, breathLowPercent: Int, breathHighPercent: Int, breathSeconds: Int) {
        self.idleSeconds = idleSeconds
        self.restingPercent = restingPercent
        self.typingPercent = typingPercent
        self.breathLowPercent = breathLowPercent
        self.breathHighPercent = breathHighPercent
        self.breathSeconds = breathSeconds
    }
}

/// What the keyboard is doing at one moment: whether a key is down, and how many went down since last asked.
public struct KeyActivity: Equatable, Sendable {
    public var anyKeyDown: Bool
    public var presses: Int

    public init(anyKeyDown: Bool, presses: Int) {
        self.anyKeyDown = anyKeyDown
        self.presses = presses
    }
}

/// The numbers the modes use, each kept in its range.
public enum KeyboardLightSettings {
    public static let idleSecondsRange = 5...600
    public static let defaultIdleSeconds = 30
    /// Percent of full brightness.
    public static let restingRange = 0...50
    public static let defaultResting = 10
    public static let typingRange = 20...100
    public static let defaultTyping = 80
    public static let breathSecondsChoices = [2, 4, 6]
    public static let defaultBreathSeconds = 4
    public static let defaultBreathLow = 5
    public static let defaultBreathHigh = 80

    public static func idleSeconds(_ value: Int) -> Int { min(max(value, idleSecondsRange.lowerBound), idleSecondsRange.upperBound) }

    /// The resting and typing brightness, in percent, with typing always above resting.
    public static func glowRange(resting: Int, typing: Int) -> (resting: Int, typing: Int) {
        let low = min(max(resting, restingRange.lowerBound), restingRange.upperBound)
        let high = min(max(typing, typingRange.lowerBound), typingRange.upperBound)
        return (low, max(high, low + 5))
    }
}

/// When the light goes off for being left alone, and comes back.
public enum KeyboardLightIdle {
    public enum Action: Equatable, Sendable {
        case dim, restore, none
    }

    /// `isDimmed` is whether this mode put the light out and has not brought it back. A light that
    /// was off already is left alone: there is nothing to put out, and nothing to bring back.
    public static func action(idleSeconds: Double, threshold: Int, isDimmed: Bool, isLit: Bool) -> Action {
        let idle = idleSeconds >= Double(threshold)
        if idle, !isDimmed, isLit { return .dim }
        if !idle, isDimmed { return .restore }
        return .none
    }
}

/// The two levels the light has while typing: its typing level while keys are pressed and for a
/// moment after, then its resting level. Nothing in between is commanded: the keyboard fades between
/// them itself, over the time it is given with each level.
public struct TypingGlow: Equatable, Sendable {
    public var resting: Float
    public var typing: Float
    /// How long after the last key the typist still counts as typing: longer than the gap between keys
    /// of an average typist (about 200 ms at 60 words a minute), so the light does not dip between letters.
    public var holdSeconds: Double = 0.4
    /// How long the keyboard takes to reach the typing level, and to fall back to the resting one.
    public var riseMilliseconds = 30
    public var fallMilliseconds = 250

    public init(restingPercent: Int, typingPercent: Int) {
        let range = KeyboardLightSettings.glowRange(resting: restingPercent, typing: typingPercent)
        resting = Float(range.resting) / 100
        typing = Float(range.typing) / 100
    }

    public func level(isGlowing: Bool) -> Float { isGlowing ? typing : resting }
    public func fadeMilliseconds(isGlowing: Bool) -> Int { isGlowing ? riseMilliseconds : fallMilliseconds }
}

/// Whether the user is typing, from whether a key is down right now. It keeps its own clock: macOS's
/// "seconds since the last key" only moves in half-second steps, too coarse to follow typing.
public struct TypingTracker: Sendable {
    private var lastKeyAt: Double?

    public init() {}

    /// Typing while a key is down, and for `hold` seconds after the last one was. `now` is any clock
    /// that only moves forward, in seconds.
    public mutating func isTyping(anyKeyDown: Bool, now: Double, hold: Double) -> Bool {
        if anyKeyDown { lastKeyAt = now }
        guard let lastKeyAt else { return false }
        return now - lastKeyAt < hold
    }
}

/// Which keys count as typing: every one, the modifiers and the volume, brightness and media keys too.
public enum TypingKeys {
    /// Every key code a keyboard has.
    public static let all: Range<UInt16> = 0..<128
    /// Caps Lock latches, so asking whether it is down would say yes for as long as it is on.
    public static let capsLock: UInt16 = 57
    /// Whether "is this key down" is worth asking for the key.
    public static func isPolled(_ keyCode: UInt16) -> Bool { keyCode != capsLock }
}

/// A press of one of the keys macOS handles itself: volume, mute, brightness, play and the like. They
/// come as "system defined" events of this subtype, with the key and its state packed into one number.
public struct SystemKeyEvent: Equatable, Sendable {
    public static let subtype = 8
    private static let downState = 0xA

    public let key: Int
    public let isDown: Bool
    public let isRepeat: Bool

    public init(data1: Int) {
        key = (data1 & 0xFFFF_0000) >> 16
        isDown = (data1 & 0xFF00) >> 8 == Self.downState
        isRepeat = data1 & 1 == 1
    }
}

/// Whether a change of the modifier keys was one going down. macOS says only which are held now.
public enum ModifierChange {
    public static func isPress(heldBefore: Int, heldNow: Int, capsLockToggled: Bool) -> Bool {
        heldNow > heldBefore || capsLockToggled
    }
}

/// The light rising and falling like a breath: a smooth curve, sent to the keyboard in small steps.
/// One long hardware fade per half breath looked linear on the way down and sudden on the way up.
public struct Breathing: Equatable, Sendable {
    /// How often a new level is sent, and how long the keyboard takes to reach each one.
    public static let stepSeconds = 0.05
    public static let stepFadeMilliseconds = 100
    /// Levels closer than this to the last one sent are not sent again.
    public static let minimumChange: Float = 0.01

    public var low: Float
    public var high: Float
    public var periodSeconds: Double

    public init(lowPercent: Int, highPercent: Int, seconds: Int) {
        let range = KeyboardLightSettings.glowRange(resting: lowPercent, typing: highPercent)
        low = Float(range.resting) / 100
        high = Float(range.typing) / 100
        periodSeconds = Double(min(max(seconds, 1), 30))
    }

    /// The level at `now`: starts at the top, falls to the bottom at half the period and rises back.
    /// The cosine eases both ends, and squaring it makes the change look even to the eye, which is
    /// more sensitive to the dim end than the LED's linear scale is.
    public func level(at now: Double) -> Float {
        let phase = now / periodSeconds * 2 * .pi
        let ease = Float((1 + cos(phase)) / 2)
        return low + (high - low) * ease * ease
    }
}

/// How fast the typing is, in keys a second, smoothed so one key is a nudge and a pause lets it fall.
public struct TypingSpeedMeter: Sendable {
    /// How quickly the speed forgets: after this long without a key it is down to about a third.
    public static let memorySeconds = 0.6
    private var energy = 0.0
    private var last: Double?

    public init() {}

    public mutating func keysPerSecond(presses: Int, now: Double) -> Double {
        if let last { energy *= exp(-max(now - last, 0) / Self.memorySeconds) }
        last = now
        energy += Double(presses)
        return energy / Self.memorySeconds
    }
}

/// The light's level for a typing speed: resting when still, the typing level at full speed.
public struct TypingSpeed: Equatable, Sendable {
    /// About 85 words a minute: typing this fast, or faster, is full brightness.
    public static let fullKeysPerSecond = 7.0
    /// Levels move in steps this size, and no more often than this, so the keyboard is not flooded.
    public static let step: Float = 0.05
    public static let minimumSecondsBetweenLevels = 0.08
    public static let fadeMilliseconds = 150

    public var resting: Float
    public var typing: Float

    public init(restingPercent: Int, typingPercent: Int) {
        let range = KeyboardLightSettings.glowRange(resting: restingPercent, typing: typingPercent)
        resting = Float(range.resting) / 100
        typing = Float(range.typing) / 100
    }

    public func level(keysPerSecond: Double) -> Float {
        let share = Float(min(max(keysPerSecond / Self.fullKeysPerSecond, 0), 1))
        let steps = ((typing - resting) * share / Self.step).rounded()
        return min(resting + steps * Self.step, typing)
    }
}

/// Things Sysbar's other features say with the keyboard light, whatever mode it is in.
public enum KeyboardLightSignal: Hashable, Sendable {
    /// The Mac is hot: a slow pulse while it lasts.
    case heat
    /// Dictation or a call is being recorded: a steady dim light while it lasts.
    case recording
}

public enum KeyboardLightSignals {
    public static let flashStepSeconds = 0.2
    public static let flashFadeMilliseconds = 40
    public static let heatPulseSeconds = 1.2
    /// How many times it pulses each time the Mac gets hot; it does not go on for as long as the heat does.
    public static let heatPulses = 5
    public static let heatLow: Float = 0.15
    public static let heatHigh: Float = 1
    public static let recordingLevel: Float = 0.2
    public static let recordingFadeMilliseconds = 300
}
