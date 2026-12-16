import Foundation

/// What drives the keyboard light.
public enum KeyboardLightMode: String, CaseIterable, Sendable {
    /// Only the user: the switch and the brightness.
    case manual
    /// Off while the keyboard and mouse are left alone, back on when they are used.
    case offWhenIdle
    /// Rests dim, brightens while typing, fades back when typing stops.
    case typingGlow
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

/// Which keys count as typing.
public enum TypingKeys {
    /// Every key code a keyboard has.
    public static let all: Range<UInt16> = 0..<128
    /// Command, Shift, Caps Lock, Option, Control and fn, either side: held alone they are not typing.
    public static func isModifier(_ keyCode: UInt16) -> Bool { (54...63).contains(keyCode) }
}
