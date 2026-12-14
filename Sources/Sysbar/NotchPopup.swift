import AppKit
import SwiftUI
import SysbarCore

/// A popup that drops from the notch, for anything Sysbar shows there for a moment: the Switcher, the
/// question asked when a call starts. It hangs from the notch like the island, joined to it, or on a
/// screen without one sits as a card under the menu bar, filled as the island is (black or glass). It
/// opens as the island does, drawn down from the strip with its content fading in, and closes by
/// pulling back up. It takes the keyboard without bringing Sysbar forward, so the app in front stays
/// active. Every popup is drawn here, so a change to how they look is made once.
@MainActor
final class NotchPopup: NSPanel {
    /// Between the menu bar and the card on a screen without a notch, and the card's corners.
    static let menuBarGap: CGFloat = 6
    static let corner: CGFloat = 16

    /// The island's own motion: drawn down slower at the end, pulled up the same way reversed in time.
    private static let sheetSeconds: TimeInterval = 0.2
    private static let openCurve = CAMediaTimingFunction(controlPoints: 0.2, 0.8, 0.2, 1)
    private static let closeCurve = CAMediaTimingFunction(controlPoints: 0.8, 0, 0.8, 0.2)

    private let root = NotchPopupRoot()
    private let background = NotchPopupBackground()
    /// Glass, for the glass background: masked to the same outline the black one is drawn in.
    private let glassHost = NSView()
    private let glassMask = CAShapeLayer()
    private let content: NSView
    /// The content's height, kept while the window grows or shrinks, so it is revealed from the top.
    private var contentHeight: CGFloat = 0
    /// Counts motions, so a closing that a new opening interrupts does not hide it at its end.
    private var motion = 0
    private(set) var isClosing = false

    /// Said when a popup the user asked for comes on screen, so an open island closes instead of
    /// sitting under it.
    static let willPresent = Notification.Name("NotchPopupWillPresent")
    /// Whether it closes an open island: yes for what the user opens (the Command Bar, the Switcher), no
    /// for a question that arrives by itself, which must not take away a panel in use.
    var closesIsland = true
    /// Said by an island that faded in or out, so a popup on screen joins it or fills the strip itself.
    static let islandVisibilityChanged = Notification.Name("NotchIslandVisibilityChanged")
    /// What it was last shown with, to shape it again when the island beside it comes or goes.
    private var shown: (screen: NSScreen, size: CGSize, look: NotchBackground)?
    private var islandObserver: NSObjectProtocol?

    /// Whether any popup is on screen and not on its way out; the island does not open meanwhile.
    static var isAnyShown: Bool {
        NSApp.windows.contains { ($0 as? NotchPopup).map { $0.isVisible && !$0.isClosing } ?? false }
    }
    /// A motion is playing; a new size then has to join it, or the motion would end at the old one.
    private var isMoving = false

    /// A popup showing `content`, named `label` for VoiceOver.
    init(content: NSView, label: String) {
        self.content = content
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        isFloatingPanel = false
        hidesOnDeactivate = false
        // Over the island, which sits at the status bar's level.
        level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        // It moves itself; the system's fade would play over that.
        animationBehavior = .none
        isOpaque = false
        backgroundColor = .clear
        // A shadow would draw a grey edge where the panel should run into the notch.
        hasShadow = false
        // Dark in every look, glass included, so the white titles and badges read on it.
        appearance = NSAppearance(named: .darkAqua)
        let glass: NSView
        if #available(macOS 26, *) {
            glass = NSGlassEffectView()
        } else {
            let effect = NSVisualEffectView()
            effect.material = .hudWindow
            effect.blendingMode = .behindWindow
            effect.state = .active
            glass = effect
        }
        glass.autoresizingMask = [.width, .height]
        glassHost.wantsLayer = true
        glassHost.layer?.mask = glassMask
        glassHost.addSubview(glass)
        [glassHost, background].forEach {
            $0.autoresizingMask = [.width, .height]
            root.addSubview($0)
        }
        root.addSubview(content)
        content.wantsLayer = true
        root.onResize = { [weak self] in self?.reshape() }
        contentView = root
        setAccessibilityLabel(label)
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    /// AppKit would push it below the menu bar.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    /// How far the island reaches either side of the notch on `screen`, so the panel joins it under its
    /// ears and not only under the notch; nil when there is no island there.
    private static func islandSpan(on screen: NSScreen, around anchor: CGRect) -> ClosedRange<CGFloat>? {
        // An island hidden until the pointer reaches it (or in full screen) is still on screen, faded out:
        // it does not count, and the panel then fills the strip itself.
        let island = NSApp.windows.first { window in
            !(window is NotchPopup) && window.isVisible && window.alphaValue > 0.5 && window.level == .statusBar
                && abs(window.frame.maxY - screen.frame.maxY) < 1
                && window.frame.minX <= anchor.minX && window.frame.maxX >= anchor.maxX
        }
        return island.map { $0.frame.minX...$0.frame.maxX }
    }

    /// Shows it on `screen` around content of `size`, filled as the island is (`look`, the island's
    /// setting): drawn down from the strip when it is not on screen, otherwise resized where it is.
    func present(on screen: NSScreen, size: CGSize, background look: NotchBackground) {
        if closesIsland, !isVisible || isClosing { NotificationCenter.default.post(name: Self.willPresent, object: self) }
        shown = (screen, size, look)
        if islandObserver == nil {
            islandObserver = NotificationCenter.default.addObserver(forName: Self.islandVisibilityChanged, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.reshapeForIsland() }
            }
        }
        let frame = configure(on: screen, size: size, look: look)
        guard !isVisible || isClosing else {
            return isMoving ? move(to: frame, curve: Self.openCurve, alpha: 1) : setFrame(frame, display: true)
        }
        // From the strip alone (or a sliver, under the menu bar), as wide as it will be.
        let start = CGRect(x: frame.minX, y: frame.maxY - max(background.header, 1), width: frame.width, height: max(background.header, 1))
        if !isVisible {
            setFrame(start, display: false)
            content.alphaValue = 0
            orderFrontRegardless()
        }
        move(to: frame, curve: Self.openCurve, alpha: 1)
    }

    /// The island beside it came or went: it is drawn again joined to it, or filling the strip.
    private func reshapeForIsland() {
        guard isVisible, !isClosing, let shown else { return }
        let frame = configure(on: shown.screen, size: shown.size, look: shown.look)
        setFrame(frame, display: true)
    }

    /// Pulls it back up into the strip, then takes it off the screen.
    func dismiss(animated: Bool = true) {
        guard isVisible, !isClosing else { return }
        // Still key while it retracts, it would hold the keyboard focus from the app being switched to.
        guard animated else {
            motion += 1
            isMoving = false
            orderOut(nil)
            return
        }
        let up = CGRect(x: frame.minX, y: frame.maxY - max(background.header, 1), width: frame.width, height: max(background.header, 1))
        isClosing = true
        move(to: up, curve: Self.closeCurve, alpha: 0) { [weak self] in
            self?.isClosing = false
            self?.orderOut(nil)
        }
    }

    private func move(to target: CGRect, curve: CAMediaTimingFunction, alpha: CGFloat, then: (() -> Void)? = nil) {
        motion += 1
        let token = motion
        isClosing = then != nil
        isMoving = true
        let reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = reduced ? 0 : Self.sheetSeconds
            context.timingFunction = curve
            animator().setFrame(target, display: true)
            content.animator().alphaValue = alpha
        }, completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                guard let self, token == self.motion else { return }
                self.isMoving = false
                then?()
            }
        })
    }

    /// Works out the frame for content of `size` on `screen` and sets up the shape to match; the
    /// window itself is moved by the caller.
    private func configure(on screen: NSScreen, size: CGSize, look: NotchBackground) -> CGRect {
        let geometry = NotchGeometry.make(
            frame: screen.frame, visibleFrame: screen.visibleFrame, safeTop: screen.safeAreaInsets.top,
            leftArea: screen.auxiliaryTopLeftArea, rightArea: screen.auxiliaryTopRightArea
        )
        let isNotch = geometry.shape == .notch
        let island = Self.islandSpan(on: screen, around: geometry.anchor)
        let joined = island ?? (geometry.anchor.minX...geometry.anchor.maxX)
        // Never narrower than the island, so the panel's top edge reaches past both its ears.
        let reach = isNotch ? geometry.minimumOpenWidth(CGRect(x: joined.lowerBound, y: 0, width: joined.upperBound - joined.lowerBound, height: 0)) : 0
        let width = min(max(size.width, reach + 2 * NotchOutline.preferredCorner), screen.frame.width)
        let x = min(max(geometry.anchor.midX - width / 2, screen.frame.minX), screen.frame.maxX - width)
        let header = isNotch ? geometry.anchor.height : 0
        let top = isNotch ? screen.frame.maxY : screen.frame.maxY - geometry.barHeight - Self.menuBarGap
        let fill = look.fill(for: geometry.shape)
        hasShadow = !isNotch
        background.isNotch = isNotch
        // With no island (Sysbar in the menu bar) the strip is filled too, behind the notch, so no
        // hairline shows between the notch and the panel.
        background.fillsStrip = island == nil
        background.isBlack = fill == .black
        background.strip = (joined.lowerBound - x)...(joined.upperBound - x)
        background.header = header
        glassHost.isHidden = fill != .glass
        contentHeight = size.height
        reshape()
        return CGRect(x: x, y: top - header - size.height, width: width, height: header + size.height)
    }

    /// Fits the shape to the window's size now, which changes on every step of a motion: the black is
    /// redrawn, the glass's mask follows, and the content stays pinned under the strip.
    private func reshape() {
        let size = root.bounds.size
        background.needsDisplay = true
        // The host is not flipped, so the outline is turned over to match.
        var flip = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: size.height)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        glassMask.frame = CGRect(origin: .zero, size: size)
        glassMask.path = background.outline(size: size).copy(using: &flip)
        CATransaction.commit()
        content.frame = CGRect(x: 0, y: size.height - background.header - contentHeight, width: size.width, height: contentHeight)
    }
}

/// The panel's root view: it says when it changes size, so the shape can follow every step of a motion.
private final class NotchPopupRoot: NSView {
    var onResize: () -> Void = {}

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        onResize()
    }
}

/// The panel's shape, drawn black when the island is black. Under the notch it is the open island's
/// outline below the strip it hangs from (the island's closed width, or the notch's), so the two read
/// as one: of the strip itself only the corners the island rounds off are filled, squaring them into
/// the panel, and the rest is left to the island, whose readouts and icons stay in sight. Without an
/// island the whole strip is filled, behind the notch. On a screen
/// without a notch it is a rounded card.
private final class NotchPopupBackground: NSView {
    var strip: ClosedRange<CGFloat> = 0...0
    var header: CGFloat = 0
    var isNotch = true
    var isBlack = true
    /// Fills the whole strip, not just its corners: when no island sits there to fill it.
    var fillsStrip = false

    override var isFlipped: Bool { true }

    /// The outline for a panel of `size`, in flipped coordinates (origin top left).
    func outline(size: CGSize) -> CGPath {
        guard isNotch else {
            return CGPath(
                roundedRect: CGRect(origin: .zero, size: size), cornerWidth: NotchPopup.corner,
                cornerHeight: NotchPopup.corner, transform: nil
            )
        }
        let corner = IslandView.closedCorner
        let outline = IslandOutline.popup(
            size: size, shape: .notch, strip: strip, header: header, bottomCorner: NotchOutline.preferredCorner
        )
        guard !fillsStrip else { return outline }
        // Within the strip, leave out all but its two bottom corners; outside it, the curves that run
        // from the island's sides into the panel stay whole.
        let span = strip.upperBound - strip.lowerBound
        let above = CGRect(x: strip.lowerBound, y: -header, width: span, height: 2 * header - corner)
        let between = CGRect(x: strip.lowerBound + corner, y: -header, width: max(span - 2 * corner, 0), height: 2 * header)
        return outline
            .subtracting(CGPath(rect: above, transform: nil))
            .subtracting(CGPath(rect: between, transform: nil))
    }

    override func draw(_ dirtyRect: NSRect) {
        guard isBlack, let context = NSGraphicsContext.current?.cgContext else { return }
        context.addPath(outline(size: bounds.size))
        context.setFillColor(NSColor.black.cgColor)
        context.fillPath()
    }
}
