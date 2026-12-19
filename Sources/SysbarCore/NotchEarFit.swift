import CoreGraphics

/// A glyph of an ear that is not a tab: a recording's while it lasts, or a launcher's button.
public enum NotchStatus: String, CaseIterable, Sendable {
    /// Dictation is recording or working out the words.
    case dictation
    /// A call is being recorded, written down, or is ready.
    case meeting
    /// Opens the window switcher.
    case switcher
    /// Opens the Command Bar.
    case commandBar
    /// Opens Arrange's menu for the front window.
    case arrange

    /// The layout item the glyph belongs to, which decides where and when it shows.
    public var item: NotchItem {
        switch self {
        case .dictation: .dictation
        case .meeting: .meetings
        case .switcher: .switcher
        case .commandBar: .commandBar
        case .arrange: .arrange
        }
    }
}

/// What one place in an ear holds: an item of the layout, or a status glyph.
public enum NotchSlot: Hashable, Sendable {
    case item(NotchItem)
    case status(NotchStatus)
    /// One extension's item, by its id: each sits on its own in the place of the Extensions item.
    case extensionItem(String)
    /// The arrow that holds the icons that did not fit beside the others; they show while it is hovered.
    case overflow
    /// The same arrow in the left ear, for the readouts that did not fit; they open to its left.
    case overflowReadouts
}

/// One entry as laid out in an ear: how wide it is, and whether it is the readouts' bars (which keep
/// more room around them than icons do, for the capsule that marks the System tab).
public struct NotchEarEntry: Equatable, Sendable {
    public let slot: NotchSlot
    public let width: CGFloat
    public let isBars: Bool

    public init(slot: NotchSlot, width: CGFloat, isBars: Bool = false) {
        self.slot = slot
        self.width = width
        self.isBars = isBars
    }

    public init(item: NotchItem, width: CGFloat, isBars: Bool = false) {
        self.init(slot: .item(item), width: width, isBars: isBars)
    }

    /// The layout item, nil for a status glyph.
    public var item: NotchItem? {
        if case .item(let item) = slot { item } else { nil }
    }
}

extension NotchGeometry {
    /// Between the bars and their neighbour in an ear; the System tab's capsule reaches into it.
    public static let barsGap: CGFloat = 8

    /// Between two neighbours in an ear.
    public static func earGap(_ first: NotchEarEntry, _ second: NotchEarEntry) -> CGFloat {
        first.isBars || second.isBars ? barsGap : featureIconGap
    }

    /// Each entry's distance from the ear's start, in order.
    public static func earOffsets(_ entries: [NotchEarEntry]) -> [CGFloat] {
        var offsets: [CGFloat] = []
        var next: CGFloat = 0
        for (index, entry) in entries.enumerated() {
            if index > 0 { next += earGap(entries[index - 1], entry) }
            offsets.append(next)
            next += entry.width
        }
        return offsets
    }

    /// The width of an ear's content.
    public static func earWidth(_ entries: [NotchEarEntry]) -> CGFloat {
        guard let last = entries.last, let offset = earOffsets(entries).last else { return 0 }
        return offset + last.width
    }

    /// The most an ear's content may take.
    public static let earRoom = maxEarWidth - earPadding

    /// The entries that fit one ear: while the content is wider than `earRoom`, the one at the far
    /// end from the notch goes, which is the first on the left and the last on the right.
    public static func fit(_ entries: [NotchEarEntry], ear: NotchEar) -> [NotchEarEntry] {
        var kept = entries
        while earWidth(kept) > earRoom, !kept.isEmpty {
            if ear == .left { kept.removeFirst() } else { kept.removeLast() }
        }
        return kept
    }

    /// The most icons the right ear shows side by side; more go behind an arrow.
    public static let maxEarIcons = 3

    /// Splits a right ear's icons into the ones shown and the ones behind the arrow: the first
    /// `maxEarIcons`, fewer when they would not fit `earRoom` with the arrow. The arrow
    /// (`arrow`, as wide as an icon) is added to the shown ones only when something is hidden.
    public static func splitOverflow(_ entries: [NotchEarEntry], arrow: NotchEarEntry) -> (shown: [NotchEarEntry], hidden: [NotchEarEntry]) {
        guard entries.count > maxEarIcons || earWidth(entries) > earRoom else { return (entries, []) }
        var shown = Array(entries.prefix(maxEarIcons))
        while !shown.isEmpty, earWidth(shown + [arrow]) > earRoom { shown.removeLast() }
        return (shown + [arrow], Array(entries.dropFirst(shown.count)))
    }

    /// How much room the bars have in an ear: what the other entries leave of `earRoom`. `entries`
    /// is the ear in order with the bars' entry in it at width zero.
    public static func readoutRoom(_ entries: [NotchEarEntry]) -> CGFloat {
        max(earRoom - earWidth(entries), 0)
    }
}
