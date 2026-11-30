import AppKit
import ApplicationServices
import SysbarCore

/// Moves and sizes the front window for Arrange's shortcuts, through the Accessibility permission.
/// It remembers where each window was before it was first arranged, for Restore.
@MainActor
final class WindowArranger {
    /// Where windows were before Arrange first moved them, in AppKit's coordinates.
    private var originals: [CGWindowID: CGRect] = [:]

    func perform(_ placement: ArrangePlacement) {
        guard AXIsProcessTrusted() else { return askForAccess() }
        guard let app = NSWorkspace.shared.frontmostApplication,
              let window = Self.focusedWindow(of: app.processIdentifier),
              !Self.bool(window, "AXFullScreen"),
              let current = Self.frame(of: window),
              let screen = Self.screen(for: current)
        else { return NSSound.beep() }
        let number = WindowServer.windowNumber(of: window)
        guard let target = target(placement, current: current, screen: screen, number: number) else { return NSSound.beep() }
        if let number {
            if placement == .restore { originals[number] = nil } else if originals[number] == nil { originals[number] = current }
        }
        Self.apply(target, to: window, pid: app.processIdentifier)
    }

    private func target(_ placement: ArrangePlacement, current: CGRect, screen: NSScreen, number: CGWindowID?) -> CGRect? {
        let visible = screen.visibleFrame
        switch placement {
        case .restore:
            return number.flatMap { originals[$0] }
        case .previousDisplay, .nextDisplay:
            let others = NSScreen.screens.map(\.visibleFrame)
            let step = placement == .nextDisplay ? 1 : -1
            return ArrangePlacement.neighbour(of: visible, among: others, step: step)
                .map { ArrangePlacement.moved(current, from: visible, to: $0) }
        default:
            return placement.frame(for: current, in: visible)
        }
    }

    /// The screen the window is mostly on.
    private static func screen(for frame: CGRect) -> NSScreen? {
        NSScreen.screens.max { lhs, rhs in
            area(lhs.frame.intersection(frame)) < area(rhs.frame.intersection(frame))
        }.flatMap { area($0.frame.intersection(frame)) > 0 ? $0 : NSScreen.main }
    }

    private static func area(_ rect: CGRect) -> CGFloat { rect.isNull ? 0 : rect.width * rect.height }

    // MARK: Accessibility

    private static func focusedWindow(of pid: pid_t) -> AXUIElement? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(AXUIElementCreateApplication(pid), kAXFocusedWindowAttribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXUIElementGetTypeID()
        else { return nil }
        return (value as! AXUIElement)
    }

    /// The window's frame in AppKit's coordinates; accessibility measures from the top of the main screen, downward.
    private static func frame(of window: AXUIElement) -> CGRect? {
        guard let origin: CGPoint = value(window, kAXPositionAttribute, .cgPoint),
              let size: CGSize = value(window, kAXSizeAttribute, .cgSize)
        else { return nil }
        return CGRect(x: origin.x, y: topOfMainScreen - origin.y - size.height, width: size.width, height: size.height)
    }

    /// Sets the size, then the position, then the size again: a window moving to a bigger screen may
    /// refuse a size that does not fit where it still is. An app that animates its windows for
    /// assistive apps is asked not to for the moment, so the window lands at once.
    private static func apply(_ frame: CGRect, to window: AXUIElement, pid: pid_t) {
        let app = AXUIElementCreateApplication(pid)
        let enhanced = bool(app, "AXEnhancedUserInterface")
        if enhanced { AXUIElementSetAttributeValue(app, "AXEnhancedUserInterface" as CFString, kCFBooleanFalse) }
        var origin = CGPoint(x: frame.minX, y: topOfMainScreen - frame.maxY)
        var size = frame.size
        guard let position = AXValueCreate(.cgPoint, &origin), let dimensions = AXValueCreate(.cgSize, &size) else { return }
        AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, dimensions)
        AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, position)
        AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, dimensions)
        if enhanced { AXUIElementSetAttributeValue(app, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue) }
    }

    private static var topOfMainScreen: CGFloat { NSScreen.screens.first?.frame.maxY ?? 0 }

    private static func value<T>(_ element: AXUIElement, _ attribute: String, _ type: AXValueType) -> T? {
        var raw: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &raw) == .success,
              let raw, CFGetTypeID(raw) == AXValueGetTypeID()
        else { return nil }
        let pointer = UnsafeMutablePointer<T>.allocate(capacity: 1)
        defer { pointer.deallocate() }
        return AXValueGetValue(raw as! AXValue, type, pointer) ? pointer.pointee : nil
    }

    private static func bool(_ element: AXUIElement, _ attribute: String) -> Bool {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return false }
        return (value as? Bool) ?? false
    }

    private func askForAccess() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }
}
