import CoreGraphics
import Foundation
import OSLog
import SysbarCore

/// The built-in display's brightness, through macOS's private DisplayServices framework: the same
/// calls the brightness keys use. Everything is looked up at run time, so a Mac without the
/// framework or without a built-in display simply reports that it cannot change it.
final class DisplayBrightness {
    static let shared = DisplayBrightness()

    private typealias GetCall = @convention(c) (UInt32, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetCall = @convention(c) (UInt32, Float) -> Int32
    private typealias CanCall = @convention(c) (UInt32) -> Bool

    private let getCall: GetCall?
    private let setCall: SetCall?
    private let canCall: CanCall?

    private init() {
        let path = "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices"
        let handle = dlopen(path, RTLD_NOW)
        func symbol<T>(_ name: String, as _: T.Type) -> T? {
            guard let handle, let pointer = dlsym(handle, name) else { return nil }
            return unsafeBitCast(pointer, to: T.self)
        }
        getCall = symbol("DisplayServicesGetBrightness", as: GetCall.self)
        setCall = symbol("DisplayServicesSetBrightness", as: SetCall.self)
        canCall = symbol("DisplayServicesCanChangeBrightness", as: CanCall.self)
    }

    /// The built-in display, or nil on a Mac without one (a desktop with only external displays).
    private var displayID: CGDirectDisplayID? {
        var count: UInt32 = 0
        CGGetOnlineDisplayList(0, nil, &count)
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        CGGetOnlineDisplayList(count, &ids, &count)
        return ids.prefix(Int(count)).first { CGDisplayIsBuiltin($0) != 0 }
    }

    /// Whether this Mac has a built-in display whose brightness can be set.
    var isAvailable: Bool {
        guard let id = displayID, setCall != nil else { return false }
        return canCall?(id) ?? true
    }

    /// 0 to 1, as the display is now.
    var level: Float? {
        guard let id = displayID, let getCall else { return nil }
        var value: Float = 0
        return getCall(id, &value) == 0 ? value : nil
    }

    @discardableResult
    func setLevel(_ level: Float) -> Bool {
        guard let id = displayID, let setCall else { return false }
        return setCall(id, min(max(level, 0), 1)) == 0
    }
}

/// Lends the display brightness to Profiles. It has no extension of its own: nothing to turn on, no
/// page in Extensions, only this action in the Add action picker.
@MainActor
final class DisplayProfileProvider: ProfileActionProvider {
    private let display = DisplayBrightness.shared

    var profileActionOptions: [ProfileActionOption] {
        [ProfileActionOption(
            id: "display.brightness", action: .displayBrightness(percent: 70), title: L("Display brightness"),
            subtitle: L("Set the built-in display to a brightness you choose"),
            symbol: "sun.max", group: .mac, order: 0, isAvailable: display.isAvailable
        )]
    }

    func handles(_ action: ProfileAction) -> Bool {
        if case .displayBrightness = action { return true }
        return false
    }

    func captureProfileBaseline(for action: ProfileAction) -> ProfileBaseline {
        guard let before = display.level else { return .none }
        return ProfileBaseline { [display] in display.setLevel(before) }
    }

    func applyProfileAction(_ action: ProfileAction) {
        guard case .displayBrightness(let percent) = action else { return }
        display.setLevel(Float(min(max(percent, 0), 100)) / 100)
    }
}
