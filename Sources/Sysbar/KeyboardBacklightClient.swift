import Foundation
import IOKit
import ObjectiveC
import SysbarCore

/// The built-in keyboard's backlight, through macOS's private CoreBrightness framework: the same
/// calls the brightness keys use. Everything is looked up at run time, so a Mac without the
/// framework or the class (or without a backlight) simply reports no backlight.
final class KeyboardBacklightClient: KeyboardBacklight {
    static let shared = KeyboardBacklightClient()

    private typealias IDsCall = @convention(c) (AnyObject, Selector) -> Unmanaged<NSArray>?
    private typealias LevelCall = @convention(c) (AnyObject, Selector, UInt64) -> Float
    private typealias FlagCall = @convention(c) (AnyObject, Selector, UInt64) -> Bool
    private typealias SetCall = @convention(c) (AnyObject, Selector, Float, UInt64) -> Bool
    private typealias FadeCall = @convention(c) (AnyObject, Selector, Float, Int32, Bool, UInt64) -> Bool

    private let client: NSObject?
    /// The built-in keyboard's id, looked up once; nil when there is no built-in backlight.
    private let keyboardID: UInt64?

    private init() {
        let path = "/System/Library/PrivateFrameworks/CoreBrightness.framework"
        guard Bundle(path: path)?.load() == true,
              let type = NSClassFromString("KeyboardBrightnessClient") as? NSObject.Type else {
            client = nil
            keyboardID = nil
            return
        }
        let instance = type.init()
        client = instance
        keyboardID = Self.builtInID(of: instance)
    }

    var isPresent: Bool { keyboardID != nil }

    var level: Float {
        guard let client, let keyboardID, let call: LevelCall = call(client, "brightnessForKeyboard:") else { return 0 }
        return call(client, Selector(("brightnessForKeyboard:")), keyboardID)
    }

    /// The lid is closed, which is when macOS ignores a level set. Not `isBacklightSuppressedOnKeyboard:`:
    /// that is also true whenever the light is simply off, so it would stop the light being turned back on.
    var isSuppressed: Bool {
        let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard root != 0 else { return false }
        defer { IOObjectRelease(root) }
        let state = IORegistryEntryCreateCFProperty(root, "AppleClamshellState" as CFString, kCFAllocatorDefault, 0)
        return (state?.takeRetainedValue() as? Bool) ?? false
    }

    /// How close a read-back must be to the level asked for, and how long to wait for it: macOS applies
    /// a level a few milliseconds after the call returns, so reading at once still gives the old one.
    private static let settledTolerance: Float = 0.02
    private static let settleTimeout: TimeInterval = 0.3
    private static let settlePollMicroseconds: UInt32 = 5_000

    /// The plain setter always fades over 350 ms up and 500 ms down; this one takes the fade's length.
    func writeLevel(_ level: Float, fadeMilliseconds: Int) {
        guard let client, let keyboardID else { return }
        let target = min(max(level, 0), 1)
        let fading = "setBrightness:fadeSpeed:commit:forKeyboard:"
        if let call: FadeCall = call(client, fading) {
            _ = call(client, Selector((fading)), target, Int32(max(fadeMilliseconds, 0)), true, keyboardID)
        } else if let call: SetCall = call(client, "setBrightness:forKeyboard:") {
            _ = call(client, Selector(("setBrightness:forKeyboard:")), target, keyboardID)
        }
    }

    /// Sets the level at once and returns when macOS reports it (or after a short wait if it never does).
    func setLevel(_ level: Float) {
        let target = min(max(level, 0), 1)
        writeLevel(target, fadeMilliseconds: 0)
        let deadline = Date().addingTimeInterval(Self.settleTimeout)
        while abs(self.level - target) > Self.settledTolerance, Date() < deadline {
            usleep(Self.settlePollMicroseconds)
        }
    }

    private func call<T>(_ client: NSObject, _ name: String) -> T? {
        let selector = Selector((name))
        guard client.responds(to: selector) else { return nil }
        return unsafeBitCast(client.method(for: selector), to: T.self)
    }

    private static func builtInID(of client: NSObject) -> UInt64? {
        let idsSelector = Selector(("copyKeyboardBacklightIDs"))
        let builtInSelector = Selector(("isKeyboardBuiltIn:"))
        guard client.responds(to: idsSelector), client.responds(to: builtInSelector) else { return nil }
        let ids = unsafeBitCast(client.method(for: idsSelector), to: IDsCall.self)
        let isBuiltIn = unsafeBitCast(client.method(for: builtInSelector), to: FlagCall.self)
        let all = (ids(client, idsSelector)?.takeRetainedValue() as? [NSNumber] ?? []).map(\.uint64Value)
        return all.first { isBuiltIn(client, builtInSelector, $0) }
    }
}
