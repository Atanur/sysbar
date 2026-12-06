import SwiftUI
import SysbarCore

/// The Agent usage tab: a grid of cards, two to a row, one for each coding tool found, in a height that
/// never passes `AgentTabBudget.tabHeight`. A card is a one-line header (mark, name, how full its most
/// used limit is) and one line for each limit or each period of use; what does not fit is a "+N more"
/// line whose tooltip lists the rest. Where the cards go and how tall they are, how many lines a card
/// may have and which stay when there are too many, are `SysbarCore` functions; this only draws them.
struct AgentUsagePage: View {
    @ObservedObject var usage: AgentUsageController
    @ObservedObject var preferences: Preferences
    let isWide: Bool
    /// Settings to draw with instead of the user's, for the offscreen preview.
    var settingsOverride: AgentUsageSettings?

    var body: some View {
        // Redrawn every half minute, so a countdown, and a limit that has started over, stay right.
        TimelineView(.periodic(from: .now, by: 30)) { context in
            VStack(alignment: .leading, spacing: 6) {
                // Under the notch the panel's own first row has the name, Updated and Refresh; from the
                // menu bar the page has a row of its own for them.
                if !isWide { AgentUsageNarrowHeader(usage: usage) }
                AgentUsageGrid(
                    tools: usage.shownTools, isReading: usage.isReading,
                    settings: settingsOverride ?? preferences.agentUsage, now: context.date
                )
            }
        }
    }
}

/// The page's row when it has no panel header above it: its name, when it was read, and Refresh.
struct AgentUsageNarrowHeader: View {
    @ObservedObject var usage: AgentUsageController

    var body: some View {
        HStack(spacing: 8) {
            Text(L("Agent usage")).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer(minLength: 4)
            AgentUsageHeaderTools(usage: usage)
        }
        .frame(height: 24)
    }
}

/// "Updated 15 sec. ago" and the Refresh button: next to Settings in the panel's first row, or in the
/// page's own row.
struct AgentUsageHeaderTools: View {
    @ObservedObject var usage: AgentUsageController

    private static let updated: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        // "15 sec. ago", "vor 15 Sek.", "15 сек. назад": the short style reads right in every language, where
        // the abbreviated one gives "-15 с" in Russian and French.
        formatter.unitsStyle = .short
        return formatter
    }()

    /// How long a read ago, in words; under this many seconds it is "just now".
    private static let justNowSeconds: TimeInterval = 5

    static func updatedText(readAt: Date, now: Date) -> String {
        let age = max(0, now.timeIntervalSince(readAt))
        guard age >= justNowSeconds else { return L("Updated just now") }
        return L("Updated %@", updated.localizedString(for: readAt, relativeTo: now))
    }

    var body: some View {
        HStack(spacing: 6) {
            TimelineView(.periodic(from: .now, by: 30)) { context in
                // The formatter says "in 0 sec." for a read that has just finished, so a fresh one is "just now".
                Text(usage.lastRead.map { Self.updatedText(readAt: $0, now: context.date) } ?? "")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .fixedSize()
            }
            Button {
                usage.refresh()
            } label: {
                if usage.isReading {
                    ProgressView().controlSize(.small)
                } else {
                    Label(L("Refresh"), systemImage: "arrow.clockwise").labelStyle(.iconOnly)
                }
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .frame(width: 20, height: 20)
            .contentShape(Rectangle())
            .disabled(usage.isReading)
            .help(L("Read the limits now"))
            .accessibilityLabel(L("Refresh"))
        }
    }
}

/// The cards in their grid. Its height is the sum of the grid rows, computed from what each card has to
/// show, so fewer cards or fewer lines are a shorter area and the most is `AgentTabBudget.gridBudget`.
struct AgentUsageGrid: View {
    let tools: [AgentUsageController.Tool]
    let isReading: Bool
    let settings: AgentUsageSettings
    let now: Date

    private var rows: Int { AgentGridLayout.rowCount(forCount: tools.count) }

    var body: some View {
        if tools.isEmpty {
            Text(isReading
                ? L("Looking for coding tools…")
                : L("No coding tools found on this Mac yet. Sysbar looks for Claude Code, Codex, OpenCode, GitHub Copilot and Gemini."))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .tabCard()
        } else {
            grid
        }
    }

    private var plans: [AgentCardPlan] {
        let cap = AgentTabBudget.maxLines(gridRows: rows)
        return tools.map { AgentCardPlanner.plan(windows: $0.windows, figures: $0.figures, maxLines: cap, now: now) }
    }

    /// A card with nothing to list says why in a couple of lines.
    private func lines(of plan: AgentCardPlan) -> Int {
        plan.lineCount > 0 ? plan.lineCount : AgentTabBudget.noteLines
    }

    private var grid: some View {
        let plans = plans
        let lineCounts = plans.map(lines(of:))
        let heights = AgentTabBudget.rowHeights(lineCounts: lineCounts)
        return GeometryReader { proxy in
            let places = AgentGridLayout.placements(count: tools.count, width: proxy.size.width, gap: AgentTabBudget.columnGap)
            VStack(alignment: .leading, spacing: AgentTabBudget.rowGap) {
                ForEach(0..<heights.count, id: \.self) { row in
                    HStack(alignment: .top, spacing: AgentTabBudget.columnGap) {
                        ForEach(places.filter { $0.row == row }, id: \.index) { place in
                            AgentCardView(
                                tool: tools[place.index], plan: plans[place.index], isReading: isReading,
                                width: place.width, height: heights[row], settings: settings, now: now
                            )
                        }
                    }
                }
            }
            .frame(width: proxy.size.width, alignment: .topLeading)
        }
        .frame(height: AgentTabBudget.gridHeight(lineCounts: lineCounts))
    }
}

/// One tool's card.
struct AgentCardView: View {
    let tool: AgentUsageController.Tool
    let plan: AgentCardPlan
    let isReading: Bool
    let width: Double
    /// Nil lets the card be as tall as it is, for the preview to measure whether it fits its row.
    let height: Double?
    let settings: AgentUsageSettings
    let now: Date

    private var contentWidth: Double { AgentTabBudget.contentWidth(cardWidth: width) }
    private var style: AgentRowStyle { AgentRowStyle.style(forContentWidth: contentWidth) }
    private var showsLeft: Bool { settings.showsLeft }

    var body: some View {
        VStack(alignment: .leading, spacing: AgentTabBudget.cardHeaderGap) {
            header.frame(height: AgentTabBudget.cardHeaderHeight)
            lines
        }
        .padding(.horizontal, AgentTabBudget.cardHorizontalPadding)
        .padding(.vertical, AgentTabBudget.cardPadding)
        .frame(width: width, height: height.map { CGFloat($0) }, alignment: .topLeading)
        .background(
            Color.primary.opacity(0.06),
            in: RoundedRectangle(cornerRadius: MetricCardStyle.corner, style: .continuous)
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenLabel)
    }

    // MARK: Header

    private var mostUsed: LimitWindow? { AgentIslandRule.mostUsed(tool.windows, now: now) }

    private var header: some View {
        HStack(spacing: 6) {
            AgentMarkView(agent: tool.agent, size: 12)
            Text(style == .narrow ? tool.agent.shortTitle : tool.agent.title)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 4)
            if let notice = notice {
                Image(systemName: notice.symbol)
                    .font(.caption2)
                    .foregroundStyle(notice.isWarning ? AnyShapeStyle(.orange) : AnyShapeStyle(.tertiary))
                    .help(notice.text)
                    .accessibilityHidden(true)
            }
            if let most = mostUsed {
                let level = AgentLevel(used: most.used, alertPercent: settings.alertPercent)
                Text("\(most.percent(showingLeft: showsLeft))%")
                    .font(.caption2.weight(.semibold).monospacedDigit())
                    .foregroundStyle(level.color)
                    .fixedSize()
            }
        }
    }

    /// What the glyph in the header says: why the card shows less than it could, or how the numbers are read.
    private var notice: (symbol: String, text: String, isWarning: Bool)? {
        if let note = tool.note, plan.lineCount > 0 { return ("exclamationmark.circle", note.text, true) }
        guard tool.note == nil, plan.lineCount > 0 else { return nil }
        switch tool.agent {
        case .codex: return ("info.circle", L("Read from Codex's own session files. Not yet checked on a real install."), false)
        case .copilot: return ("info.circle", L("Read through gh from an address GitHub doesn't document, so it may stop working."), false)
        default: return nil
        }
    }

    // MARK: Lines

    @ViewBuilder
    private var lines: some View {
        VStack(alignment: .leading, spacing: AgentTabBudget.lineSpacing) {
            if plan.shown.isEmpty && plan.hidden.isEmpty {
                let text = tool.note?.text ?? (isReading ? L("Reading…") : L("Nothing read yet."))
                Text(text)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(AgentTabBudget.noteLines)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .help(text)
            } else {
                ForEach(Array(plan.shown.enumerated()), id: \.offset) { _, line in row(line) }
                if !plan.hidden.isEmpty { moreLine }
            }
        }
    }

    @ViewBuilder
    private func row(_ line: AgentCardLine) -> some View {
        switch line {
        case .limit(let stored):
            limitRow(stored.current(at: now))
                .help(line.tooltip(showingLeft: showsLeft, now: now))
        case .use(let period, let totals):
            usageRow(label: period.shortTitle, value: totals.shortText)
                .help(line.tooltip(showingLeft: showsLeft, now: now))
        case .unlimited(let quotas):
            Text(AgentCardLine.unlimitedText(quotas))
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, minHeight: AgentTabBudget.lineHeight, maxHeight: AgentTabBudget.lineHeight, alignment: .leading)
                .help(AgentCardLine.unlimitedText(quotas))
        }
    }

    private var moreLine: some View {
        Text(L("+%@ more", "\(plan.hiddenCount)"))
            .font(.caption2)
            .foregroundStyle(.tertiary)
            .lineLimit(1)
            .frame(maxWidth: .infinity, minHeight: AgentTabBudget.lineHeight, maxHeight: AgentTabBudget.lineHeight, alignment: .leading)
            .help(plan.hidden.map { $0.tooltip(showingLeft: showsLeft, now: now) }.joined(separator: "\n"))
    }

    // MARK: A limit

    /// The widest label and value of the card's rows, as they are drawn, for the columns to fit them.
    private static let labelFont = NSFont.systemFont(ofSize: NSFont.preferredFont(forTextStyle: .caption2).pointSize, weight: .medium)
    private static let valueFont = NSFont.monospacedDigitSystemFont(ofSize: NSFont.preferredFont(forTextStyle: .caption2).pointSize, weight: .regular)

    private static func width(of text: String, _ font: NSFont) -> Double {
        // A point of margin, so rounding never cuts the last letter.
        ceil((text as NSString).size(withAttributes: [.font: font]).width) + 1
    }

    private var longestLabel: Double {
        plan.shown.map { line -> Double in
            switch line {
            case .limit(let window): Self.width(of: window.rowLabel, Self.labelFont)
            case .use(let period, _): Self.width(of: period.shortTitle, Self.labelFont)
            case .unlimited: 0
            }
        }.max() ?? 0
    }

    private var valueWidth: Double {
        AgentRowStyle.valueWidth(longestValue: plan.shown.compactMap { line -> Double? in
            if case .limit(let window) = line { return Self.width(of: window.current(at: now).valueText(showingLeft: showsLeft), Self.valueFont) }
            return nil
        }.max() ?? 0)
    }

    private var labelWidth: Double {
        AgentRowStyle.labelWidth(contentWidth: contentWidth, style: style, longestLabel: longestLabel, valueWidth: valueWidth)
    }

    private func limitRow(_ window: LimitWindow) -> some View {
        let level = AgentLevel(used: window.used, alertPercent: settings.alertPercent)
        let fraction = showsLeft ? 1 - window.used : window.used
        let value = window.valueText(showingLeft: showsLeft)
        let reset = style == .wide ? window.resetShort(now: now) : nil

        func content(showingReset: Bool) -> some View {
            HStack(spacing: AgentRowStyle.rowSpacing) {
                Text(window.rowLabel)
                    .font(.caption2.weight(.medium))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(width: labelWidth, alignment: .leading)
                AgentBar(fraction: fraction, color: level.color)
                    .frame(height: 4)
                    .frame(minWidth: AgentRowStyle.barMin, idealWidth: AgentRowStyle.barMin, maxWidth: .infinity)
                Text(value)
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(level == .normal ? Color.secondary : level.color)
                    .lineLimit(1)
                    .fixedSize()
                    .frame(minWidth: valueWidth, alignment: .trailing)
                if showingReset, let reset {
                    Text(reset)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .fixedSize()
                        .frame(minWidth: AgentRowStyle.resetWidth, alignment: .trailing)
                }
            }
            .frame(height: AgentTabBudget.lineHeight)
        }

        // A wide row has the time left beside the number; if the words are long (German, Russian) and it
        // does not fit, the row drops it, and the time stays in the tooltip. Numbers are never cut.
        return Group {
            if reset != nil {
                ViewThatFits(in: .horizontal) {
                    content(showingReset: true)
                    content(showingReset: false)
                }
            } else {
                content(showingReset: false)
            }
        }
    }

    // MARK: Use

    private func usageRow(label: String, value: String) -> some View {
        HStack(spacing: AgentRowStyle.rowSpacing) {
            Text(label)
                .font(.caption2.weight(.medium))
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(width: labelWidth, alignment: .leading)
            Spacer(minLength: 0)
            Text(value)
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .fixedSize()
        }
        .frame(height: AgentTabBudget.lineHeight)
    }

    // MARK: VoiceOver

    /// The whole card in one sentence, with the lines that did not fit too: "Claude Code: 5 hours, 79% left,
    /// Resets in 3 hours, 44 minutes; Weekly, 38% left…".
    private var spokenLabel: String {
        let lines = (plan.shown + plan.hidden).map { $0.spoken(showingLeft: showsLeft, now: now) }
        let body = lines.isEmpty ? (tool.note?.text ?? (isReading ? L("Reading…") : L("Nothing read yet."))) : lines.joined(separator: "; ")
        return "\(tool.agent.title): \(body)"
    }
}

/// A bar that fills from the leading edge, in the limit's colour.
struct AgentBar: View {
    let fraction: Double
    let color: Color

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.12))
                Capsule()
                    .fill(color)
                    .frame(width: max(proxy.size.height, proxy.size.width * min(max(fraction, 0), 1)))
            }
        }
        .accessibilityHidden(true)
    }
}
