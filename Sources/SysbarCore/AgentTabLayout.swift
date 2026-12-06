import Foundation

// The Agent usage tab is a grid of cards, two to a row, in a fixed budget of height. What goes where
// and how tall each part is are rules, kept here as plain functions so they are tested and the views only
// draw what they say.

/// Where a card sits in the grid: its row and column, whether it spans both columns, and where it starts
/// and how wide it is for a container of a given width.
public struct AgentGridPlacement: Equatable, Sendable {
    public let index: Int
    public let row: Int
    public let column: Int
    /// 1 for a half, 2 for a card across both columns.
    public let span: Int
    public let x: Double
    public let width: Double

    public init(index: Int, row: Int, column: Int, span: Int, x: Double, width: Double) {
        self.index = index
        self.row = row
        self.column = column
        self.span = span
        self.x = x
        self.width = width
    }
}

/// Two columns. One card is the whole width; two are half each with a gap between; with three the last
/// is across both columns; four are two by two; and so on, an odd last card always across.
public enum AgentGridLayout {
    public static let columns = 2

    public static func rowCount(forCount count: Int) -> Int {
        count <= 0 ? 0 : (count + columns - 1) / columns
    }

    public static func placements(count: Int, width: Double, gap: Double) -> [AgentGridPlacement] {
        guard count > 0 else { return [] }
        let half = max((width - gap) / 2, 0)
        return (0..<count).map { index in
            let row = index / columns
            let alone = index == count - 1 && count % columns == 1
            if alone {
                return AgentGridPlacement(index: index, row: row, column: 0, span: columns, x: 0, width: max(width, 0))
            }
            let column = index % columns
            return AgentGridPlacement(index: index, row: row, column: column, span: 1, x: Double(column) * (half + gap), width: half)
        }
    }
}

/// The height the tab may take and how it is shared out.
///
/// The whole tab is `tabHeight` at most: the panel's first row, a gap, and the grid. That is about 45%
/// shorter than the page it replaces (about 700 points) and shorter than the System page (about 376), and
/// it is what three grid rows of three lines each come to, which is the fullest the tab gets with all
/// five tools present and Claude Code's usual three limits. Each grid row gets an equal share of the
/// grid's budget at most, a card's lines are what fit in its row, and so a card can never be cut off.
public enum AgentTabBudget {
    /// The tab, first row to last card, in points.
    public static let tabHeight = 336.0
    /// The panel's first row under the notch: the tab's name, Update and Settings; as tall as the strip's
    /// largest icon.
    public static let headerHeight = 30.0
    /// Between that row and the cards.
    public static let headerGap = 8.0
    /// The room for the cards.
    public static let gridBudget = tabHeight - headerHeight - headerGap

    public static let columnGap = 8.0
    public static let rowGap = 8.0

    /// Inside a card: padding at the sides, at the top and bottom, its one-line header and the gap under it.
    public static let cardHorizontalPadding = 8.0
    public static let cardPadding = 8.0
    public static let cardHeaderHeight = 16.0
    public static let cardHeaderGap = 6.0
    /// A line of a card (one limit, or one line of use) and the space between two.
    public static let lineHeight = 16.0
    public static let lineSpacing = 4.0
    /// A card with nothing to list says why in this many lines.
    public static let noteLines = 2

    /// What a card is besides its lines.
    public static let cardChrome = 2 * cardPadding + cardHeaderHeight + cardHeaderGap

    /// The width a card's rows have: the card's less its padding.
    public static func contentWidth(cardWidth: Double) -> Double {
        max(cardWidth - 2 * cardHorizontalPadding, 0)
    }

    /// A card with `lines` lines; one with none is a card with its header.
    public static func cardHeight(lines: Int) -> Double {
        let lines = max(lines, 1)
        return cardChrome + Double(lines) * lineHeight + Double(lines - 1) * lineSpacing
    }

    /// The most a grid row of a grid of `rows` rows may be: an equal share of the budget.
    public static func gridRowHeightCap(rows: Int) -> Double {
        let rows = max(rows, 1)
        return (gridBudget - Double(rows - 1) * rowGap) / Double(rows)
    }

    /// The lines a card may have, the "more" line among them, in a grid of `rows` rows.
    public static func maxLines(gridRows rows: Int) -> Int {
        let room = gridRowHeightCap(rows: rows) - cardChrome + lineSpacing
        return max(Int((room / (lineHeight + lineSpacing)).rounded(.down)), 1)
    }

    /// The height of each grid row for cards with these line counts, in order: as tall as the tallest
    /// card in it, and never more than its share.
    public static func rowHeights(lineCounts: [Int]) -> [Double] {
        let rows = AgentGridLayout.rowCount(forCount: lineCounts.count)
        guard rows > 0 else { return [] }
        let cap = gridRowHeightCap(rows: rows)
        return (0..<rows).map { row in
            let cards = lineCounts[(row * AgentGridLayout.columns)..<min((row + 1) * AgentGridLayout.columns, lineCounts.count)]
            return min(cards.map { cardHeight(lines: $0) }.max() ?? 0, cap)
        }
    }

    /// The grid's height: its rows and the gaps between them; nothing for no cards.
    public static func gridHeight(lineCounts: [Int]) -> Double {
        let heights = rowHeights(lineCounts: lineCounts)
        return heights.reduce(0, +) + Double(max(heights.count - 1, 0)) * rowGap
    }
}

/// How a limit's row is laid out, by the width of the card's content: a wide row also has the reset
/// text, a narrow one keeps it for the tooltip. Numbers are never cut: the label gives way first, then
/// the bar.
public enum AgentRowStyle: Equatable, Sendable {
    case wide, narrow

    /// From this content width the reset text is tried beside the bar; if the words are too long for the
    /// row it is dropped for that card all the same.
    public static let wideFrom = 200.0

    public static let rowSpacing = 6.0
    /// The reset text's column, the bar's least width, and the least of the label and value columns.
    public static let resetWidth = 44.0
    public static let barMin = 30.0
    public static let labelMin = 30.0
    public static let valueMin = 24.0

    public static func style(forContentWidth width: Double) -> AgentRowStyle {
        width >= wideFrom ? .wide : .narrow
    }

    /// The value column: as wide as the longest value, so "79%" does not take the room "132/200" needs.
    public static func valueWidth(longestValue: Double) -> Double {
        max(longestValue, valueMin)
    }

    /// The label column: as wide as the longest label in the card, so the bars line up and nothing is cut
    /// that has room, but never so wide that the bar, the value and (in a wide row) the reset lose theirs.
    /// A label that is longer than that is cut at its end; numbers never are.
    public static func labelWidth(contentWidth: Double, style: AgentRowStyle, longestLabel: Double, valueWidth: Double) -> Double {
        let reset = style == .wide ? resetWidth + rowSpacing : 0
        let room = contentWidth - valueWidth - reset - barMin - 2 * rowSpacing
        return min(max(longestLabel, labelMin), max(room, labelMin))
    }
}

/// One line of a card.
public enum AgentCardLine: Equatable, Sendable {
    case limit(LimitWindow)
    case use(UsagePeriod, UsageTotals)
    /// The quotas the plan does not limit, as one line.
    case unlimited([UnlimitedQuota])
}

/// What a card lists: the lines it shows and the ones that did not fit, which the "more" line stands for.
public struct AgentCardPlan: Equatable, Sendable {
    public let shown: [AgentCardLine]
    public let hidden: [AgentCardLine]

    public var hiddenCount: Int { hidden.count }
    /// The lines the card takes, with the "more" line when there is one.
    public var lineCount: Int { shown.count + (hidden.isEmpty ? 0 : 1) }
}

public enum AgentCardPlanner {
    /// The lines of a card, trimmed to `maxLines` with the "more" line counted among them. When all fit
    /// they keep the tool's own order. When not, the limits under most pressure stay (a window that
    /// has started over counts as empty), then the lines of use, then the quotas that are not limited;
    /// those that stay are shown in the order they had, and the rest wait for the tooltip, most
    /// pressing first.
    public static func plan(windows: [LimitWindow], figures: [UsageFigure], maxLines: Int, now: Date) -> AgentCardPlan {
        var lines = windows.map(AgentCardLine.limit)
        var unlimited: [UnlimitedQuota] = []
        for figure in figures {
            switch figure {
            case .use(let period, let totals): lines.append(.use(period, totals))
            case .unlimited(let quota): unlimited.append(quota)
            }
        }
        if !unlimited.isEmpty { lines.append(.unlimited(unlimited)) }
        guard lines.count > max(maxLines, 1) else { return AgentCardPlan(shown: lines, hidden: []) }

        let keep = max(maxLines - 1, 0)
        let ranked = lines.indices.sorted { lhs, rhs in
            let (a, b) = (pressure(lines[lhs], now: now), pressure(lines[rhs], now: now))
            return a != b ? a > b : lhs < rhs
        }
        let kept = Set(ranked.prefix(keep))
        return AgentCardPlan(
            shown: lines.indices.filter { kept.contains($0) }.map { lines[$0] },
            hidden: ranked.dropFirst(keep).map { lines[$0] }
        )
    }

    /// How pressing a line is, to rank it: a limit by how full it is, then lines of use, then the rest.
    private static func pressure(_ line: AgentCardLine, now: Date) -> Double {
        switch line {
        case .limit(let window): 10 + window.current(at: now).used
        case .use: 5
        case .unlimited: 0
        }
    }
}
