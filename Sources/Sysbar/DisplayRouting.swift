import AppKit
import CoreGraphics
import Foundation
import OSLog

/// One connected display, named the way the user knows it.
struct RoutedDisplay: Equatable {
    /// Stays the same when the display is unplugged and plugged back in, unlike its CoreGraphics id.
    let key: String
    let name: String
    let id: CGDirectDisplayID
}

/// Which display is the main one (where the menu bar is) and whether the others mirror it, through
/// CoreGraphics' display configuration. Changes last for the login session only, so a restart
/// always returns to what macOS remembers.
enum DisplayRouting {
    private static let log = Logger(subsystem: "com.atanur.sysbar", category: "profiles")

    private static func onlineIDs() -> [CGDirectDisplayID] {
        var count: UInt32 = 0
        CGGetOnlineDisplayList(0, nil, &count)
        guard count > 0 else { return [] }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        CGGetOnlineDisplayList(count, &ids, &count)
        return Array(ids.prefix(Int(count)))
    }

    static func key(of id: CGDirectDisplayID) -> String {
        if CGDisplayIsBuiltin(id) != 0 { return "builtin" }
        return "\(CGDisplayVendorNumber(id))-\(CGDisplayModelNumber(id))-\(CGDisplaySerialNumber(id))"
    }

    /// Every connected display, with the names in System Settings. A mirrored display is still listed.
    static func displays() -> [RoutedDisplay] {
        let names = Dictionary(uniqueKeysWithValues: NSScreenNames.byID())
        return onlineIDs().map { id in
            RoutedDisplay(key: key(of: id), name: names[id] ?? "Display \(id)", id: id)
        }
    }

    /// Whether more than one display is connected, so routing has something to do.
    static var hasSeveral: Bool { onlineIDs().count > 1 }

    static var mainDisplayKey: String? { key(of: CGMainDisplayID()) }

    /// True while any display mirrors another.
    static var isMirroring: Bool { onlineIDs().contains { CGDisplayIsInMirrorSet($0) != 0 } }

    /// Makes the display with this key the main one by moving every display's position so it sits at
    /// the origin, keeping how they are arranged relative to each other.
    @discardableResult
    static func setMain(key target: String) -> Bool {
        let ids = onlineIDs()
        guard let main = ids.first(where: { key(of: $0) == target }) else { return false }
        if CGMainDisplayID() == main { return true }
        let origin = CGDisplayBounds(main).origin
        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success, let config else { return false }
        for id in ids {
            let bounds = CGDisplayBounds(id)
            let moved = CGConfigureDisplayOrigin(
                config, id, Int32(bounds.origin.x - origin.x), Int32(bounds.origin.y - origin.y)
            )
            if moved != .success {
                CGCancelDisplayConfiguration(config)
                return false
            }
        }
        return finish(config)
    }

    /// Mirrors every other display onto the main one, or stops mirroring.
    @discardableResult
    static func setMirroring(_ on: Bool) -> Bool {
        let ids = onlineIDs()
        guard ids.count > 1 else { return false }
        let main = CGMainDisplayID()
        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success, let config else { return false }
        for id in ids where id != main {
            let result = CGConfigureDisplayMirrorOfDisplay(config, id, on ? main : kCGNullDirectDisplay)
            if result != .success {
                CGCancelDisplayConfiguration(config)
                return false
            }
        }
        return finish(config)
    }

    private static func finish(_ config: CGDisplayConfigRef) -> Bool {
        let result = CGCompleteDisplayConfiguration(config, .forSession)
        if result != .success { log.error("Changing the displays failed: \(result.rawValue)") }
        return result == .success
    }
}

/// Display names as the screens report them, by CoreGraphics id.
enum NSScreenNames {
    static func byID() -> [(CGDirectDisplayID, String)] {
        NSScreen.screens.compactMap { screen in
            guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
            else { return nil }
            return (id, screen.localizedName)
        }
    }
}
