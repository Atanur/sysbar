import Foundation

/// One row of the switcher: a window, or an app that has none open, which the switcher still offers
/// as ⌘Tab does.
public struct SwitcherItem: Equatable, Sendable {
    /// The window's number in the window server; nil for an app without windows.
    public let window: UInt32?
    public let pid: Int32
    public let appName: String
    public let title: String
    public var isMinimized: Bool
    /// The app is hidden, so its windows are not on screen.
    public var isHidden: Bool
    /// The window is on another Space, or in another app's full screen.
    public var isElsewhere: Bool

    public init(
        window: UInt32?, pid: Int32, appName: String, title: String,
        isMinimized: Bool = false, isHidden: Bool = false, isElsewhere: Bool = false
    ) {
        self.window = window
        self.pid = pid
        self.appName = appName
        self.title = title
        self.isMinimized = isMinimized
        self.isHidden = isHidden
        self.isElsewhere = isElsewhere
    }

    /// What the row says first: the window's title, or the app's name for a window without one.
    public var label: String { title.isEmpty ? appName : title }
}

extension KeyShortcut {
    private static let shiftFlag: UInt = 1 << 17
    private static let commandFlag: UInt = 1 << 20
    private static let tabKey: UInt16 = 48

    /// The switcher's shortcut until another is recorded.
    public static let commandTab = KeyShortcut(keyCode: tabKey, modifiers: commandFlag, key: "⇥")

    /// Whether it is the system's own ⌘Tab (or ⌘⇧Tab), which has to be turned off for Sysbar to get it.
    public var usesCommandTab: Bool { keyCode == Self.tabKey && heldModifiers == Self.commandFlag }

    /// Whether it is ⌘⇧Tab, so only the system's backward ⌘⇧Tab is in its way and ⌘Tab can stay.
    public var usesOnlyCommandShiftTab: Bool { usesCommandTab && modifiers & Self.shiftFlag != 0 }

    /// The modifiers held while the switcher is open, whose release chooses the row: all but ⇧, which
    /// steps backward.
    public var heldModifiers: UInt { modifiers & ~Self.shiftFlag }

    /// The same keys with ⇧, to step backward; nil when ⇧ is already part of the shortcut.
    public var backward: KeyShortcut? {
        modifiers & Self.shiftFlag != 0 ? nil : KeyShortcut(keyCode: keyCode, modifiers: modifiers | Self.shiftFlag, key: key)
    }
}

/// The order the switcher shows its rows in, and what its search keeps.
public enum SwitcherOrder {
    /// The windows used most recently first (`recent` lists window numbers, newest first), then the
    /// other windows as they came, then the apps without windows.
    public static func arranged(_ items: [SwitcherItem], recent: [UInt32]) -> [SwitcherItem] {
        let rank = Dictionary(recent.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        return items.enumerated().sorted { lhs, rhs in
            key(lhs.element, rank: rank, position: lhs.offset) < key(rhs.element, rank: rank, position: rhs.offset)
        }.map(\.element)
    }

    /// Sorts by group (recent, other windows, apps without windows), then within it.
    private static func key(_ item: SwitcherItem, rank: [UInt32: Int], position: Int) -> (Int, Int) {
        guard let window = item.window else { return (2, position) }
        if let order = rank[window] { return (0, order) }
        return (1, position)
    }

    /// Leaves out the bare row of an app that is always running, such as Finder, which draws the desktop:
    /// with no window of its own open it is not something to switch to. Its windows stay.
    public static func withoutIdle(_ items: [SwitcherItem], alwaysRunning: Set<Int32>) -> [SwitcherItem] {
        items.filter { $0.window != nil || !alwaysRunning.contains($0.pid) }
    }

    /// Rows whose app name or window title contains `query`, ignoring case and accents. A blank query matches all.
    public static func matching(_ query: String, in items: [SwitcherItem]) -> [SwitcherItem] {
        let needle = folded(query.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !needle.isEmpty else { return items }
        return items.filter { folded($0.appName).contains(needle) || folded($0.title).contains(needle) }
    }

    private static func folded(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }
}

/// Which row is chosen. It starts on the second, the window used before the current one, so a quick
/// press and release goes back to it; stepping past either end wraps around.
public struct SwitcherSelection: Equatable, Sendable {
    public private(set) var index: Int
    public private(set) var count: Int

    public init(count: Int) {
        self.count = count
        index = count > 1 ? 1 : 0
    }

    public mutating func step(_ offset: Int) {
        guard count > 0 else { return }
        index = ((index + offset) % count + count) % count
    }

    /// The row a number key jumps to, counted from 0: 1 to 9 are the first nine, and 0 the tenth, as
    /// on the keyboard. Nil for anything else.
    public static func position(ofDigit text: String) -> Int? {
        guard text.count == 1, let digit = Int(text) else { return nil }
        return digit == 0 ? 9 : digit - 1
    }

    /// Chooses `index` among `count` rows, as when the pointer rests on one or the search changes the list.
    public mutating func choose(_ index: Int, count: Int) {
        self.count = count
        self.index = count > 0 ? min(max(index, 0), count - 1) : 0
    }
}

/// Where the switcher's row of icons sits in its window: centred while it fits, otherwise moved so
/// the chosen icon is in the middle, without leaving empty room at either end.
public enum SwitcherStrip {
    /// How wide `count` tiles `tile` wide with `gap` between them are.
    public static func width(count: Int, tile: Double, gap: Double) -> Double {
        count > 0 ? Double(count) * tile + Double(count - 1) * gap : 0
    }

    /// The row's offset from the visible area's leading edge, `viewport` wide, with tile `selected` chosen.
    public static func offset(selected: Int, count: Int, tile: Double, gap: Double, viewport: Double) -> Double {
        let content = width(count: count, tile: tile, gap: gap)
        guard content > viewport else { return (viewport - content) / 2 }
        let centre = Double(selected) * (tile + gap) + tile / 2
        return min(max(viewport / 2 - centre, viewport - content), 0)
    }
}
