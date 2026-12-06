import Foundation
import Testing
@testable import SysbarCore

@Suite struct ClaudeUsageParserTests {
    /// What `claude -p "/usage"` printed on a Max plan, trimmed to the lines the parser cares about
    /// and a few of the ones it must ignore.
    private static let sample = """
    You are currently using your subscription to power your Claude Code usage

    Current session: 70% used · resets Dec 6 at 4:40pm (Europe/Istanbul)
    Current week (all models): 58% used · resets Dec 10 at 1am (Europe/Istanbul)
    Current week (Fable): 2% used · resets Dec 10 at 1am (Europe/Istanbul)

    What's contributing to your usage?
    Approximate · sessions on this machine only · shares overlap

    Last 24h · 4506 requests · 29 sessions
      95%  Start fresh when you switch tasks · run /clear
    """

    /// 6 Dec 2026, 10:00 UTC: 13:00 in Istanbul.
    private static let now = Date(timeIntervalSince1970: 1_796_551_200)

    private func date(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso)! }

    @Test func theThreeLimitLinesAreRead() {
        let windows = ClaudeUsageParser.windows(from: Self.sample, now: Self.now)
        #expect(windows.map(\.kind) == [.fiveHour, .weekly, .weekly])
        #expect(windows.map(\.model) == [nil, nil, "Fable"])
        #expect(windows.map(\.used) == [0.70, 0.58, 0.02])
    }

    @Test func aResetTimeIsReadInTheZoneTheToolNames() {
        let windows = ClaudeUsageParser.windows(from: Self.sample, now: Self.now)
        // 4:40 pm in Istanbul (UTC+3) is 13:40 UTC; 1 am on the 10th is 22:00 UTC on the 9th.
        #expect(windows[0].resetsAt == date("2026-12-06T13:40:00Z"))
        #expect(windows[1].resetsAt == date("2026-12-09T22:00:00Z"))
    }

    @Test func aDateInTheNewYearIsNextYears() {
        let late = date("2026-12-30T10:00:00Z")
        let windows = ClaudeUsageParser.windows(
            from: "Current week (all models): 10% used · resets Jan 2 at 9am (UTC)", now: late
        )
        #expect(windows.first?.resetsAt == date("2027-01-02T09:00:00Z"))
    }

    @Test func aTimeWithoutADateIsTheNextTimeItComesRound() {
        let evening = date("2026-12-06T20:00:00Z")
        let windows = ClaudeUsageParser.windows(from: "Current session: 5% used · resets 4:40pm (UTC)", now: evening)
        #expect(windows.first?.resetsAt == date("2026-12-07T16:40:00Z"))
    }

    @Test func aLimitWithoutAResetTimeStillCounts() {
        let windows = ClaudeUsageParser.windows(from: "Current session: 12% used", now: Self.now)
        #expect(windows.count == 1)
        #expect(windows[0].resetsAt == nil)
        #expect(windows[0].used == 0.12)
    }

    @Test func limitTypesFollowTheNames() {
        let text = """
        Daily limit: 40% used · resets Dec 7 at 12am (UTC)
        Current month: 5.5% used · resets Jan 1 at 12am (UTC)
        5-hour window: 20% used
        Something else: 1% used
        """
        let windows = ClaudeUsageParser.windows(from: text, now: Self.now)
        #expect(windows.map(\.kind) == [.daily, .monthly, .fiveHour, .other])
        #expect(windows[1].used == 0.055)
    }

    @Test func aModelNameInBracketsMakesAPerModelLimitExceptAllModels() {
        let text = """
        Current week (all models): 58% used
        Current week (Opus): 71% used
        """
        let windows = ClaudeUsageParser.windows(from: text, now: Self.now)
        #expect(windows.map(\.model) == [nil, "Opus"])
    }

    @Test func anUnknownZoneFallsBackToThisMacs() {
        let windows = ClaudeUsageParser.windows(
            from: "Current session: 5% used · resets Dec 6 at 4:40pm (Mars/Olympus)", now: Self.now
        )
        #expect(windows.first?.resetsAt != nil)
    }

    @Test func textWithoutLimitsGivesNone() {
        #expect(ClaudeUsageParser.windows(from: "", now: Self.now).isEmpty)
        #expect(ClaudeUsageParser.windows(from: "You are using an API key.\nLast 24h · 3 requests", now: Self.now).isEmpty)
        #expect(ClaudeUsageParser.windows(from: "Current session: lots used", now: Self.now).isEmpty)
    }

    @Test func percentagesOverOneHundredAreKept() {
        let windows = ClaudeUsageParser.windows(from: "Current session: 104% used", now: Self.now)
        #expect(windows.first?.used == 1.04)
    }
}
