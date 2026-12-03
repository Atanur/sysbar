import CoreGraphics

/// Where Arrange puts the front window, each on a shortcut of its own. Frames are in AppKit's screen
/// coordinates (y grows upward), within a screen's visible area, the part the menu bar and the Dock leave.
public enum ArrangePlacement: String, CaseIterable, Sendable {
    case leftHalf, rightHalf, topHalf, bottomHalf
    case topLeft, topRight, bottomLeft, bottomRight
    case firstThird, centerThird, lastThird, firstTwoThirds, lastTwoThirds
    case maximize, center, restore
    case previousDisplay, nextDisplay
    /// These arrange every window on the front window's screen, not just the front one.
    case tileGrid, tileColumns, tileRows, cascade
    case saveLayout, restoreLayout

    /// The groups the settings show them in, in order; each can be turned off as a whole.
    public enum Group: String, CaseIterable, Sendable {
        case halves, quarters, thirds, whole, displays, tiling, layouts
    }

    public var group: Group {
        switch self {
        case .leftHalf, .rightHalf, .topHalf, .bottomHalf: .halves
        case .topLeft, .topRight, .bottomLeft, .bottomRight: .quarters
        case .firstThird, .centerThird, .lastThird, .firstTwoThirds, .lastTwoThirds: .thirds
        case .maximize, .center, .restore: .whole
        case .previousDisplay, .nextDisplay: .displays
        case .tileGrid, .tileColumns, .tileRows, .cascade: .tiling
        case .saveLayout, .restoreLayout: .layouts
        }
    }

    /// The default shortcut, held with `base` instead of ⌃⌥ if another is chosen: the base with an
    /// arrow, a letter, Return or Delete; for the displays the base and one more key with an arrow.
    public func defaultShortcut(base: ArrangeModifiers = .standard) -> KeyShortcut {
        let (code, key): (UInt16, String) = switch self {
        case .leftHalf: (123, "←")
        case .rightHalf: (124, "→")
        case .topHalf: (126, "↑")
        case .bottomHalf: (125, "↓")
        case .topLeft: (32, "U")
        case .topRight: (34, "I")
        case .bottomLeft: (38, "J")
        case .bottomRight: (40, "K")
        case .firstThird: (2, "D")
        case .centerThird: (3, "F")
        case .lastThird: (5, "G")
        case .firstTwoThirds: (14, "E")
        case .lastTwoThirds: (17, "T")
        case .maximize: (36, "↩")
        case .center: (8, "C")
        case .restore: (51, "⌫")
        case .previousDisplay: (123, "←")
        case .nextDisplay: (124, "→")
        case .tileGrid: (0, "A")
        case .tileColumns: (9, "V")
        case .tileRows: (4, "H")
        case .cascade: (16, "Y")
        case .saveLayout: (1, "S")
        case .restoreLayout: (37, "L")
        }
        let modifiers = group == .displays ? base.flags | base.displayExtra : base.flags
        return KeyShortcut(keyCode: code, modifiers: modifiers, key: key)
    }

    /// The share of the screen a half becomes on each repeated press: a half, then two thirds, then a third.
    static let cycle: [CGFloat] = [1 / 2, 2 / 3, 1 / 3]
    /// How close a window has to be to a place to count as already there.
    static let tolerance: CGFloat = 2

    /// Where the window at `window` goes in `visible`, `gap` points from the screen's edges and from
    /// the windows beside it; nil for restoring, the displays and the placements of every window, which
    /// depend on more than the screen. A half pressed again while the window is already there takes the
    /// next share in `cycle`.
    public func frame(for window: CGRect, in visible: CGRect, gap: CGFloat = 0) -> CGRect? {
        guard let frame = bareFrame(for: window, in: visible, gap: gap) else { return nil }
        return self == .center ? frame : ArrangeGap.apply(gap, to: frame, in: visible)
    }

    private func bareFrame(for window: CGRect, in visible: CGRect, gap: CGFloat) -> CGRect? {
        switch self {
        case .leftHalf, .rightHalf, .topHalf, .bottomHalf:
            let shares = Self.cycle.map { ArrangeGap.apply(gap, to: side(share: $0, in: visible), in: visible) }
            // The match is made with the gaps, as the window was put there with them; the share goes back without.
            let current = shares.firstIndex { Self.matches(window, $0) }
            return side(share: Self.cycle[current.map { ($0 + 1) % shares.count } ?? 0], in: visible)
        case .topLeft: return quarter(left: true, top: true, in: visible)
        case .topRight: return quarter(left: false, top: true, in: visible)
        case .bottomLeft: return quarter(left: true, top: false, in: visible)
        case .bottomRight: return quarter(left: false, top: false, in: visible)
        case .firstThird: return Self.thirds(from: 0, count: 1, in: visible)
        case .centerThird: return Self.thirds(from: 1, count: 1, in: visible)
        case .lastThird: return Self.thirds(from: 2, count: 1, in: visible)
        case .firstTwoThirds: return Self.thirds(from: 0, count: 2, in: visible)
        case .lastTwoThirds: return Self.thirds(from: 1, count: 2, in: visible)
        case .maximize: return visible
        case .center:
            let size = CGSize(width: min(window.width, visible.width), height: min(window.height, visible.height))
            return Self.rounded(CGRect(
                x: visible.midX - size.width / 2, y: visible.midY - size.height / 2, width: size.width, height: size.height
            ))
        case .restore, .previousDisplay, .nextDisplay, .tileGrid, .tileColumns, .tileRows, .cascade,
             .saveLayout, .restoreLayout: return nil
        }
    }

    /// The window at the same place and the same share of the screen on another one.
    public static func moved(_ window: CGRect, from source: CGRect, to target: CGRect) -> CGRect {
        let x = (window.minX - source.minX) / source.width
        let y = (window.minY - source.minY) / source.height
        let width = min(window.width / source.width, 1) * target.width
        let height = min(window.height / source.height, 1) * target.height
        return rounded(CGRect(
            x: min(target.minX + x * target.width, target.maxX - width),
            y: min(target.minY + y * target.height, target.maxY - height),
            width: width, height: height
        ))
    }

    /// The screen `step` places from `screen`, with the screens taken left to right and going round;
    /// nil when there is no other.
    public static func neighbour(of screen: CGRect, among screens: [CGRect], step: Int) -> CGRect? {
        let ordered = screens.sorted { ($0.minX, $0.minY) < ($1.minX, $1.minY) }
        guard ordered.count > 1, let index = ordered.firstIndex(of: screen) else { return nil }
        return ordered[((index + step) % ordered.count + ordered.count) % ordered.count]
    }

    // MARK: Shapes

    /// A half, or a share of the screen along the same edge.
    private func side(share: CGFloat, in visible: CGRect) -> CGRect {
        let width = visible.width * share
        let height = visible.height * share
        let frame = switch self {
        case .leftHalf: CGRect(x: visible.minX, y: visible.minY, width: width, height: visible.height)
        case .rightHalf: CGRect(x: visible.maxX - width, y: visible.minY, width: width, height: visible.height)
        case .topHalf: CGRect(x: visible.minX, y: visible.maxY - height, width: visible.width, height: height)
        default: CGRect(x: visible.minX, y: visible.minY, width: visible.width, height: height)
        }
        return Self.rounded(frame)
    }

    private func quarter(left: Bool, top: Bool, in visible: CGRect) -> CGRect {
        let width = visible.width / 2
        let height = visible.height / 2
        return Self.rounded(CGRect(
            x: left ? visible.minX : visible.maxX - width, y: top ? visible.maxY - height : visible.minY,
            width: width, height: height
        ))
    }

    /// `count` thirds starting at third `from`: across a screen wider than tall, otherwise down from its top.
    private static func thirds(from start: Int, count: Int, in visible: CGRect) -> CGRect {
        if visible.width >= visible.height {
            let third = visible.width / 3
            return rounded(CGRect(x: visible.minX + CGFloat(start) * third, y: visible.minY, width: CGFloat(count) * third, height: visible.height))
        }
        let third = visible.height / 3
        let height = CGFloat(count) * third
        return rounded(CGRect(x: visible.minX, y: visible.maxY - CGFloat(start) * third - height, width: visible.width, height: height))
    }

    static func matches(_ lhs: CGRect, _ rhs: CGRect) -> Bool {
        abs(lhs.minX - rhs.minX) <= tolerance && abs(lhs.minY - rhs.minY) <= tolerance
            && abs(lhs.width - rhs.width) <= tolerance && abs(lhs.height - rhs.height) <= tolerance
    }

    /// Whole points, so two windows side by side neither overlap nor leave a hairline between them.
    static func rounded(_ rect: CGRect) -> CGRect {
        CGRect(x: rect.minX.rounded(), y: rect.minY.rounded(), width: rect.width.rounded(), height: rect.height.rounded())
    }
}

/// The keys every Arrange shortcut is held with: ⌃⌥ until the user records others. Flags are
/// `NSEvent.ModifierFlags` raw values, as in `KeyShortcut`.
public struct ArrangeModifiers: Hashable, Sendable {
    private static let control: UInt = 1 << 18
    private static let option: UInt = 1 << 19
    private static let command: UInt = 1 << 20
    private static let shift: UInt = 1 << 17
    /// The keys the displays' shortcuts may add, in the order they are tried.
    private static let extras = [command, shift, option, control]

    public static let standard = ArrangeModifiers(flags: control | option)!

    public let flags: UInt

    /// Two or three of ⌃⌥⇧⌘. One alone would catch ordinary typing; with all four there would be none
    /// left for the displays.
    public init?(flags: UInt) {
        let held = flags & (Self.control | Self.option | Self.command | Self.shift)
        guard (2...3).contains(held.nonzeroBitCount) else { return nil }
        self.flags = held
    }

    /// What the displays' shortcuts add to these: the first of ⌘, ⇧, ⌥ and ⌃ not already in them.
    var displayExtra: UInt { Self.extras.first { flags & $0 == 0 } ?? 0 }

    /// "⌃⌥", in the order macOS writes modifiers.
    public var display: String { KeyShortcut(keyCode: 0, modifiers: flags, key: "").display }
}
