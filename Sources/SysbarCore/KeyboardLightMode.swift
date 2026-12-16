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

/// How bright the light is while typing: at its typing level while keys are pressed and a moment
/// after, then back to its resting level over a short fade.
public struct TypingGlow: Equatable, Sendable {
    public var resting: Float
    public var typing: Float
    /// How long it stays at the typing level after the last key: longer than the gap between keys of an
    /// average typist (about 200 ms at 60 words a minute), so the light does not dip between letters.
    public var holdSeconds: Double = 0.4
    /// How long the fade back to resting takes once the typist has stopped.
    public var fallSeconds: Double = 0.25

    public init(restingPercent: Int, typingPercent: Int) {
        let range = KeyboardLightSettings.glowRange(resting: restingPercent, typing: typingPercent)
        resting = Float(range.resting) / 100
        typing = Float(range.typing) / 100
    }

    /// Where the light should be, `secondsSinceKey` after the last key.
    public func target(secondsSinceKey age: Double) -> Float {
        guard age > holdSeconds else { return typing }
        guard age < holdSeconds + fallSeconds else { return resting }
        let fade = Float((age - holdSeconds) / fallSeconds)
        return typing - (typing - resting) * fade
    }

    /// One step of a frame, `dt` seconds long, from `current` toward `target`: it may rise or fall by
    /// no more than the rate allows, so a key press brightens the light over a few milliseconds
    /// instead of snapping.
    public static func step(current: Float, target: Float, dt: Double, risePerSecond: Float = 25, fallPerSecond: Float = 10) -> Float {
        let delta = target - current
        let limit = Float(dt) * (delta > 0 ? risePerSecond : fallPerSecond)
        return abs(delta) <= limit ? target : current + (delta > 0 ? limit : -limit)
    }
}
