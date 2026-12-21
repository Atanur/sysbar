import Foundation

/// One thing the island's ears can hold: one per feature, and the System item, which is the readouts'
/// bars as one. The raw value is the name the settings keep it under.
public enum NotchItem: String, CaseIterable, Codable, Sendable {
    case system, stash, clipboard, timer, extensions
    case temperature, keepAwake, dictation, meetings
    case switcher, commandBar, arrange
    case agentUsage, keyboardLight

    /// What the item is on the island, which decides how it may be shown.
    public enum Kind: Sendable {
        /// A tab of the open island: the System page or a feature's own. The fans' and keep awake's
        /// also show their state, as the heat warning's colour or the Mac kept awake.
        case tab
        /// A glyph for a state that comes and goes: a recording, or its words being written down.
        case signal
        /// A button that starts a feature that has no tab: the switcher, the Command Bar, Arrange's menu.
        case launcher
    }

    public var kind: Kind {
        switch self {
        case .system, .stash, .clipboard, .timer, .temperature, .keepAwake, .agentUsage, .keyboardLight, .extensions: .tab
        case .dictation, .meetings: .signal
        case .switcher, .commandBar, .arrange: .launcher
        }
    }

    /// The ways the item may be shown. A tab is always there when the island is open, as it is the
    /// way to its page; a recording's glyph is only worth showing while it records.
    public var visibilities: [NotchVisibility] {
        switch self {
        case .system: [.always, .whenOpen]
        // Closed while a timer runs or the stash holds something, open as their tab, always, or never: the
        // Command Bar, a shortcut or the menu bar open them too.
        case .timer, .stash: [.always, .activeOrOpen, .whenOpen, .hidden]
        case .clipboard: [.always, .whenOpen, .hidden]
        case .temperature, .keepAwake, .keyboardLight: [.always, .activeOrOpen, .whenOpen, .hidden]
        // Closed while a limit has run high, open as its tab, always, or never: unlike the other tabs it can
        // be left off the island, as the Command Bar and the menu bar's popover open it too.
        case .agentUsage: [.always, .activeOrOpen, .whenOpen, .hidden]
        // A place for the extensions only: when each shows is chosen on its own page.
        case .extensions: [.always]
        case .dictation, .meetings: [.whileActive, .hidden]
        case .switcher, .commandBar, .arrange: [.always, .whenOpen, .hidden]
        }
    }

    /// How the item shows until the user chooses: tabs always; the fans and keep awake while they
    /// apply, and as buttons on the open island; a recording while it lasts; and the launchers not at
    /// all, as their shortcuts are the way to them.
    /// What an item shows as when it is brought back from Never: its own default, or else its first
    /// choice that is not Never.
    public var shownVisibility: NotchVisibility {
        defaultVisibility != .hidden ? defaultVisibility : (visibilities.first { $0 != .hidden } ?? .always)
    }

    public var defaultVisibility: NotchVisibility {
        switch self {
        case .system, .stash, .clipboard, .timer: .always
        case .temperature, .keepAwake, .agentUsage, .keyboardLight: .activeOrOpen
        case .extensions: .always
        case .dictation, .meetings: .whileActive
        case .switcher, .commandBar, .arrange: .hidden
        }
    }

    /// Where the item sits until the user moves it.
    public var defaultEar: NotchEar { NotchEarLayout.defaultLeft.contains(self) ? .left : .right }
}

/// The two halves of the island, either side of the notch.
public enum NotchEar: String, CaseIterable, Codable, Sendable {
    case left, right

    public var opposite: NotchEar { self == .left ? .right : .left }
}

/// When an item shows. Which of these an item offers is its `visibilities`.
public enum NotchVisibility: String, CaseIterable, Codable, Sendable {
    /// Closed and open.
    case always
    /// Closed while what it shows applies, and always when open, where it is the feature's tab.
    case activeOrOpen
    /// Closed and open, while what it shows applies: the heat warning, the Mac kept awake, a recording.
    case whileActive
    /// Not on the closed island; it appears, in its place, when the island opens.
    case whenOpen
    /// Never; the feature goes on working, from its shortcut or its page.
    case hidden
}

/// What the user put in each ear: the items in order from left to right, and how each shows. Always
/// normalised: every item is in exactly one ear, and has a visibility it offers.
public struct NotchEarLayout: Equatable, Codable, Sendable {
    public private(set) var left: [NotchItem]
    public private(set) var right: [NotchItem]
    /// The visibilities that differ from the item's default.
    private var chosen: [NotchItem: NotchVisibility]

    /// The default ears: the readouts left with a recording's glyph by the notch; on the right the
    /// fans and keep awake by the notch, then the other tabs, then the launchers.
    static let defaultLeft: [NotchItem] = [.system, .meetings, .dictation]
    static let defaultRight: [NotchItem] = [.temperature, .keepAwake, .stash, .clipboard, .timer, .agentUsage, .keyboardLight, .extensions, .switcher, .commandBar, .arrange]

    public static let standard = NotchEarLayout(left: defaultLeft, right: defaultRight)

    /// Duplicates are dropped (the first place wins, the left ear's before the right's), and an item
    /// that is in neither ear goes to its default one, among the items there as it would be by default:
    /// signals by the notch, launchers at the far end, tabs between. So a layout stored before an item
    /// existed gets it in a sensible place.
    public init(left: [NotchItem], right: [NotchItem], visibility: [NotchItem: NotchVisibility] = [:]) {
        var seen = Set<NotchItem>()
        var ears: [NotchEar: [NotchItem]] = [.left: [], .right: []]
        for (ear, items) in [(NotchEar.left, left), (.right, right)] {
            for item in items where seen.insert(item).inserted { ears[ear, default: []].append(item) }
        }
        for item in Self.defaultLeft + Self.defaultRight where seen.insert(item).inserted {
            let ear = item.defaultEar
            var items = ears[ear] ?? []
            let key = Self.placeKey(item, in: ear)
            items.insert(item, at: items.firstIndex { Self.placeKey($0, in: ear) > key } ?? items.count)
            ears[ear] = items
        }
        self.left = ears[.left] ?? []
        self.right = ears[.right] ?? []
        self.chosen = visibility.filter { item, choice in choice != item.defaultVisibility && item.visibilities.contains(choice) }
    }

    /// Where an item belongs in `ear` by default, smaller nearer the ear's start: its zone (outward
    /// from the notch: signals, tabs, launchers), then its place in the default layout.
    private static func placeKey(_ item: NotchItem, in ear: NotchEar) -> Int {
        let outward: Int = switch item.kind {
        case .signal: 0
        case .tab: 1
        case .launcher: 2
        }
        let zone = ear == .right ? outward : 2 - outward
        let rank = (defaultLeft + defaultRight).firstIndex(of: item) ?? 0
        return zone * 100 + rank
    }

    /// The layout of a version where an item was either shown always or only when open.
    public init(left: [NotchItem], right: [NotchItem], whenOpen: Set<NotchItem>) {
        self.init(left: left, right: right, visibility: Dictionary(uniqueKeysWithValues: whenOpen.map { ($0, .whenOpen) }))
    }

    private enum CodingKeys: String, CodingKey { case left, right, whenOpen, visibility }

    /// Lenient: an item or a visibility this version does not know (from a newer one) is skipped, not
    /// an error. `whenOpen` is what versions before `visibility` stored; it is still written for them.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        func items(_ key: CodingKeys) -> [NotchItem] {
            ((try? container.decode([String].self, forKey: key)) ?? []).compactMap(NotchItem.init(rawValue:))
        }
        var visibility = Dictionary(uniqueKeysWithValues: items(.whenOpen).map { ($0, NotchVisibility.whenOpen) })
        let stored = (try? container.decode([String: String].self, forKey: .visibility)) ?? [:]
        for (key, value) in stored {
            guard let item = NotchItem(rawValue: key), let choice = NotchVisibility(rawValue: value) else { continue }
            visibility[item] = choice
        }
        self.init(left: items(.left), right: items(.right), visibility: visibility)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(left.map(\.rawValue), forKey: .left)
        try container.encode(right.map(\.rawValue), forKey: .right)
        try container.encode(whenOpen.map(\.rawValue), forKey: .whenOpen)
        let visibility = Dictionary(uniqueKeysWithValues: chosen.map { ($0.key.rawValue, $0.value.rawValue) })
        try container.encode(visibility, forKey: .visibility)
    }

    /// Before the ears were configurable the right ear's icons could be switched off, which left them
    /// out of the closed island and out of nothing else: the open island has always shown every
    /// feature's tab. Those are now "only when open", which is what they were.
    public static func migrated(hiddenFeatures: [String]) -> NotchEarLayout {
        let hidden = Set(hiddenFeatures.compactMap(NotchItem.init(rawValue:)))
        return NotchEarLayout(left: defaultLeft, right: defaultRight, whenOpen: hidden)
    }

    /// The items shown only when the island is open, in the order of `NotchItem.allCases`.
    public var whenOpen: [NotchItem] { NotchItem.allCases.filter { visibility(of: $0) == .whenOpen } }

    public func items(on ear: NotchEar) -> [NotchItem] { ear == .left ? left : right }

    public func ear(of item: NotchItem) -> NotchEar { left.contains(item) ? .left : .right }

    public func visibility(of item: NotchItem) -> NotchVisibility { chosen[item] ?? item.defaultVisibility }

    /// `item` shown as `visibility`, if it offers that; otherwise the layout as it is.
    public func setting(_ item: NotchItem, to visibility: NotchVisibility) -> NotchEarLayout {
        guard item.visibilities.contains(visibility) else { return self }
        var next = chosen
        next[item] = visibility
        return NotchEarLayout(left: left, right: right, visibility: next)
    }

    /// `item` taken out of its ear and put in `ear` at `index` (counted after it was taken out; clamped).
    public func moving(_ item: NotchItem, to ear: NotchEar, at index: Int = .max) -> NotchEarLayout {
        var ears: [NotchEar: [NotchItem]] = [.left: left.filter { $0 != item }, .right: right.filter { $0 != item }]
        var target = ears[ear] ?? []
        target.insert(item, at: min(max(index, 0), target.count))
        ears[ear] = target
        return NotchEarLayout(left: ears[.left] ?? [], right: ears[.right] ?? [], visibility: chosen)
    }

    /// `item` one place along in its own ear, towards the start for a negative `offset`.
    public func shifting(_ item: NotchItem, by offset: Int) -> NotchEarLayout {
        let ear = ear(of: item)
        let items = items(on: ear)
        guard let index = items.firstIndex(of: item) else { return self }
        return moving(item, to: ear, at: index + offset)
    }

    /// `item` placed before `other`, in `other`'s ear: what dropping one row on another does.
    public func moving(_ item: NotchItem, before other: NotchItem) -> NotchEarLayout {
        guard item != other else { return self }
        let ear = ear(of: other)
        let rest = items(on: ear).filter { $0 != item }
        return moving(item, to: ear, at: rest.firstIndex(of: other) ?? rest.count)
    }

    /// Whether `item` shows in the state given: only if it is `available` (its feature is on and it has
    /// something to draw), and then as its visibility says, `active` being whether its state applies.
    public func shows(_ item: NotchItem, available: Bool, active: Bool, open: Bool) -> Bool {
        guard available else { return false }
        switch visibility(of: item) {
        case .always: return true
        case .activeOrOpen: return active || open
        case .whileActive: return active
        case .whenOpen: return open
        case .hidden: return false
        }
    }

    /// The items each ear shows: those that are `available` (the System item always is; a feature
    /// only while it is on), as their visibility says, `active` holding the signals that apply now.
    public func ears(
        available: Set<NotchItem>, active: Set<NotchItem> = [], open: Bool
    ) -> (left: [NotchItem], right: [NotchItem]) {
        func shown(_ items: [NotchItem]) -> [NotchItem] {
            items.filter { shows($0, available: available.contains($0), active: active.contains($0), open: open) }
        }
        return (shown(left), shown(right))
    }
}
