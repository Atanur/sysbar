import AppKit
import ApplicationServices

/// The private window server and accessibility calls the switcher needs: none of them has a public
/// equivalent. Each is looked up when first used, so a macOS that drops one only loses what it did:
/// the switcher then falls back to public calls.
enum WindowServer {
    private typealias SetSymbolicHotKeyEnabled = @convention(c) (Int32, Bool) -> Int32
    private typealias GetWindow = @convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError
    private typealias CreateWithRemoteToken = @convention(c) (CFData) -> Unmanaged<AXUIElement>?
    private typealias SetFrontProcess = @convention(c) (UnsafeMutablePointer<ProcessSerialNumber>, CGWindowID, UInt32) -> Int32
    private typealias PostEventRecord = @convention(c) (UnsafeMutablePointer<ProcessSerialNumber>, UnsafeMutablePointer<UInt8>) -> Int32
    private typealias ProcessForPID = @convention(c) (pid_t, UnsafeMutablePointer<ProcessSerialNumber>) -> OSStatus

    /// The system's ⌘Tab and ⌘⇧Tab, in the window server's list of symbolic hot keys.
    private static let commandTabKey: Int32 = 1
    private static let commandShiftTabKey: Int32 = 2
    /// Spotlight's ⌘Space.
    private static let spotlightKey: Int32 = 64
    /// "coco", which marks a token for an element in another process.
    private static let tokenMagic: Int32 = 0x636F_636F
    /// Brings the window's app forward as if the user had clicked it.
    private static let userGenerated: UInt32 = 0x200

    private static func symbol<T>(_ name: String, as type: T.Type) -> T? {
        guard let pointer = dlsym(UnsafeMutableRawPointer(bitPattern: -2), name) else { return nil }
        return unsafeBitCast(pointer, to: type)
    }

    private static let setSymbolicHotKeyEnabled = symbol("CGSSetSymbolicHotKeyEnabled", as: SetSymbolicHotKeyEnabled.self)
    private static let getWindow = symbol("_AXUIElementGetWindow", as: GetWindow.self)
    private static let createWithRemoteToken = symbol("_AXUIElementCreateWithRemoteToken", as: CreateWithRemoteToken.self)
    private static let setFrontProcess = symbol("_SLPSSetFrontProcessWithOptions", as: SetFrontProcess.self)
    private static let postEventRecord = symbol("SLPSPostEventRecordTo", as: PostEventRecord.self)
    private static let processForPID = symbol("GetProcessForPID", as: ProcessForPID.self)

    /// Turns the system's own ⌘Tab switcher on or off; with `backwardOnly`, just its ⌘⇧Tab. Turning it
    /// on always turns on both. Off lasts past Sysbar quitting, so whatever turns it off must turn it
    /// back on (see `SwitcherController`).
    static func setCommandTabEnabled(_ enabled: Bool, backwardOnly: Bool = false) {
        guard let setSymbolicHotKeyEnabled else { return }
        let keys = !enabled && backwardOnly ? [commandShiftTabKey] : [commandTabKey, commandShiftTabKey]
        keys.forEach { _ = setSymbolicHotKeyEnabled($0, enabled) }
    }

    /// Turns Spotlight's ⌘Space on or off, for the Command Bar to have it. Off lasts past Sysbar
    /// quitting, so it is turned back on when the Command Bar lets it go (see `CommandBarModule`).
    static func setSpotlightShortcutEnabled(_ enabled: Bool) {
        _ = setSymbolicHotKeyEnabled?(spotlightKey, enabled)
    }

    /// The window server's number for an accessibility window element.
    static func windowNumber(of element: AXUIElement) -> CGWindowID? {
        guard let getWindow else { return nil }
        var number: CGWindowID = 0
        return getWindow(element, &number) == .success && number != 0 ? number : nil
    }

    /// Whether elements can be found by number, for windows the app does not list (those on other Spaces).
    static var canFindElements: Bool { createWithRemoteToken != nil && getWindow != nil }

    /// The element numbered `id` in the app `pid`, which may be one of its windows. Numbers are
    /// tried one after another, since an app lists its windows for the current Space only.
    static func element(pid: pid_t, id: UInt64) -> AXUIElement? {
        guard let createWithRemoteToken else { return nil }
        var token = Data(count: 20)
        token.withUnsafeMutableBytes { bytes in
            bytes.storeBytes(of: pid, toByteOffset: 0, as: Int32.self)
            bytes.storeBytes(of: tokenMagic, toByteOffset: 8, as: Int32.self)
            bytes.storeBytes(of: id, toByteOffset: 12, as: UInt64.self)
        }
        return createWithRemoteToken(token as CFData)?.takeRetainedValue()
    }

    /// Brings `window` of `pid` forward and makes it key, switching to its Space when it is on another
    /// one. False when the private calls are missing, for the caller to activate the app instead.
    static func focus(window: CGWindowID, pid: pid_t) -> Bool {
        guard let processForPID, let setFrontProcess, let postEventRecord else { return false }
        var process = ProcessSerialNumber()
        guard processForPID(pid, &process) == noErr else { return false }
        guard setFrontProcess(&process, window, userGenerated) == 0 else { return false }
        makeKey(window: window, process: &process, post: postEventRecord)
        return true
    }

    /// Tells the app its window was clicked, far outside its content, so that window becomes key.
    /// The record is a mouse down then up; it is longer than it says, as newer systems read past it.
    private static func makeKey(window: CGWindowID, process: inout ProcessSerialNumber, post: PostEventRecord) {
        var record = [UInt8](repeating: 0, count: 0x100)
        record[0x04] = 0xF8
        record[0x3A] = 0x10
        let far = CGPoint(x: 300_000, y: 300_000)
        record.withUnsafeMutableBytes { bytes in
            bytes.storeBytes(of: far, toByteOffset: 0x10, as: CGPoint.self)
            bytes.storeBytes(of: far, toByteOffset: 0x20, as: CGPoint.self)
            bytes.storeBytes(of: window, toByteOffset: 0x3C, as: CGWindowID.self)
        }
        for phase: UInt8 in [0x01, 0x02] {
            record[0x08] = phase
            record.withUnsafeMutableBufferPointer { buffer in
                guard let base = buffer.baseAddress else { return }
                _ = post(&process, base)
            }
        }
    }
}
