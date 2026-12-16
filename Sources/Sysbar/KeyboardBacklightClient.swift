import Foundation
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

    var isSuppressed: Bool {
        guard let client, let keyboardID, let call: FlagCall = call(client, "isBacklightSuppressedOnKeyboard:") else { return true }
        return call(client, Selector(("isBacklightSuppressedOnKeyboard:")), keyboardID)
    }

    func setLevel(_ level: Float) {
        guard let client, let keyboardID, let call: SetCall = call(client, "setBrightness:forKeyboard:") else { return }
        _ = call(client, Selector(("setBrightness:forKeyboard:")), min(max(level, 0), 1), keyboardID)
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
