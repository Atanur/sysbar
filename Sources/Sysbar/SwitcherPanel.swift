import AppKit
import SwiftUI
import SysbarCore

/// What the switcher shows: the rows in order, the search typed so far, and which row is chosen.
@MainActor
final class SwitcherModel: ObservableObject {
    @Published private(set) var all: [SwitcherItem] = []
    @Published private(set) var query = ""
    @Published private(set) var selection = SwitcherSelection(count: 0)
    /// Without the Accessibility permission only apps are offered, and the panel says why.
    @Published var needsPermission = false
    /// Counts openings, so the row jumps to the chosen icon instead of sliding there from last time.
    @Published private(set) var session = 0
    /// Tiles show pictures of the windows, from `previews`, instead of just the apps' icons.
    @Published var showsPreviews = false
    @Published var previews: [CGWindowID: NSImage] = [:]
    private var icons: [pid_t: NSImage] = [:]

    var rows: [SwitcherItem] { SwitcherOrder.matching(query, in: all) }
    var selected: SwitcherItem? { rows.indices.contains(selection.index) ? rows[selection.index] : nil }

    /// Starts a new showing on `items`, on the second row, or on the last when going backward.
    func start(_ items: [SwitcherItem], backward: Bool) {
        all = items
        query = ""
        selection = SwitcherSelection(count: items.count)
        if backward { selection.choose(items.count - 1, count: items.count) }
        session += 1
    }

    /// Takes a fresher list, keeping the chosen row chosen where it still is.
    func replace(_ items: [SwitcherItem], keepingChoice: Bool) {
        let chosen = selected
        all = items
        let rows = rows
        if keepingChoice, let chosen, let index = rows.firstIndex(where: { Self.same($0, chosen) }) {
            selection.choose(index, count: rows.count)
        } else {
            selection = SwitcherSelection(count: rows.count)
        }
    }

    func step(_ offset: Int) { selection.step(offset) }
    func choose(_ index: Int) { selection.choose(index, count: rows.count) }

    func type(_ text: String) { search(query + text) }
    func deleteBackward() { if !query.isEmpty { search(String(query.dropLast())) } }

    private func search(_ text: String) {
        query = text
        selection.choose(0, count: rows.count)
    }

    /// Changes the rows in place, as after minimizing or hiding, keeping the choice where it is.
    func update(_ change: (inout [SwitcherItem]) -> Void) {
        let index = selection.index
        change(&all)
        selection.choose(index, count: rows.count)
    }

    func icon(for pid: pid_t) -> NSImage? {
        if let icon = icons[pid] { return icon }
        let icon = NSRunningApplication(processIdentifier: pid)?.icon
        icons[pid] = icon
        return icon
    }

    private static func same(_ lhs: SwitcherItem, _ rhs: SwitcherItem) -> Bool {
        lhs.window == rhs.window && lhs.pid == rhs.pid
    }
}

/// What the keys do to the chosen window while the switcher is open.
enum SwitcherAction: CaseIterable {
    case quit, close, minimize, hide, cancel

    var key: String {
        switch self {
        case .quit: "Q"
        case .close: "W"
        case .minimize: "M"
        case .hide: "H"
        case .cancel: "esc"
        }
    }
}

/// The switcher's sizes: a row of icons, as wide as they need up to a limit, and the chosen
/// window's title under it.
enum SwitcherLayout {
    static let tile: CGFloat = 64
    static let icon: CGFloat = 50
    /// A tile with a picture of the window, the app's icon on its corner.
    static let previewTile = CGSize(width: 176, height: 124)
    static let previewIcon: CGFloat = 30
    static let previewMaxWidth: CGFloat = 1100
    static let gap: CGFloat = 6
    static let inset: CGFloat = 14
    static let minWidth: CGFloat = 440
    static let maxWidth: CGFloat = 760
    static let captionHeight: CGFloat = 20
    static let captionGap: CGFloat = 10
    static let searchHeight: CGFloat = 26
    /// The permission card, and the room it takes with the gap under it.
    static let permissionCard: CGFloat = 44
    static let permissionHeight: CGFloat = 56
    /// Between the menu bar and the card on a screen without a notch, and the card's corners.
    static let menuBarGap: CGFloat = 6
    static let corner: CGFloat = 16

    static func tileSize(previews: Bool) -> CGSize {
        previews ? previewTile : CGSize(width: tile, height: tile)
    }

    /// The content's size for `count` tiles, at most `limit` wide (the screen's width).
    static func size(count: Int, searching: Bool, needsPermission: Bool, previews: Bool, limit: CGFloat) -> CGSize {
        let tile = tileSize(previews: previews)
        let row = CGFloat(SwitcherStrip.width(count: max(count, 1), tile: Double(tile.width), gap: Double(gap)))
        let width = min(max(row + 2 * inset, minWidth), previews ? previewMaxWidth : maxWidth, limit)
        let height = 2 * inset + tile.height + captionGap + captionHeight
            + (searching ? searchHeight : 0) + (needsPermission ? permissionHeight : 0)
        return CGSize(width: width, height: height)
    }
}

/// The switcher's window: it hangs from the notch like the island, joined to it, or on a screen without
/// one sits as a card under the menu bar. It opens as the island does, drawn down from the strip with
/// its content fading in, and closes by pulling back up. It takes the keyboard without bringing Sysbar
/// forward, so the app being left stays active until a window is chosen.
@MainActor
final class SwitcherPanel: NSPanel {
    /// The island's own motion: drawn down slower at the end, pulled up the same way reversed in time.
    private static let sheetSeconds: TimeInterval = 0.2
    private static let openCurve = CAMediaTimingFunction(controlPoints: 0.2, 0.8, 0.2, 1)
    private static let closeCurve = CAMediaTimingFunction(controlPoints: 0.8, 0, 0.8, 0.2)

    private let root = SwitcherRoot()
    private let background = SwitcherBackground()
    /// Glass, for the glass background: masked to the same outline the black one is drawn in.
    private let glassHost = NSView()
    private let glassMask = CAShapeLayer()
    private let content: NSHostingView<SwitcherView>
    /// The content's height, kept while the window grows or shrinks, so it is revealed from the top.
    private var contentHeight: CGFloat = 0
    /// Counts motions, so a closing that a new opening interrupts does not hide it at its end.
    private var motion = 0
    private(set) var isClosing = false

    init(model: SwitcherModel, onHover: @escaping (Int) -> Void, onPick: @escaping (Int) -> Void, onAllow: @escaping () -> Void) {
        content = NSHostingView(rootView: SwitcherView(model: model, onHover: onHover, onPick: onPick, onAllow: onAllow))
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
        setAccessibilityLabel(L("Switcher"))
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    /// AppKit would push it below the menu bar.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    /// How far the island reaches either side of the notch on `screen`, so the panel joins it under its
    /// ears and not only under the notch; nil when there is no island there.
    private static func islandSpan(on screen: NSScreen, around anchor: CGRect) -> ClosedRange<CGFloat>? {
        let island = NSApp.windows.first { window in
            !(window is SwitcherPanel) && window.isVisible && window.level == .statusBar
                && abs(window.frame.maxY - screen.frame.maxY) < 1
                && window.frame.minX <= anchor.minX && window.frame.maxX >= anchor.maxX
        }
        return island.map { $0.frame.minX...$0.frame.maxX }
    }

    /// Shows it on `screen` around content of `size`, filled as the island is (`look`, the island's
    /// setting): drawn down from the strip when it is not on screen, otherwise resized where it is.
    func present(on screen: NSScreen, size: CGSize, background look: NotchBackground) {
        let frame = configure(on: screen, size: size, look: look)
        guard !isVisible || isClosing else {
            return setFrame(frame, display: true)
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

    /// Pulls it back up into the strip, then takes it off the screen.
    func dismiss() {
        guard isVisible, !isClosing else { return }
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
        let reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = reduced ? 0 : Self.sheetSeconds
            context.timingFunction = curve
            animator().setFrame(target, display: true)
            content.animator().alphaValue = alpha
        }, completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                guard let self, token == self.motion else { return }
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
        let top = isNotch ? screen.frame.maxY : screen.frame.maxY - geometry.barHeight - SwitcherLayout.menuBarGap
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
private final class SwitcherRoot: NSView {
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
private final class SwitcherBackground: NSView {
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
                roundedRect: CGRect(origin: .zero, size: size), cornerWidth: SwitcherLayout.corner,
                cornerHeight: SwitcherLayout.corner, transform: nil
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

/// A row of icons, one per window, that slides to keep the chosen one in view; under it the chosen
/// window's title and app.
struct SwitcherView: View {
    @ObservedObject var model: SwitcherModel
    let onHover: (Int) -> Void
    let onPick: (Int) -> Void
    let onAllow: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            if model.needsPermission { permission }
            if !model.query.isEmpty { search }
            GeometryReader { proxy in strip(viewport: proxy.size.width) }
                .frame(height: SwitcherLayout.tileSize(previews: model.showsPreviews).height)
            caption
                .padding(.top, SwitcherLayout.captionGap)
        }
        .padding(SwitcherLayout.inset)
        .environment(\.colorScheme, .dark)
    }

    /// Without the permission: a soft card in the island's own style, with a light pill to allow it.
    private var permission: some View {
        HStack(spacing: 10) {
            Image(systemName: "lock.fill")
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.5))
            Text(L("Allow Accessibility to see each window, on every desktop."))
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.72))
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Button(action: onAllow) {
                Text(L("Allow…"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(.white.opacity(0.9)))
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .frame(height: SwitcherLayout.permissionCard)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.white.opacity(0.08)))
        .frame(height: SwitcherLayout.permissionHeight, alignment: .top)
    }

    private var search: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
            Text(model.query)
            Spacer(minLength: 0)
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        .frame(height: SwitcherLayout.searchHeight, alignment: .top)
    }

    /// The icons, slid with a spring as the choice moves; faded at an edge that has more beyond it.
    private func strip(viewport: CGFloat) -> some View {
        let rows = model.rows
        let tile = Double(SwitcherLayout.tileSize(previews: model.showsPreviews).width)
        let gap = Double(SwitcherLayout.gap)
        let content = CGFloat(SwitcherStrip.width(count: rows.count, tile: tile, gap: gap))
        let offset = CGFloat(SwitcherStrip.offset(
            selected: model.selection.index, count: rows.count, tile: tile, gap: gap, viewport: Double(viewport)
        ))
        return HStack(spacing: SwitcherLayout.gap) {
            ForEach(Array(rows.enumerated()), id: \.offset) { index, item in
                SwitcherTile(
                    item: item, icon: model.icon(for: item.pid),
                    preview: model.showsPreviews ? item.window.flatMap { model.previews[$0] } : nil,
                    showsPreviews: model.showsPreviews, isSelected: index == model.selection.index,
                    number: index < 10 ? (index + 1) % 10 : nil
                )
                    .onHover { if $0 { onHover(index) } }
                    .onTapGesture { onPick(index) }
            }
        }
        .frame(width: max(content, 1), alignment: .leading)
        .offset(x: offset)
        .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.86), value: model.selection.index)
        .transaction(value: model.session) { $0.animation = nil }
        .frame(width: viewport, alignment: .leading)
        .clipped()
        .mask(edgeFade(left: offset < 0, right: offset + content > viewport + 0.5))
        .overlay {
            if rows.isEmpty {
                Text(model.query.isEmpty ? L("No open apps") : L("No matches")).foregroundStyle(.secondary)
            }
        }
    }

    private func edgeFade(left: Bool, right: Bool) -> some View {
        LinearGradient(
            stops: [
                .init(color: left ? .clear : .black, location: 0),
                .init(color: .black, location: 0.06),
                .init(color: .black, location: 0.94),
                .init(color: right ? .clear : .black, location: 1),
            ],
            startPoint: .leading, endPoint: .trailing
        )
    }

    /// The chosen window's title and app.
    /// One line under the icons: the chosen window's title and app on the left, and on the right
    /// where it is when it is out of sight.
    private var caption: some View {
        let item = model.selected
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(item?.label ?? " ")
                .font(.system(size: 13, weight: .semibold))
                .lineLimit(1)
                .truncationMode(.middle)
                .layoutPriority(1)
            if let item, !item.title.isEmpty {
                Text(item.appName)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 12)
            if let state = item.flatMap(SwitcherTile.state(of:)) {
                Text(state)
                    .font(.system(size: 12))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .fixedSize()
            }
        }
        .frame(height: SwitcherLayout.captionHeight)
    }
}

/// One window's icon, faded when it is minimized or its app is hidden, with a mark in the corner
/// for a window out of sight and a dot under every app that has a window. With previews on, a picture
/// of the window fills the tile and the icon sits on its corner; until the picture comes, the icon is shown large.
private struct SwitcherTile: View {
    let item: SwitcherItem
    let icon: NSImage?
    let preview: NSImage?
    let showsPreviews: Bool
    let isSelected: Bool
    /// The number key that switches to it, for the first ten.
    let number: Int?

    var body: some View {
        let size = SwitcherLayout.tileSize(previews: showsPreviews)
        ZStack(alignment: .bottomTrailing) {
            if let preview {
                picture(preview)
            } else {
                appIcon(size: SwitcherLayout.icon)
                    .overlay(alignment: .topLeading) {
                        if let number { numberBadge(number).offset(x: -3, y: -3) }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            if let mark { badge(mark).padding(5) }
        }
        .overlay(alignment: .bottom) {
            if item.window != nil {
                Circle().fill(.white.opacity(0.55)).frame(width: 4, height: 4).padding(.bottom, 2)
            }
        }
        .frame(width: size.width, height: size.height)
        .background(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .fill(isSelected ? Color.white.opacity(0.17) : .clear)
        )
        .contentShape(Rectangle())
        .accessibilityElement()
        .accessibilityLabel([item.label, item.title.isEmpty ? nil : item.appName, Self.state(of: item)].compactMap { $0 }.joined(separator: ", "))
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    private func appIcon(size: CGFloat) -> some View {
        Group {
            if let icon { Image(nsImage: icon).resizable() } else { Image(systemName: "app").resizable() }
        }
        .frame(width: size, height: size)
        .opacity(item.isMinimized || item.isHidden ? 0.5 : 1)
    }

    /// The window's picture, fitted in the tile with room for the selection around it, the app's icon
    /// overlapping its bottom left corner and the number on its top left.
    private func picture(_ image: NSImage) -> some View {
        Image(nsImage: image)
            .resizable()
            .aspectRatio(contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(.white.opacity(0.12), lineWidth: 0.5))
            .opacity(item.isMinimized || item.isHidden ? 0.5 : 1)
            .padding(EdgeInsets(top: 10, leading: 12, bottom: 16, trailing: 12))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .bottomLeading) {
                appIcon(size: SwitcherLayout.previewIcon).padding(.leading, 6).padding(.bottom, 4)
            }
            .overlay(alignment: .topLeading) {
                if let number { numberBadge(number).padding(.leading, 6).padding(.top, 4) }
            }
    }

    private var mark: String? {
        if item.isMinimized { return "minus" }
        if item.isElsewhere { return "square.on.square" }
        return nil
    }

    /// The number key that picks it, on the icon's corner: small and dim, a little brighter when chosen.
    private func numberBadge(_ number: Int) -> some View {
        Text("\(number)")
            .font(.system(size: 9, weight: .semibold).monospacedDigit())
            .foregroundStyle(.white.opacity(isSelected ? 0.9 : 0.7))
            .frame(width: 15, height: 15)
            .modifier(SwitcherBadgeGround())
            .accessibilityHidden(true)
    }

    private func badge(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 8, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 16, height: 16)
            .modifier(SwitcherBadgeGround())
    }

    static func state(of item: SwitcherItem) -> String? {
        if item.isMinimized { return L("Minimized") }
        if item.isHidden { return L("Hidden") }
        if item.isElsewhere { return L("Other desktop") }
        if item.window == nil { return L("No windows") }
        return nil
    }
}

/// The ground of the small round badges on the icons' corners: a dark, see-through disc with a faint
/// edge, which sits on any icon, and on black or glass, without a hard outline.
private struct SwitcherBadgeGround: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(Circle().fill(.black.opacity(0.55)))
            .overlay(Circle().strokeBorder(.white.opacity(0.16), lineWidth: 0.5))
            .shadow(color: .black.opacity(0.25), radius: 1, y: 0.5)
    }
}
