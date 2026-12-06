import Foundation

/// A coding agent Sysbar knows by name. Claude Code, Codex, Gemini (Google's Antigravity CLI, `agy`) and
/// GitHub Copilot tell what their limits are; OpenCode tells what was used, and its limits only when the
/// user lets Sysbar read the key for them.
public enum AgentID: String, CaseIterable, Codable, Sendable {
    case claudeCode, codex, opencode, copilot, gemini

    /// The name the tool goes by; a brand, so it is not translated.
    public var title: String {
        switch self {
        case .claudeCode: "Claude Code"
        case .codex: "Codex"
        case .opencode: "OpenCode"
        case .copilot: "GitHub Copilot"
        case .gemini: "Gemini"
        }
    }

    /// The name in less room, for a narrow card's header: Copilot's without "GitHub".
    public var shortTitle: String { self == .copilot ? "Copilot" : title }

    public var mark: AgentMark {
        switch self {
        case .claudeCode: .claude
        case .codex: .openAI
        case .opencode: .opencode
        case .copilot: .copilot
        case .gemini: .gemini
        }
    }

    /// The folder the tool keeps its own files in, from the home folder: what tells that it is installed.
    /// Copilot's quota is the account's, so its folder is not what makes it show: `gh` is.
    public var homeFolder: String {
        switch self {
        case .claudeCode: ".claude"
        case .codex: ".codex"
        case .opencode: ".local/share/opencode"
        case .copilot: ".copilot"
        case .gemini: ".gemini"
        }
    }

    /// Whether the tool reports limits on its own. OpenCode reports only what was used; its limits are an
    /// opt-in that needs a key.
    public var reportsLimits: Bool { self != .opencode }

    /// Whether the tool can have a ring on the island, which needs a limit with a percent to draw.
    public func canShowRing(readingOpenCodeLimits: Bool) -> Bool {
        self != .opencode || readingOpenCodeLimits
    }
}

/// A kind of count a limit is measured in, where the tool says how many and not only how much.
public enum LimitUnit: Hashable, Sendable {
    case premiumRequests, chatMessages, completions
}

/// How many of a limit are used, out of how many it allows.
public struct LimitAmount: Equatable, Hashable, Sendable {
    public let used: Int
    public let total: Int
    public let unit: LimitUnit

    public init(used: Int, total: Int, unit: LimitUnit) {
        self.used = used
        self.total = total
        self.unit = unit
    }
}

/// A period that what was used is added up over.
public enum UsagePeriod: Hashable, Sendable {
    case today, last7Days, last30Days

    /// How many days back `opencode stats --days` goes for it; 0 is today.
    public var days: Int {
        switch self {
        case .today: 0
        case .last7Days: 7
        case .last30Days: 30
        }
    }
}

/// What was used over a period: sessions, tokens (input, output and reasoning) and what it cost.
public struct UsageTotals: Equatable, Hashable, Sendable {
    public let sessions: Int
    public let tokens: Int
    public let cost: Double

    public init(sessions: Int, tokens: Int, cost: Double) {
        self.sessions = sessions
        self.tokens = tokens
        self.cost = cost
    }

    public var isEmpty: Bool { sessions == 0 && tokens == 0 && cost == 0 }
}

/// What a plan has no limit on.
public enum UnlimitedQuota: Hashable, Sendable {
    case chat, completions
}

/// A line of a tool's card that is not a limit with a bar: what was used over a period, or a quota
/// the plan does not limit. It never counts for the island's ring or its "high" state.
public enum UsageFigure: Equatable, Hashable, Sendable, Identifiable {
    case use(UsagePeriod, UsageTotals)
    case unlimited(UnlimitedQuota)

    public var id: String {
        switch self {
        case .use(let period, _): "use|\(period)"
        case .unlimited(let quota): "unlimited|\(quota)"
        }
    }
}

/// What a limit counts over: the kind of window, as a subscription names them.
public enum LimitKind: Hashable, Sendable {
    /// A rolling window of five hours, which Claude calls the session.
    case fiveHour
    case daily
    case weekly
    case monthly
    /// A window of another length, or one the tool did not describe.
    case other
}

/// One limit of one tool: how much of it is used and when it starts over.
public struct LimitWindow: Equatable, Hashable, Sendable, Identifiable {
    public let kind: LimitKind
    /// The model the limit counts alone; nil for a limit on everything.
    public let model: String?
    /// The name the tool gave it, for a window that has no kind of its own.
    public let name: String
    /// The share used, 1 being all of it; it can pass 1.
    public let used: Double
    public let resetsAt: Date?
    /// The window's length, where the tool says it.
    public let minutes: Int?
    /// How many are used of how many, where the limit is a count (Copilot's requests a month).
    public let amount: LimitAmount?

    public init(
        kind: LimitKind, model: String?, name: String, used: Double, resetsAt: Date?, minutes: Int? = nil,
        amount: LimitAmount? = nil
    ) {
        self.kind = kind
        self.model = model
        self.name = name
        self.used = used
        self.resetsAt = resetsAt
        self.minutes = minutes
        self.amount = amount
    }

    public var id: String { "\(kind)|\(model ?? "")|\(name)|\(amount.map { "\($0.unit)" } ?? "")" }

    /// The model or group of models the limit counts alone, without the word "models" that groups end
    /// in ("Gemini Models" is "Gemini"), for a row that has little room.
    public var shortModel: String? {
        guard var name = model?.trimmingCharacters(in: .whitespaces), !name.isEmpty else { return nil }
        for suffix in [" models", " Models", " model", " Model"] where name.hasSuffix(suffix) {
            name = String(name.dropLast(suffix.count))
            break
        }
        return name
    }

    /// The window as it stands at `now`: one whose reset time has passed has started over, so nothing is
    /// used in it until the tool says otherwise.
    public func current(at now: Date) -> LimitWindow {
        guard let resetsAt, resetsAt <= now else { return self }
        return LimitWindow(
            kind: kind, model: model, name: name, used: 0, resetsAt: nil, minutes: minutes,
            amount: amount.map { LimitAmount(used: 0, total: $0.total, unit: $0.unit) }
        )
    }

    /// The share as a whole percent, used or what is left, kept between 0 and 100.
    public func percent(showingLeft: Bool) -> Int {
        let used = min(max((used * 100).rounded(), 0), 100)
        return Int(showingLeft ? 100 - used : used)
    }
}

/// How full a limit is, as the ring and the bars colour it.
public enum AgentLevel: Equatable, Sendable {
    case normal, high, critical

    /// High from the percent the user chose; critical from 95, or from the chosen percent if that is higher.
    public init(used: Double, alertPercent: Int) {
        let percent = used * 100
        if percent >= max(95, Double(alertPercent)) - 0.0001 {
            self = .critical
        } else if percent >= Double(alertPercent) - 0.0001 {
            self = .high
        } else {
            self = .normal
        }
    }
}

/// What the island's ring and its "high" state are drawn from.
public enum AgentIslandRule {
    /// The window with the most used, ignoring those that have started over.
    public static func mostUsed(_ windows: [LimitWindow], now: Date) -> LimitWindow? {
        windows.map { $0.current(at: now) }.max { $0.used < $1.used }
    }

    /// Whether any window has reached the percent chosen.
    public static func isHigh(_ windows: [LimitWindow], alertPercent: Int, now: Date) -> Bool {
        guard let most = mostUsed(windows, now: now) else { return false }
        return most.used * 100 >= Double(alertPercent) - 0.0001
    }
}

/// Time left until a limit starts over, as the days, hours and minutes to say it in.
public struct ResetCountdown: Equatable, Sendable {
    public let days: Int
    public let hours: Int
    public let minutes: Int

    public init(days: Int, hours: Int, minutes: Int) {
        self.days = days
        self.hours = hours
        self.minutes = minutes
    }

    /// Nil once the time has passed.
    public init?(until date: Date, now: Date) {
        let seconds = date.timeIntervalSince(now)
        guard seconds >= 0 else { return nil }
        let total = Int(seconds / 60)
        self.init(days: total / 1440, hours: total % 1440 / 60, minutes: total % 60)
    }
}
