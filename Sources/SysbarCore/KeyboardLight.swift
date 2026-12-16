import Foundation

/// A keyboard backlight, as the switch needs it. The real one talks to macOS; tests use a fake.
public protocol KeyboardBacklight: AnyObject {
    /// Whether this Mac has a backlight Sysbar can drive (a built-in keyboard with one).
    var isPresent: Bool { get }
    /// 0 is off, 1 is full.
    var level: Float { get }
    /// macOS ignores a level set now, because the lid is closed. The light merely being off is not this.
    var isSuppressed: Bool { get }
    func setLevel(_ level: Float)
    /// Tells the keyboard to go to the level over `fadeMilliseconds`, and returns at once. A level
    /// sent while it fades starts a new fade from where the light is.
    func writeLevel(_ level: Float, fadeMilliseconds: Int)
}

public extension KeyboardBacklight {
    func writeLevel(_ level: Float, fadeMilliseconds: Int) { setLevel(level) }
}

/// Turns a keyboard backlight on and off, and on again at the level it had.
public final class KeyboardLightSwitch {
    /// A level at or below this counts as off.
    public static let offThreshold: Float = 0.01
    /// Where "on" goes when the light was never seen on.
    public static let defaultLevel: Float = 0.5

    private let backlight: KeyboardBacklight
    /// The last level the light was on at, for turning it on again.
    public private(set) var lastOnLevel: Float

    public init(backlight: KeyboardBacklight, lastOnLevel: Float = KeyboardLightSwitch.defaultLevel) {
        self.backlight = backlight
        self.lastOnLevel = Self.usable(lastOnLevel)
    }

    /// Whether there is a backlight to switch at all.
    public var isPresent: Bool { backlight.isPresent }
    /// Whether switching it does anything right now.
    public var canSwitch: Bool { backlight.isPresent && !backlight.isSuppressed }
    public var isOn: Bool { backlight.level > Self.offThreshold }

    /// Turns the light on or off. Returns whether the light ended up as asked, read back from macOS.
    @discardableResult
    public func setOn(_ on: Bool) -> Bool {
        guard canSwitch else { return false }
        let current = backlight.level
        if current > Self.offThreshold { lastOnLevel = Self.usable(current) }
        if on == isOn { return true }
        backlight.setLevel(on ? lastOnLevel : 0)
        return isOn == on
    }

    @discardableResult
    public func toggle() -> Bool { setOn(!isOn) }

    /// 0 is off, 1 is full.
    public var level: Float { backlight.level }

    /// How close the read-back must be to the level asked for.
    public static let levelTolerance: Float = 0.02

    /// Sets the brightness, 0 to 1. A level above off becomes the one "on" returns to. Returns whether
    /// the light ended up there, read back from macOS.
    @discardableResult
    public func setLevel(_ requested: Float) -> Bool {
        guard canSwitch else { return false }
        let target = min(max(requested, 0), 1)
        if target > Self.offThreshold { lastOnLevel = target }
        backlight.setLevel(target)
        return abs(backlight.level - target) <= Self.levelTolerance
    }

    /// A level worth returning to: never off, never past full.
    private static func usable(_ level: Float) -> Float {
        level > offThreshold ? min(level, 1) : defaultLevel
    }
}
