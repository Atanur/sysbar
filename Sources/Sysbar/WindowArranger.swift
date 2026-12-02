import AppKit
import ApplicationServices
import SysbarCore

/// Moves and sizes the front window for Arrange's shortcuts, through the Accessibility permission.
/// It remembers where each window was before it was first arranged, for Restore.
@MainActor
final class WindowArranger {
    // Tuned against the slide from the green button's Fill & Arrange menu.
    private static let slideDuration: TimeInterval = 0.24
    private let timer = FrameTimer()
    private var slide: Slide?

    private struct Slide {
        let window: AXUIElement
        let transition: ArrangeTransition
        let restoring: CGWindowID?
        let appToRestore: AXUIElement?
    }

    /// Where windows were before Arrange first moved them, in AppKit's coordinates.
    private var originals: [CGWindowID: CGRect] = [:]

    func perform(_ placement: ArrangePlacement) {
        guard AXIsProcessTrusted() else { return askForAccess() }
        guard let app = NSWorkspace.shared.frontmostApplication,
              let window = Self.focusedWindow(of: app.processIdentifier),
              !Self.bool(window, "AXFullScreen"),
              let current = Self.frame(of: window)
        else { return NSSound.beep() }
        let number = WindowServer.windowNumber(of: window)
        let movingSameWindow = slide.map { CFEqual($0.window, window) } ?? false
        // Advance repeated shortcuts from the intended placement. The next slide itself starts
        // from the frame the app has actually drawn, including any constraints it imposed.
        let arranged = movingSameWindow ? (slide?.transition.target ?? current) : current
        guard let screen = Self.screen(for: arranged),
              let target = target(placement, current: arranged, screen: screen, number: number)
        else { return NSSound.beep() }

        finishSlide(atTarget: !movingSameWindow)
        let restoring = placement == .restore ? number : nil
        if placement != .restore, let number, originals[number] == nil {
            originals[number] = current
        }
        let appToRestore = Self.pauseAppAnimation(pid: app.processIdentifier)
        slide = Slide(window: window, transition: ArrangeTransition(from: current, to: target),
                      restoring: restoring, appToRestore: appToRestore)
        guard current != target, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            finishSlide(atTarget: true)
            return
        }

        var previous = current
        timer.run(duration: Self.slideDuration, framesPerSecond: 60) { [weak self] progress in
            guard let self, let slide = self.slide else { return }
            if progress >= 1 || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                self.finishSlide(atTarget: true)
            } else {
                let frame = slide.transition.frame(at: progress)
                Self.write(frame, to: slide.window, after: previous)
                previous = frame
            }
        }
    }

    func appWillTerminate() {
        finishSlide(atTarget: true)
    }

    private func finishSlide(atTarget: Bool) {
        guard let slide else { return }
        timer.cancel()
        self.slide = nil
        if atTarget {
            Self.write(slide.transition.target, to: slide.window)
            if let number = slide.restoring { originals[number] = nil }
        }
        if let app = slide.appToRestore {
            AXUIElementSetAttributeValue(app, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
        }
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

    /// Suspend any per-write animation in the target app while Arrange supplies the frames.
    private static func pauseAppAnimation(pid: pid_t) -> AXUIElement? {
        let app = AXUIElementCreateApplication(pid)
        guard bool(app, "AXEnhancedUserInterface"),
              AXUIElementSetAttributeValue(app, "AXEnhancedUserInterface" as CFString, kCFBooleanFalse) == .success
        else { return nil }
        return app
    }

    /// The final write retries the size after moving: a larger size may only fit on the destination display.
    private static func write(_ frame: CGRect, to window: AXUIElement, after previous: CGRect? = nil) {
        var origin = CGPoint(x: frame.minX, y: topOfMainScreen - frame.maxY)
        var size = frame.size
        guard let position = AXValueCreate(.cgPoint, &origin), let dimensions = AXValueCreate(.cgSize, &size) else { return }
        let resizes = previous?.size != size
        if resizes { AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, dimensions) }
        if resizes || previous?.minX != frame.minX || previous?.maxY != frame.maxY {
            AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, position)
        }
        if previous == nil { AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, dimensions) }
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
