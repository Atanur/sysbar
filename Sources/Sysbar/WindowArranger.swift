import AppKit
import ApplicationServices
import SysbarCore

/// Moves and sizes windows for Arrange's shortcuts, through the Accessibility permission: the front
/// window to a part of the screen, every window on its screen at once, or every window back to a saved
/// layout. It remembers where each window was before it was first arranged, for Restore.
@MainActor
final class WindowArranger {
    // Tuned against the slide from the green button's Fill & Arrange menu.
    private static let slideDuration: TimeInterval = 0.24
    /// Saved layouts, one per set of displays.
    private static let layoutsKey = "arrangeLayouts"
    private let timer = FrameTimer()
    private var slide: Slide?

    private struct Move {
        let window: AXUIElement
        let transition: ArrangeTransition
        var previous: CGRect
    }

    private struct Slide {
        var moves: [Move]
        let restoring: CGWindowID?
        let appsToRestore: [AXUIElement]
    }

    /// A window Arrange can move, with where it is.
    private struct OpenWindow {
        let element: AXUIElement
        let frame: CGRect
        let pid: pid_t
        let number: CGWindowID
    }

    /// Where windows were before Arrange first moved them, in AppKit's coordinates.
    private var originals: [CGWindowID: CGRect] = [:]

    func perform(_ placement: ArrangePlacement, gap: CGFloat) {
        guard AXIsProcessTrusted() else { return askForAccess() }
        switch placement.group {
        case .tiling: tile(placement, gap: gap)
        case .layouts: placement == .saveLayout ? saveLayout() : restoreLayout(automatic: false)
        default: place(placement, gap: gap)
        }
    }

    func appWillTerminate() {
        finishSlide(atTarget: true)
    }

    // MARK: The front window

    private func place(_ placement: ArrangePlacement, gap: CGFloat) {
        guard let app = NSWorkspace.shared.frontmostApplication,
              let window = Self.focusedWindow(of: app.processIdentifier),
              !Self.bool(window, "AXFullScreen"),
              let current = Self.frame(of: window)
        else { return NSSound.beep() }
        let number = WindowServer.windowNumber(of: window)
        let sliding = slide.flatMap { $0.moves.count == 1 ? $0.moves[0] : nil }
        let movingSameWindow = sliding.map { CFEqual($0.window, window) } ?? false
        // Advance repeated shortcuts from the intended placement. The next slide itself starts
        // from the frame the app has actually drawn, including any constraints it imposed.
        let arranged = movingSameWindow ? (sliding?.transition.target ?? current) : current
        guard let screen = Self.screen(for: arranged),
              let target = target(placement, current: arranged, screen: screen, number: number, gap: gap)
        else { return NSSound.beep() }

        finishSlide(atTarget: !movingSameWindow)
        if placement != .restore, let number, originals[number] == nil {
            originals[number] = current
        }
        start([(window, current, target)], pids: [app.processIdentifier], restoring: placement == .restore ? number : nil)
    }

    private func target(_ placement: ArrangePlacement, current: CGRect, screen: NSScreen, number: CGWindowID?, gap: CGFloat) -> CGRect? {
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
            return placement.frame(for: current, in: visible, gap: gap)
        }
    }

    // MARK: Every window

    /// Every window on the front window's screen, the front one first, laid out together.
    private func tile(_ placement: ArrangePlacement, gap: CGFloat) {
        let front = NSWorkspace.shared.frontmostApplication
            .flatMap { Self.focusedWindow(of: $0.processIdentifier) }.flatMap(Self.frame(of:))
        guard let screen = front.flatMap(Self.screen(for:)) ?? NSScreen.main else { return NSSound.beep() }
        let windows = Self.openWindows().filter { Self.screen(for: $0.frame) == screen }
        guard !windows.isEmpty else { return NSSound.beep() }
        let visible = screen.visibleFrame
        let frames = switch placement {
        case .tileColumns: ArrangeTiling.columns(count: windows.count, in: visible, gap: gap)
        case .tileRows: ArrangeTiling.rows(count: windows.count, in: visible, gap: gap)
        case .cascade: ArrangeTiling.cascade(count: windows.count, in: visible, gap: gap)
        default: ArrangeTiling.grid(count: windows.count, in: visible, gap: gap)
        }
        finishSlide(atTarget: true)
        for window in windows where originals[window.number] == nil {
            originals[window.number] = window.frame
        }
        start(zip(windows, frames).map { ($0.element, $0.frame, $1) }, pids: Set(windows.map(\.pid)), restoring: nil)
    }

    /// Remembers where every window on every screen is, for these displays.
    private func saveLayout() {
        let windows = Self.openWindows()
        guard !windows.isEmpty else { return NSSound.beep() }
        let layout = SavedLayout(displays: Self.displaysKey, windows: windows.compactMap { window in
            Self.bundle(of: window.pid).map {
                SavedWindow(app: $0, title: Self.string(window.element, kAXTitleAttribute) ?? "", frame: window.frame)
            }
        })
        var layouts = Self.layouts().filter { $0.displays != layout.displays }
        layouts.append(layout)
        UserDefaults.standard.set(try? JSONEncoder().encode(layouts), forKey: Self.layoutsKey)
        NSSound(named: "Pop")?.play()
    }

    /// Puts the windows back where the layout saved for these displays has them. `automatic` is for
    /// displays being connected: with no layout for them it does nothing, instead of beeping.
    func restoreLayout(automatic: Bool) {
        guard AXIsProcessTrusted(),
              let layout = Self.layouts().first(where: { $0.displays == Self.displaysKey })
        else { return automatic ? () : NSSound.beep() }
        let windows = Self.openWindows()
        let open = windows.map { (app: Self.bundle(of: $0.pid) ?? "", title: Self.string($0.element, kAXTitleAttribute) ?? "") }
        let moves = layout.placements(for: open).compactMap { index, frame -> (AXUIElement, CGRect, CGRect)? in
            let window = windows[index]
            return window.frame == frame ? nil : (window.element, window.frame, frame)
        }
        guard !moves.isEmpty else { return }
        finishSlide(atTarget: true)
        start(moves, pids: Set(windows.map(\.pid)), restoring: nil)
    }

    private static func layouts() -> [SavedLayout] {
        UserDefaults.standard.data(forKey: layoutsKey).flatMap { try? JSONDecoder().decode([SavedLayout].self, from: $0) } ?? []
    }

    private static var displaysKey: String { SavedLayout.key(for: NSScreen.screens.map(\.frame)) }

    private static func bundle(of pid: pid_t) -> String? {
        NSRunningApplication(processIdentifier: pid)?.bundleIdentifier
    }

    /// The other apps' standard windows on the current Space that are on screen, front to back.
    private static func openWindows() -> [OpenWindow] {
        let own = ProcessInfo.processInfo.processIdentifier
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        var elements: [pid_t: [CGWindowID: AXUIElement]] = [:]
        return list.compactMap { info -> OpenWindow? in
            guard info[kCGWindowLayer as String] as? Int == 0,
                  (info[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                  let pid = info[kCGWindowOwnerPID as String] as? pid_t, pid != own,
                  let number = info[kCGWindowNumber as String] as? CGWindowID
            else { return nil }
            if elements[pid] == nil { elements[pid] = windows(of: pid) }
            guard let element = elements[pid]?[number],
                  string(element, kAXSubroleAttribute) == kAXStandardWindowSubrole,
                  !bool(element, kAXMinimizedAttribute), !bool(element, "AXFullScreen"),
                  let frame = frame(of: element)
            else { return nil }
            return OpenWindow(element: element, frame: frame, pid: pid, number: number)
        }
    }

    /// An app's windows, by their number in the window server.
    private static func windows(of pid: pid_t) -> [CGWindowID: AXUIElement] {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(AXUIElementCreateApplication(pid), kAXWindowsAttribute as CFString, &value) == .success,
              let windows = value as? [AXUIElement]
        else { return [:] }
        return Dictionary(windows.compactMap { window in WindowServer.windowNumber(of: window).map { ($0, window) } },
                          uniquingKeysWith: { first, _ in first })
    }

    // MARK: Sliding

    /// Slides the windows from where they are to where they go, together.
    private func start(_ moves: [(AXUIElement, CGRect, CGRect)], pids: Set<pid_t>, restoring: CGWindowID?) {
        slide = Slide(
            moves: moves.map { Move(window: $0.0, transition: ArrangeTransition(from: $0.1, to: $0.2), previous: $0.1) },
            restoring: restoring, appsToRestore: pids.compactMap(Self.pauseAppAnimation(pid:))
        )
        let still = moves.allSatisfy { $0.1 == $0.2 }
        guard !still, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            finishSlide(atTarget: true)
            return
        }
        timer.run(duration: Self.slideDuration, framesPerSecond: 60) { [weak self] progress in
            guard let self, var slide = self.slide else { return }
            if progress >= 1 || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                return self.finishSlide(atTarget: true)
            }
            for index in slide.moves.indices {
                let frame = slide.moves[index].transition.frame(at: progress)
                Self.write(frame, to: slide.moves[index].window, after: slide.moves[index].previous)
                slide.moves[index].previous = frame
            }
            self.slide = slide
        }
    }

    private func finishSlide(atTarget: Bool) {
        guard let slide else { return }
        timer.cancel()
        self.slide = nil
        if atTarget {
            slide.moves.forEach { Self.write($0.transition.target, to: $0.window) }
            if let number = slide.restoring { originals[number] = nil }
        }
        for app in slide.appsToRestore {
            AXUIElementSetAttributeValue(app, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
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

    private static func string(_ element: AXUIElement, _ attribute: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return value as? String
    }

    private func askForAccess() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }
}
