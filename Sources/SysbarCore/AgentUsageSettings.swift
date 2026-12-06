import Foundation

/// How often the limits are read again.
public enum AgentRefresh: String, CaseIterable, Codable, Sendable {
    case minutes5, minutes10, minutes15, minutes30, minutes60
    /// Not by the clock: each time the panel opens, if what was read is not fresh.
    case onOpen

    /// The seconds between two reads; nil when only opening the panel reads.
    public var seconds: TimeInterval? {
        switch self {
        case .minutes5: 300
        case .minutes10: 600
        case .minutes15: 900
        case .minutes30: 1800
        case .minutes60: 3600
        case .onOpen: nil
        }
    }

    public static let standard = AgentRefresh.minutes10
}

/// When the limits are read: on the clock, after a failure later each time, and when the panel opens.
public enum AgentRefreshPlan {
    /// Data older than this is read again when the panel opens.
    public static let staleAfterOpen: TimeInterval = 120
    /// Two reads are never closer than this, however they were asked for: reading starts the tool.
    public static let minimumGap: TimeInterval = 30
    /// The longest wait after failures.
    public static let longestDelay: TimeInterval = 3600

    /// The seconds until the next read by the clock, which doubles after each failure (three times at
    /// most) and never passes an hour; nil when the clock is not what reads.
    public static func delay(after refresh: AgentRefresh, failures: Int) -> TimeInterval? {
        guard let base = refresh.seconds else { return nil }
        return min(base * pow(2, Double(min(max(failures, 0), 3))), longestDelay)
    }

    /// Whether opening the panel should read: not right after a read was tried, and when what there is
    /// is stale, or there is nothing.
    public static func opensWarrantRead(lastRead: Date?, lastAttempt: Date?, now: Date) -> Bool {
        if let lastAttempt, now.timeIntervalSince(lastAttempt) < minimumGap { return false }
        guard let lastRead else { return true }
        return now.timeIntervalSince(lastRead) > staleAfterOpen
    }
}

/// What the user chose for Agent usage, kept as one value.
public struct AgentUsageSettings: Codable, Equatable, Sendable {
    public var refresh: AgentRefresh
    /// The tools left out of the island and the panel.
    public var hidden: Set<AgentID>
    /// Show what is left instead of what is used.
    public var showsLeft: Bool
    /// The percent from which a limit counts as high, for the island's "when a limit is high".
    public var alertPercent: Int
    /// Whether Sysbar may read OpenCode's Go key from its auth file and ask opencode.ai for the limits.
    /// Off until the user turns it on: it is the one thing here that reads a saved key.
    public var readsOpenCodeGoLimits: Bool
    /// The tools that are shown in the panel but get no icon on the island.
    public var islandHidden: Set<AgentID>

    public static let alertChoices = [50, 70, 80, 90]

    public static let standard = AgentUsageSettings(refresh: .standard, hidden: [], showsLeft: false, alertPercent: 80)

    public init(
        refresh: AgentRefresh, hidden: Set<AgentID>, showsLeft: Bool, alertPercent: Int,
        readsOpenCodeGoLimits: Bool = false, islandHidden: Set<AgentID> = []
    ) {
        self.refresh = refresh
        self.hidden = hidden
        self.showsLeft = showsLeft
        self.alertPercent = Self.nearestChoice(alertPercent)
        self.readsOpenCodeGoLimits = readsOpenCodeGoLimits
        self.islandHidden = islandHidden
    }

    public func shows(_ agent: AgentID) -> Bool { !hidden.contains(agent) }

    /// Whether the tool has an icon on the island: it is shown, and not left out of the icons.
    public func showsIcon(_ agent: AgentID) -> Bool { shows(agent) && !islandHidden.contains(agent) }

    /// A percent that is not one of the choices becomes the nearest.
    static func nearestChoice(_ percent: Int) -> Int {
        alertChoices.min { abs($0 - percent) < abs($1 - percent) } ?? 80
    }

    private enum CodingKeys: String, CodingKey { case refresh, hidden, showsLeft, alertPercent, readsOpenCodeGoLimits, islandHidden }

    /// Lenient: what is missing or not understood (from another version) is the standard.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let standard = Self.standard
        let refresh = (try? container.decode(String.self, forKey: .refresh)).flatMap(AgentRefresh.init(rawValue:)) ?? standard.refresh
        let hidden = Set(((try? container.decode([String].self, forKey: .hidden)) ?? []).compactMap(AgentID.init(rawValue:)))
        let islandHidden = Set(((try? container.decode([String].self, forKey: .islandHidden)) ?? []).compactMap(AgentID.init(rawValue:)))
        self.init(
            refresh: refresh, hidden: hidden,
            showsLeft: (try? container.decode(Bool.self, forKey: .showsLeft)) ?? standard.showsLeft,
            alertPercent: (try? container.decode(Int.self, forKey: .alertPercent)) ?? standard.alertPercent,
            readsOpenCodeGoLimits: (try? container.decode(Bool.self, forKey: .readsOpenCodeGoLimits)) ?? false,
            islandHidden: islandHidden
        )
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(refresh.rawValue, forKey: .refresh)
        try container.encode(hidden.map(\.rawValue).sorted(), forKey: .hidden)
        try container.encode(showsLeft, forKey: .showsLeft)
        try container.encode(alertPercent, forKey: .alertPercent)
        try container.encode(readsOpenCodeGoLimits, forKey: .readsOpenCodeGoLimits)
        try container.encode(islandHidden.map(\.rawValue).sorted(), forKey: .islandHidden)
    }
}

extension NotchVisibility {
    /// Whether the percent a limit counts as high from is what the choice depends on: the icons that show
    /// "when a limit runs high, and when open".
    public func usesAlertThreshold(for item: NotchItem) -> Bool {
        item == .agentUsage && self == .activeOrOpen
    }
}
