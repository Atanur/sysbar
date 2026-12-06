import Foundation
import SysbarCore

/// The words for limits: what a kind of limit is called, how much of it is used, and when it starts over.
@MainActor
extension LimitWindow {
    /// The type of the limit, as the plans name them.
    var title: String {
        switch kind {
        case .fiveHour: L("5 hours")
        case .daily: L("Daily")
        case .weekly: L("Weekly")
        case .monthly: L("Monthly")
        case .other: otherTitle
        }
    }

    /// A window of another length is called what the tool called it, or what its length is.
    private var otherTitle: String {
        if !name.isEmpty { return name }
        guard let minutes else { return L("Other limit") }
        return Self.length(minutes: minutes)
    }

    private static func length(minutes: Int) -> String {
        let formatter = DateComponentsFormatter()
        formatter.unitsStyle = .full
        formatter.allowedUnits = minutes % 1440 == 0 ? [.day] : minutes % 60 == 0 ? [.hour] : [.minute]
        formatter.maximumUnitCount = 1
        return formatter.string(from: TimeInterval(minutes * 60)) ?? L("Other limit")
    }

    /// What kind of count a limit is in ("Premium requests"); nil for a limit that is a share.
    var unitTitle: String? { amount?.unit.title }

    /// "12 of 200 used" or "188 of 200 left"; nil for a limit that is not a count.
    func countText(showingLeft: Bool) -> String? {
        guard let amount else { return nil }
        if showingLeft { return L("%1$@ of %2$@ left", "\(max(amount.total - amount.used, 0))", "\(amount.total)") }
        return L("%1$@ of %2$@ used", "\(amount.used)", "\(amount.total)")
    }

    /// "58% used" or "42% left".
    func amountText(showingLeft: Bool) -> String {
        let percent = percent(showingLeft: showingLeft)
        return showingLeft ? L("%@%% left", "\(percent)") : L("%@%% used", "\(percent)")
    }

    /// "Resets in 3 d 4 h"; nil when the tool did not say when.
    func resetText(now: Date) -> String? {
        guard let resetsAt else { return nil }
        guard let countdown = ResetCountdown(until: resetsAt, now: now) else { return L("Starts over now") }
        return L("Resets in %@", Self.countdownText(countdown))
    }

    fileprivate static func countdownText(_ countdown: ResetCountdown, style: DateComponentsFormatter.UnitsStyle = .abbreviated) -> String {
        let formatter = DateComponentsFormatter()
        formatter.unitsStyle = style
        formatter.allowedUnits = [.day, .hour, .minute]
        formatter.maximumUnitCount = 2
        formatter.zeroFormattingBehavior = .dropAll
        let parts = DateComponents(day: countdown.days, hour: countdown.hours, minute: countdown.minutes)
        let text = formatter.string(from: parts) ?? ""
        return text.isEmpty ? L("under a minute") : text
    }

    // MARK: A row of a card

    /// The kind of limit in few characters, for a row's label: "5h", "Day", "Week", "Month".
    var shortTitle: String {
        switch kind {
        case .fiveHour: L("5h")
        case .daily: L("Day")
        case .weekly: L("Week")
        case .monthly: L("Month")
        case .other: otherTitle
        }
    }

    /// What a row is called: the kind, then what the limit counts alone ("Week · Fable", "5h · Gemini"),
    /// or for a count what it counts ("Premium"). The label gives way before the numbers do, so it is kept short.
    var rowLabel: String {
        // A count is named by what it counts ("Premium"); the month is implied, anything else is added.
        if let unit = amount?.unit.shortTitle { return kind == .monthly ? unit : "\(unit) · \(shortTitle)" }
        return [shortTitle, shortModel].compactMap { $0 }.joined(separator: " · ")
    }

    /// The row's number: "79%", or "68/200" for a limit that is a count.
    func valueText(showingLeft: Bool) -> String {
        if let amount {
            return "\(showingLeft ? max(amount.total - amount.used, 0) : amount.used)/\(amount.total)"
        }
        return "\(percent(showingLeft: showingLeft))%"
    }

    /// "3h 44m": time until it starts over, by itself; nil when the tool did not say when.
    func resetShort(now: Date) -> String? {
        guard let resetsAt, let countdown = ResetCountdown(until: resetsAt, now: now) else { return nil }
        return Self.countdownText(countdown)
    }

    /// The row in full for a tooltip: "Weekly · Fable · 58% used · 12 of 200 used · Resets in 3d 4h".
    func tooltip(showingLeft: Bool, now: Date) -> String {
        [title, unitTitle ?? model, amountText(showingLeft: showingLeft), countText(showingLeft: showingLeft), resetText(now: now)]
            .compactMap { $0 }.joined(separator: " · ")
    }

    /// The row for VoiceOver, with the time spelled out: "5 hours, 79% left, Resets in 3 hours, 44 minutes".
    func spoken(showingLeft: Bool, now: Date) -> String {
        var reset: String?
        if let resetsAt, let countdown = ResetCountdown(until: resetsAt, now: now) {
            reset = L("Resets in %@", Self.countdownText(countdown, style: .full))
        }
        return [[title, unitTitle ?? model].compactMap { $0 }.joined(separator: " "), amountText(showingLeft: showingLeft),
                countText(showingLeft: showingLeft), reset].compactMap { $0 }.joined(separator: ", ")
    }
}

extension LimitUnit {
    /// One word, for a row's label.
    @MainActor var shortTitle: String {
        switch self {
        case .premiumRequests: L("Premium")
        case .chatMessages: L("Chat")
        case .completions: L("Completions")
        }
    }
}

extension UsagePeriod {
    /// For a row's label.
    @MainActor var shortTitle: String {
        switch self {
        case .today: L("Today")
        case .last7Days: L("7 days")
        case .last30Days: L("30 days")
        }
    }
}

extension UsageTotals {
    /// What a row of use says in few characters: "4 · 1.3M" (sessions, tokens), or that there was no use.
    @MainActor var shortText: String {
        isEmpty ? L("No use") : "\(sessions) · \(tokens.formatted(.number.notation(.compactName)))"
    }
}

extension AgentCardLine {
    /// The line in full for a tooltip.
    @MainActor func tooltip(showingLeft: Bool, now: Date) -> String {
        switch self {
        case .limit(let window): window.tooltip(showingLeft: showingLeft, now: now)
        case .use(let period, let totals): "\(period.title): \(totals.text)"
        case .unlimited(let quotas): AgentCardLine.unlimitedText(quotas)
        }
    }

    /// The line for VoiceOver.
    @MainActor func spoken(showingLeft: Bool, now: Date) -> String {
        switch self {
        case .limit(let window): window.current(at: now).spoken(showingLeft: showingLeft, now: now)
        case .use(let period, let totals): "\(period.title): \(totals.text)"
        case .unlimited(let quotas): AgentCardLine.unlimitedText(quotas)
        }
    }

    /// "Chat and completions unlimited", or the one that is: a plan's quotas that have no limit, as one line.
    @MainActor static func unlimitedText(_ quotas: [UnlimitedQuota]) -> String {
        if quotas.contains(.chat), quotas.contains(.completions) { return L("Chat and completions unlimited") }
        return L("%@ unlimited", quotas.first == .chat ? L("Chat") : L("Completions"))
    }
}

extension LimitUnit {
    @MainActor var title: String {
        switch self {
        case .premiumRequests: L("Premium requests")
        case .chatMessages: L("Chat messages")
        case .completions: L("Completions")
        }
    }
}

extension UsagePeriod {
    @MainActor var title: String {
        switch self {
        case .today: L("Today")
        case .last7Days: L("Last 7 days")
        case .last30Days: L("Last 30 days")
        }
    }
}

extension UsageTotals {
    /// "Sessions 3 · 1.2M tokens · $0.84", or that there was no use.
    @MainActor var text: String {
        if isEmpty { return L("No use") }
        var parts = [L("Sessions %@", "\(sessions)"), L("%@ tokens", tokens.formatted(.number.notation(.compactName)))]
        if cost > 0 { parts.append(cost.formatted(.currency(code: "USD"))) }
        return parts.joined(separator: " · ")
    }
}

extension AgentUsageController.Note {
    /// Why a tool shows less than it could, and what to do about it.
    @MainActor var text: String {
        switch self {
        case .commandNotFound(let command): L("The %@ command was not found. Install it, or open it once in a terminal.", command.rawValue)
        case .couldNotRead(.gh): L("Couldn't read Copilot's quota. GitHub may have changed the address Sysbar asks, which it doesn't document.")
        case .couldNotRead(let command): L("Couldn't read the limits. Run %@ in a terminal and check that you are signed in.", command.rawValue)
        case .noLimits: L("No limits to show. Plans with a limit report it here; an API key has none.")
        case .signedOutOfGitHub: L("gh is not signed in to GitHub. Run gh auth login in a terminal.")
        case .noCopilot: L("No GitHub Copilot on this account.")
        case .noGoKey: L("No OpenCode Go key found in OpenCode's own file. Sign in with opencode auth login.")
        case .goKeyRefused: L("OpenCode refused the Go key. Sign in again with opencode auth login.")
        case .goKeyNotCovered: L("This key is not one OpenCode Go covers, so it has no Go limits.")
        case .goLimitsUnavailable: L("Couldn't reach OpenCode Go for the limits. Try again later.")
        }
    }
}

extension AgentRefresh {
    @MainActor var title: String {
        switch self {
        case .minutes5: L("Every 5 minutes")
        case .minutes10: L("Every 10 minutes")
        case .minutes15: L("Every 15 minutes")
        case .minutes30: L("Every 30 minutes")
        case .minutes60: L("Every hour")
        case .onOpen: L("Only when the panel opens")
        }
    }
}

extension NotchVisibility {
    /// What each choice is called for the Agent usage item, whose "while it applies" is a limit running high.
    @MainActor func title(for item: NotchItem) -> String {
        guard item == .agentUsage, self == .activeOrOpen else { return title }
        return L("When a limit runs high, and when open")
    }
}
