import Foundation
import Testing
@testable import SysbarCore

@Suite struct AntigravityUsageParserTests {
    /// 6 Dec 2026, 14:19 UTC.
    private static let now = Date(timeIntervalSince1970: 1_796_566_740)

    private func date(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso)! }

    /// What `agy usage --json` printed on this Mac: two groups of models, each with a weekly and a
    /// five-hour limit, none of them started.
    private static let untouchedJSON = #"""
    {"conversation_id":"","status":"SUCCESS","response":"Gemini Models\tWeekly Limit Remaining\t100%\t2026-12-13T14:19:39Z\n","duration_seconds":0,"num_turns":0,"command":{"name":"usage","data":{"description":"Within each group, models share a weekly limit and a 5-hour limit.","groups":[{"name":"Gemini Models","description":"Models within this group: Gemini 4 Neon","buckets":[{"id":"gemini-weekly","name":"Weekly Limit Remaining","window":"weekly","remaining_fraction":1,"reset_time":"2026-12-13T14:19:39Z"},{"id":"gemini-5h","name":"Five Hour Limit Remaining","window":"5h","remaining_fraction":1,"reset_time":"2026-12-06T19:19:39Z"}]},{"name":"Claude and GPT models","description":"Models within this group: Claude Opus 5.5","buckets":[{"id":"3p-weekly","name":"Weekly Limit Remaining","window":"weekly","remaining_fraction":1,"reset_time":"1970-01-01T00:00:00Z"},{"id":"3p-5h","name":"Five Hour Limit Remaining","window":"5h","remaining_fraction":1,"reset_time":"1970-01-01T00:00:00Z"}]}]}}}
    """#

    /// The same, with some of it used.
    private static let usedJSON = #"""
    {"status":"SUCCESS","command":{"name":"usage","data":{"groups":[{"name":"Gemini Models","buckets":[{"name":"Weekly Limit Remaining","window":"weekly","remaining_fraction":0.8,"reset_time":"2026-12-12T09:00:00Z"},{"name":"Five Hour Limit Remaining","window":"5h","remaining_fraction":0.35,"reset_time":"2026-12-06T16:30:00Z"}]}]}}}
    """#

    /// What `agy -p "/usage"` prints: a line for each limit, in tab-separated fields.
    private static let tabText = [
        "Gemini Models\tWeekly Limit Remaining\t70%\t2026-12-13T14:19:39Z",
        "Gemini Models\tFive Hour Limit Remaining\t100%\t2026-12-06T19:19:39Z",
        "Claude and GPT models\tWeekly Limit Remaining\t100%\t1970-01-01T00:00:00Z",
        "Claude and GPT models\tFive Hour Limit Remaining\t25%\t2026-12-06T17:00:00Z",
    ].joined(separator: "\n")

    // MARK: The JSON

    @Test func theBucketsBecomeWindowsInTheirGroupsFiveHoursFirst() {
        let windows = AntigravityUsageParser.windows(from: Self.untouchedJSON, now: Self.now)
        #expect(windows.map(\.kind) == [.fiveHour, .weekly, .fiveHour, .weekly])
        #expect(windows.map(\.model) == ["Gemini Models", "Gemini Models", "Claude and GPT models", "Claude and GPT models"])
        #expect(windows.allSatisfy { $0.used == 0 })
    }

    @Test func whatIsLeftIsTurnedIntoWhatIsUsed() {
        let windows = AntigravityUsageParser.windows(from: Self.usedJSON, now: Self.now)
        #expect(windows.count == 2)
        #expect(windows[0].kind == .fiveHour)
        #expect(abs(windows[0].used - 0.65) < 0.0001)
        #expect(windows[1].kind == .weekly)
        #expect(abs(windows[1].used - 0.2) < 0.0001)
    }

    @Test func aResetTimeIsKeptForALimitThatIsBeingUsed() {
        let windows = AntigravityUsageParser.windows(from: Self.usedJSON, now: Self.now)
        #expect(windows[0].resetsAt == date("2026-12-06T16:30:00Z"))
        #expect(windows[1].resetsAt == date("2026-12-12T09:00:00Z"))
    }

    @Test func aLimitNobodyStartedHasNoResetTimeToShow() {
        // The tool reports "now plus the window" for a limit that has not begun, which moves on every
        // read; and 1970 means it gives no time at all.
        let windows = AntigravityUsageParser.windows(from: Self.untouchedJSON, now: Self.now)
        #expect(windows.allSatisfy { $0.resetsAt == nil })
    }

    @Test func aReset1970IsNoResetEvenForAUsedLimit() {
        let json = #"{"command":{"data":{"groups":[{"name":"G","buckets":[{"name":"Weekly Limit Remaining","window":"weekly","remaining_fraction":0.5,"reset_time":"1970-01-01T00:00:00Z"}]}]}}}"#
        let windows = AntigravityUsageParser.windows(from: json, now: Self.now)
        #expect(windows.count == 1)
        #expect(windows[0].used == 0.5)
        #expect(windows[0].resetsAt == nil)
    }

    @Test func theWindowNameIsReadWhateverTheToolCallsIt() {
        let json = #"{"command":{"data":{"groups":[{"name":"G","buckets":[{"name":"Daily Limit Remaining","window":"daily","remaining_fraction":0.9,"reset_time":"2026-12-07T00:00:00Z"},{"name":"Monthly Limit Remaining","window":"monthly","remaining_fraction":0.6,"reset_time":"2027-01-01T00:00:00Z"},{"name":"Odd Limit Remaining","window":"fortnightly","remaining_fraction":0.4,"reset_time":"2026-12-20T00:00:00Z"}]}]}}}"#
        let windows = AntigravityUsageParser.windows(from: json, now: Self.now)
        #expect(windows.map(\.kind) == [.daily, .monthly, .other])
    }

    @Test func aFractionOutsideZeroToOneIsKeptInRange() {
        let json = #"{"command":{"data":{"groups":[{"name":"G","buckets":[{"name":"Weekly Limit Remaining","window":"weekly","remaining_fraction":-0.2,"reset_time":"2026-12-12T09:00:00Z"},{"name":"Five Hour Limit Remaining","window":"5h","remaining_fraction":1.7,"reset_time":"2026-12-06T16:30:00Z"}]}]}}}"#
        let windows = AntigravityUsageParser.windows(from: json, now: Self.now)
        #expect(windows.map(\.used) == [0, 1])
    }

    @Test func jsonWithoutGroupsFallsBackToItsResponseText() {
        let json = #"{"status":"SUCCESS","response":"Gemini Models\tFive Hour Limit Remaining\t40%\t2026-12-06T16:30:00Z\n"}"#
        let windows = AntigravityUsageParser.windows(from: json, now: Self.now)
        #expect(windows.count == 1)
        #expect(abs(windows[0].used - 0.6) < 0.0001)
        #expect(windows[0].model == "Gemini Models")
    }

    // MARK: The tab text

    @Test func tabSeparatedLinesAreReadToo() {
        let windows = AntigravityUsageParser.windows(from: Self.tabText, now: Self.now)
        #expect(windows.map(\.kind) == [.fiveHour, .weekly, .fiveHour, .weekly])
        #expect(windows.map(\.model) == ["Gemini Models", "Gemini Models", "Claude and GPT models", "Claude and GPT models"])
        #expect(windows.map(\.used) == [0, 0.3, 0.75, 0])
    }

    @Test func tabTextKeepsTheResetOfAUsedLimitOnly() {
        let windows = AntigravityUsageParser.windows(from: Self.tabText, now: Self.now)
        #expect(windows[0].resetsAt == nil)
        #expect(windows[1].resetsAt == date("2026-12-13T14:19:39Z"))
        #expect(windows[2].resetsAt == date("2026-12-06T17:00:00Z"))
        #expect(windows[3].resetsAt == nil)
    }

    @Test func aLimitNamedUsedIsNotTurnedAround() {
        let text = "Gemini Models\tWeekly Limit Used\t30%\t2026-12-13T14:19:39Z"
        let windows = AntigravityUsageParser.windows(from: text, now: Self.now)
        #expect(windows.count == 1)
        #expect(abs(windows[0].used - 0.3) < 0.0001)
    }

    @Test func linesThatAreNotLimitsAreLeftOut() {
        let text = [
            "Fetching usage…",
            "Gemini Models\tWeekly Limit Remaining\tabout half\t2026-12-13T14:19:39Z",
            "Gemini Models\tWeekly Limit Remaining",
            "Gemini Models\tSome Other Thing\t50%\t2026-12-13T14:19:39Z",
            "Gemini Models\tFive Hour Limit Remaining\t40%\tnot a date",
            "",
        ].joined(separator: "\n")
        let windows = AntigravityUsageParser.windows(from: text, now: Self.now)
        // Only the last one is a limit: its reset time is unreadable, so it has none, but it counts.
        #expect(windows.count == 1)
        #expect(windows[0].kind == .fiveHour)
        #expect(windows[0].resetsAt == nil)
        #expect(abs(windows[0].used - 0.6) < 0.0001)
    }

    @Test func nothingReadableGivesNoWindows() {
        #expect(AntigravityUsageParser.windows(from: "", now: Self.now).isEmpty)
        #expect(AntigravityUsageParser.windows(from: "Error: not signed in", now: Self.now).isEmpty)
        #expect(AntigravityUsageParser.windows(from: "{not json", now: Self.now).isEmpty)
        #expect(AntigravityUsageParser.windows(from: #"{"command":{"data":{"groups":"oops"}}}"#, now: Self.now).isEmpty)
    }

    // MARK: Older versions

    @Test func anOlderVersionSaysItDoesNotKnowTheSubcommand() {
        let old = "Error: unexpected argument \"usage\".\nPrompts are read only from -p/--print, -i/--prompt-interactive, or stdin, so this argument would have been ignored."
        #expect(AntigravityUsageParser.isUnknownSubcommand(old))
        #expect(!AntigravityUsageParser.isUnknownSubcommand(Self.untouchedJSON))
        #expect(!AntigravityUsageParser.isUnknownSubcommand("Error: not signed in"))
    }
}
