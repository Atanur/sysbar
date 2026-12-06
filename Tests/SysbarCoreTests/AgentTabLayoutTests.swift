import Foundation
import Testing
@testable import SysbarCore

@Suite struct AgentGridLayoutTests {
    /// The island panel's page is 546 points wide (570 less 12 at each side); the card gap is 8.
    private let width = 546.0
    private let gap = AgentTabBudget.columnGap

    @Test func noCardsHaveNoPlaces() {
        #expect(AgentGridLayout.placements(count: 0, width: width, gap: gap).isEmpty)
        #expect(AgentGridLayout.rowCount(forCount: 0) == 0)
    }

    @Test func oneCardTakesTheWholeWidth() {
        let places = AgentGridLayout.placements(count: 1, width: width, gap: gap)
        #expect(places == [AgentGridPlacement(index: 0, row: 0, column: 0, span: 2, x: 0, width: 546)])
        #expect(AgentGridLayout.rowCount(forCount: 1) == 1)
    }

    @Test func twoCardsShareTheRowHalfEachWithAGapBetween() {
        let places = AgentGridLayout.placements(count: 2, width: width, gap: gap)
        #expect(places.map(\.row) == [0, 0])
        #expect(places.map(\.column) == [0, 1])
        #expect(places.map(\.span) == [1, 1])
        #expect(places.map(\.width) == [269, 269])
        #expect(places.map(\.x) == [0, 277])
        // Two halves and the gap are the whole width.
        #expect(places[0].width + gap + places[1].width == width)
        #expect(AgentGridLayout.rowCount(forCount: 2) == 1)
    }

    @Test func threeCardsHaveTheLastOneAcrossBothColumns() {
        let places = AgentGridLayout.placements(count: 3, width: width, gap: gap)
        #expect(places.map(\.row) == [0, 0, 1])
        #expect(places.map(\.span) == [1, 1, 2])
        #expect(places[2].x == 0)
        #expect(places[2].width == width)
        #expect(AgentGridLayout.rowCount(forCount: 3) == 2)
    }

    @Test func fourCardsAreTwoByTwo() {
        let places = AgentGridLayout.placements(count: 4, width: width, gap: gap)
        #expect(places.map(\.row) == [0, 0, 1, 1])
        #expect(places.map(\.column) == [0, 1, 0, 1])
        #expect(places.allSatisfy { $0.span == 1 && $0.width == 269 })
        #expect(AgentGridLayout.rowCount(forCount: 4) == 2)
    }

    @Test func fiveCardsHaveThreeRowsAndTheLastIsFullWidth() {
        let places = AgentGridLayout.placements(count: 5, width: width, gap: gap)
        #expect(places.map(\.row) == [0, 0, 1, 1, 2])
        #expect(places.map(\.span) == [1, 1, 1, 1, 2])
        #expect(places[4].width == width)
        #expect(AgentGridLayout.rowCount(forCount: 5) == 3)
    }

    @Test func theSameRuleHoldsForAnyCount() {
        for count in 1...9 {
            let places = AgentGridLayout.placements(count: count, width: 400, gap: 8)
            #expect(places.count == count)
            #expect(places.map(\.index) == Array(0..<count))
            #expect(AgentGridLayout.rowCount(forCount: count) == (count + 1) / 2)
            #expect(places.last?.row == AgentGridLayout.rowCount(forCount: count) - 1)
            // Only an odd count out leaves a card on its own, and it spans.
            #expect((places.last?.span == 2) == (count % 2 == 1))
            // Nothing runs past the container.
            #expect(places.allSatisfy { $0.x >= 0 && $0.x + $0.width <= 400.0001 })
        }
    }

    @Test func aWidthSmallerThanTheGapNeverGivesANegativeWidth() {
        let places = AgentGridLayout.placements(count: 2, width: 4, gap: 8)
        #expect(places.allSatisfy { $0.width >= 0 })
    }
}

@Suite struct AgentTabBudgetTests {
    @Test func theTabIsShorterThanTheOldPageAndTheSystemPage() {
        // The old page was about 700 points; the System page is about 376 under the strip.
        #expect(AgentTabBudget.tabHeight == 336)
        #expect(AgentTabBudget.tabHeight < 376)
        #expect(AgentTabBudget.gridBudget == AgentTabBudget.tabHeight - AgentTabBudget.headerHeight - AgentTabBudget.headerGap)
        #expect(AgentTabBudget.gridBudget == 298)
    }

    @Test func aCardIsItsChromePlusItsLines() {
        #expect(AgentTabBudget.cardChrome == 38)
        #expect(AgentTabBudget.cardHeight(lines: 1) == 54)
        #expect(AgentTabBudget.cardHeight(lines: 3) == 94)
        #expect(AgentTabBudget.cardHeight(lines: 5) == 134)
        // A card with nothing to list is still a card with its header.
        #expect(AgentTabBudget.cardHeight(lines: 0) == AgentTabBudget.cardHeight(lines: 1))
    }

    @Test func eachGridRowGetsAnEqualShareOfTheBudget() {
        #expect(AgentTabBudget.gridRowHeightCap(rows: 1) == 298)
        #expect(AgentTabBudget.gridRowHeightCap(rows: 2) == 145)
        #expect(AgentTabBudget.gridRowHeightCap(rows: 3) == 94)
        #expect(AgentTabBudget.gridRowHeightCap(rows: 0) == 298)
    }

    @Test func theLinesACardMayShowFollowFromTheRowItGets() {
        #expect(AgentTabBudget.maxLines(gridRows: 3) == 3)
        #expect(AgentTabBudget.maxLines(gridRows: 2) == 5)
        #expect(AgentTabBudget.maxLines(gridRows: 1) == 13)
        // The fewer the rows, the more lines.
        #expect(AgentTabBudget.maxLines(gridRows: 1) > AgentTabBudget.maxLines(gridRows: 2))
        #expect(AgentTabBudget.maxLines(gridRows: 2) > AgentTabBudget.maxLines(gridRows: 3))
    }

    @Test func aCardAtItsLineCapFitsItsRow() {
        for rows in 1...3 {
            let lines = AgentTabBudget.maxLines(gridRows: rows)
            #expect(AgentTabBudget.cardHeight(lines: lines) <= AgentTabBudget.gridRowHeightCap(rows: rows))
            // And one line more would not.
            #expect(AgentTabBudget.cardHeight(lines: lines + 1) > AgentTabBudget.gridRowHeightCap(rows: rows))
        }
    }

    @Test func cardsInARowAreAsTallAsTheTallest() {
        #expect(AgentTabBudget.rowHeights(lineCounts: [2, 4]) == [AgentTabBudget.cardHeight(lines: 4)])
        #expect(AgentTabBudget.rowHeights(lineCounts: [1, 1, 3]) == [AgentTabBudget.cardHeight(lines: 1), AgentTabBudget.cardHeight(lines: 3)])
    }

    @Test func fewerCardsMakeAShorterAreaNotAStretchedOne() {
        let one = AgentTabBudget.gridHeight(lineCounts: [3])
        let two = AgentTabBudget.gridHeight(lineCounts: [3, 3])
        let four = AgentTabBudget.gridHeight(lineCounts: [3, 3, 3, 3])
        #expect(one == AgentTabBudget.cardHeight(lines: 3))
        #expect(two == one)
        #expect(four == 2 * one + AgentTabBudget.rowGap)
        #expect(four < AgentTabBudget.gridBudget)
        #expect(AgentTabBudget.gridHeight(lineCounts: []) == 0)
    }

    @Test func theWorstCaseNeverPassesTheBudget() {
        for count in 1...5 {
            let rows = AgentGridLayout.rowCount(forCount: count)
            let cap = AgentTabBudget.maxLines(gridRows: rows)
            // Every card at the cap, and every card at one line.
            for lines in [1, cap] {
                let height = AgentTabBudget.gridHeight(lineCounts: Array(repeating: lines, count: count))
                #expect(height <= AgentTabBudget.gridBudget, "n=\(count) lines=\(lines): \(height)")
            }
        }
        // The fullest tab: five cards of three lines is exactly the budget.
        #expect(AgentTabBudget.gridHeight(lineCounts: [3, 3, 3, 3, 3]) == AgentTabBudget.gridBudget)
    }

    @Test func aCardThatAsksForMoreThanTheCapIsHeldToIt() {
        let height = AgentTabBudget.gridHeight(lineCounts: [40, 40, 40, 40, 40])
        #expect(height <= AgentTabBudget.gridBudget)
    }

    @Test func theWholeTabIsHeaderGapAndGrid() {
        let tab = AgentTabBudget.headerHeight + AgentTabBudget.headerGap + AgentTabBudget.gridHeight(lineCounts: [3, 3, 3, 3, 3])
        #expect(tab == AgentTabBudget.tabHeight)
    }
}

@Suite struct AgentRowStyleTests {
    @Test func aRowThatHasRoomShowsItsResetAndANarrowOneKeepsItForTheTooltip() {
        // An island card's content: (546 − 8) / 2 less its padding.
        #expect(AgentRowStyle.style(forContentWidth: 253) == .wide)
        // A popover card's content: (316 − 8) / 2 less its padding.
        #expect(AgentRowStyle.style(forContentWidth: 138) == .narrow)
        #expect(AgentRowStyle.style(forContentWidth: AgentRowStyle.wideFrom) == .wide)
        #expect(AgentRowStyle.style(forContentWidth: AgentRowStyle.wideFrom - 1) == .narrow)
        // A full-width card in the popover has room too.
        #expect(AgentRowStyle.style(forContentWidth: 300) == .wide)
    }

    @Test func theValueColumnFitsTheLongestValue() {
        #expect(AgentRowStyle.valueWidth(longestValue: 18) == AgentRowStyle.valueMin)
        #expect(AgentRowStyle.valueWidth(longestValue: 41) == 41)
    }

    @Test func theLabelColumnFitsTheLongestLabelWhenThereIsRoom() {
        // A wide island card: 253 of content. A label of 90 points fits whole.
        let wide = AgentRowStyle.labelWidth(contentWidth: 253, style: .wide, longestLabel: 90, valueWidth: 26)
        #expect(wide == 90)
        // Short labels give a column no narrower than the minimum, so the bars of a card line up.
        #expect(AgentRowStyle.labelWidth(contentWidth: 253, style: .wide, longestLabel: 12, valueWidth: 26) == AgentRowStyle.labelMin)
    }

    @Test func aLongLabelGivesWayBeforeTheBarTheValueAndTheReset() {
        // A row has the style its width gives it: wide from the threshold, narrow below.
        for content in [120.0, 138, 199, 200, 253, 300, 530] {
            do {
                let style = AgentRowStyle.style(forContentWidth: content)
                let value = AgentRowStyle.valueWidth(longestValue: 41)
                let label = AgentRowStyle.labelWidth(contentWidth: content, style: style, longestLabel: 400, valueWidth: value)
                let reset = style == .wide ? AgentRowStyle.resetWidth + AgentRowStyle.rowSpacing : 0
                let bar = content - label - value - reset - 2 * AgentRowStyle.rowSpacing
                #expect(bar >= AgentRowStyle.barMin - 0.0001 || content < 138, "content \(content) \(style): bar \(bar)")
                #expect(label >= AgentRowStyle.labelMin)
            }
        }
    }

    @Test func aPopoverCardHasRoomForAReadableBarNextToALongLabel() {
        // A popover card's content is 138: "Week · Fable" (about 62) and "79%" (about 24) leave a bar of 40.
        let value = AgentRowStyle.valueWidth(longestValue: 24)
        let label = AgentRowStyle.labelWidth(contentWidth: 138, style: .narrow, longestLabel: 62, valueWidth: value)
        #expect(label == 62)
        #expect(138 - label - value - 2 * AgentRowStyle.rowSpacing == 40)
    }

    @Test func aWideRowAtTheThresholdStillLeavesTheBarItsMinimum() {
        let content = AgentRowStyle.wideFrom
        let used = AgentRowStyle.labelMin + AgentRowStyle.valueMin + AgentRowStyle.resetWidth + 3 * AgentRowStyle.rowSpacing
        #expect(content - used >= AgentRowStyle.barMin)
    }
}

@Suite struct AgentCardPlannerTests {
    private static let now = Date(timeIntervalSince1970: 1_796_551_200)

    private func limit(_ kind: LimitKind, _ used: Double, model: String? = nil, resets: TimeInterval? = 3600) -> LimitWindow {
        LimitWindow(kind: kind, model: model, name: "", used: used, resetsAt: resets.map { Self.now.addingTimeInterval($0) })
    }

    private func plan(_ windows: [LimitWindow], _ figures: [UsageFigure] = [], cap: Int) -> AgentCardPlan {
        AgentCardPlanner.plan(windows: windows, figures: figures, maxLines: cap, now: Self.now)
    }

    private func used(_ lines: [AgentCardLine]) -> [Double] {
        lines.compactMap { if case let .limit(window) = $0 { window.used } else { nil } }
    }

    private static let usage: [UsageFigure] = [
        .use(.today, UsageTotals(sessions: 4, tokens: 1_300_000, cost: 0.5)),
        .use(.last7Days, UsageTotals(sessions: 9, tokens: 4_000_000, cost: 1.2)),
        .use(.last30Days, UsageTotals(sessions: 30, tokens: 9_000_000, cost: 2.7)),
    ]

    @Test func everythingFitsAndKeepsItsOwnOrder() {
        let windows = [limit(.fiveHour, 0.1), limit(.weekly, 0.6), limit(.weekly, 0.05, model: "Fable")]
        let result = plan(windows, cap: 3)
        #expect(result.shown == windows.map(AgentCardLine.limit))
        #expect(result.hidden.isEmpty)
        #expect(result.lineCount == 3)
        #expect(result.hiddenCount == 0)
    }

    @Test func aSingleWindowIsOneLine() {
        let result = plan([limit(.fiveHour, 0.3)], cap: 3)
        #expect(result.shown.count == 1)
        #expect(result.lineCount == 1)
    }

    @Test func aToolWithNothingToReadHasNoLines() {
        let result = plan([], cap: 3)
        #expect(result.shown.isEmpty)
        #expect(result.hidden.isEmpty)
        #expect(result.lineCount == 0)
    }

    @Test func geminiWithFourWindowsAtACapOfThreeShowsTwoAndAMoreLine() {
        let windows = [
            limit(.fiveHour, 0.35, model: "Gemini Models"), limit(.weekly, 0.2, model: "Gemini Models"),
            limit(.fiveHour, 0.9, model: "Claude and GPT models"), limit(.weekly, 0.05, model: "Claude and GPT models"),
        ]
        let result = plan(windows, cap: 3)
        // The two under most pressure stay, in the order the tool lists them; the "more" line is the third.
        #expect(used(result.shown) == [0.35, 0.9])
        #expect(result.hiddenCount == 2)
        #expect(used(result.hidden) == [0.2, 0.05])
        #expect(result.lineCount == 3)
    }

    @Test func claudeWithFivePerModelWeekliesAtACapOfThree() {
        let windows = [
            limit(.fiveHour, 0.7), limit(.weekly, 0.58), limit(.weekly, 0.02, model: "Fable"),
            limit(.weekly, 0.40, model: "Sonnet"), limit(.weekly, 0.30, model: "Opus"),
        ]
        let result = plan(windows, cap: 3)
        #expect(used(result.shown) == [0.7, 0.58])
        #expect(used(result.hidden) == [0.40, 0.30, 0.02])
        #expect(result.hiddenCount == 3)
        #expect(result.lineCount == 3)
    }

    @Test func openCodeWithGoLimitsShowsLimitsBeforeUsageLines() {
        let windows = [limit(.fiveHour, 0.1), limit(.weekly, 0.5), limit(.monthly, 0.3)]
        // Room for all six: limits first, then the usage lines, as given.
        let all = plan(windows, Self.usage, cap: 6)
        #expect(all.shown.count == 6)
        #expect(all.hidden.isEmpty)
        if case .limit = all.shown[0], case .use(.today, _) = all.shown[3] {} else { Issue.record("limits come before usage lines") }
        // A cap of three keeps the two limits most used and hides the rest, usage lines last.
        let tight = plan(windows, Self.usage, cap: 3)
        #expect(used(tight.shown) == [0.5, 0.3])
        #expect(tight.hiddenCount == 4)
        if case .limit = tight.hidden[0] {} else { Issue.record("the hidden limit comes before the hidden usage lines") }
        // A cap of five keeps the three limits and the first usage line.
        let five = plan(windows, Self.usage, cap: 5)
        #expect(five.shown.count == 4)
        #expect(used(five.shown) == [0.1, 0.5, 0.3])
        #expect(five.hiddenCount == 2)
        #expect(five.lineCount == 5)
    }

    @Test func usageOnlyLinesKeepTheirOrderWhenTheyAreTrimmed() {
        let result = plan([], Self.usage, cap: 2)
        #expect(result.shown == [.use(.today, UsageTotals(sessions: 4, tokens: 1_300_000, cost: 0.5))])
        #expect(result.hiddenCount == 2)
    }

    @Test func quotasThatAreNotLimitedAreOneLine() {
        let result = plan([limit(.monthly, 0.1)], [.unlimited(.chat), .unlimited(.completions)], cap: 3)
        #expect(result.shown.count == 2)
        if case let .unlimited(quotas) = result.shown[1] { #expect(quotas == [.chat, .completions]) } else { Issue.record("expected one unlimited line") }
    }

    @Test func aWindowThatHasStartedOverRanksAsEmpty() {
        // 0.95 used, but its reset time has passed: it has started over, so it is not the most pressing.
        let stale = limit(.fiveHour, 0.95, resets: -60)
        let windows = [stale, limit(.weekly, 0.4), limit(.weekly, 0.3, model: "A"), limit(.weekly, 0.2, model: "B")]
        let result = plan(windows, cap: 3)
        #expect(used(result.shown) == [0.4, 0.3])
        #expect(result.hidden.contains { if case let .limit(window) = $0 { window.used == 0.95 } else { false } })
    }

    @Test func aCapOfOneKeepsOnlyTheMoreLine() {
        let result = plan([limit(.fiveHour, 0.2), limit(.weekly, 0.4)], cap: 1)
        #expect(result.shown.isEmpty)
        #expect(result.hiddenCount == 2)
        #expect(result.lineCount == 1)
    }

    @Test func theLinesNeverPassTheCap() {
        let windows = (0..<7).map { limit(.weekly, Double($0) / 10, model: "M\($0)") }
        for cap in 1...9 {
            #expect(plan(windows, Self.usage, cap: cap).lineCount <= cap)
        }
    }
}

@Suite struct AgentCardNamingTests {
    @Test func theContentOfACardIsItsWidthLessItsPadding() {
        // An island card (546 − 8) / 2 and a popover card (316 − 8) / 2.
        #expect(AgentTabBudget.contentWidth(cardWidth: 269) == 253)
        #expect(AgentTabBudget.contentWidth(cardWidth: 154) == 138)
        #expect(AgentTabBudget.contentWidth(cardWidth: 4) == 0)
    }

    @Test func aNarrowCardNamesCopilotWithoutGitHub() {
        #expect(AgentID.copilot.shortTitle == "Copilot")
        #expect(AgentID.copilot.title == "GitHub Copilot")
        #expect(AgentID.claudeCode.shortTitle == AgentID.claudeCode.title)
    }

    @Test func aGroupOfModelsLosesItsTrailingWord() {
        func window(_ model: String?) -> LimitWindow {
            LimitWindow(kind: .weekly, model: model, name: "", used: 0, resetsAt: nil)
        }
        #expect(window("Gemini Models").shortModel == "Gemini")
        #expect(window("Claude and GPT models").shortModel == "Claude and GPT")
        #expect(window("Fable").shortModel == "Fable")
        #expect(window("Models").shortModel == "Models")
        #expect(window("  ").shortModel == nil)
        #expect(window(nil).shortModel == nil)
    }
}
