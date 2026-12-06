import Foundation
import Testing
@testable import SysbarCore

@Suite struct OpenCodeUsageTests {
    private static let now = Date(timeIntervalSince1970: 1_796_566_740)

    private func date(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso)! }

    // MARK: opencode stats

    /// What `opencode stats --json --all` printed on this Mac, trimmed to the fields the reader looks at.
    private static let statsJSON = #"""
    {"range":{"from":1792765436517,"to":1796566737292},"sessions":132,"subagents":0,"prompts":258,"steps":2669,"tokens":{"input":12986021,"output":947272,"reasoning":1581066,"cache":{"read":630203233,"write":931743}},"cost":2.747932845000001,"activeDays":11,"activity":[{"date":"2026-10-23","steps":95}],"models":[{"model":{"id":"deepseek-v4.1-flash","providerID":"opencode-go"},"steps":2288}]}
    """#

    /// A week with nothing in it, as it was on this Mac.
    private static let emptyJSON = #"""
    {"range":{"from":1795986000000,"to":1796566726266},"sessions":0,"subagents":0,"prompts":0,"steps":0,"tokens":{"input":0,"output":0,"reasoning":0,"cache":{"read":0,"write":0}},"cost":0,"activeDays":0,"activity":[],"models":[]}
    """#

    @Test func theUseIsSessionsTokensAndCost() throws {
        let totals = try #require(OpenCodeStats.totals(from: Self.statsJSON))
        #expect(totals.sessions == 132)
        // Input, output and reasoning; what was read from or written to the cache is not counted again.
        #expect(totals.tokens == 12_986_021 + 947_272 + 1_581_066)
        #expect(abs(totals.cost - 2.7479) < 0.0001)
        #expect(!totals.isEmpty)
    }

    @Test func aPeriodWithNoUseIsEmptyNotMissing() throws {
        let totals = try #require(OpenCodeStats.totals(from: Self.emptyJSON))
        #expect(totals.sessions == 0)
        #expect(totals.tokens == 0)
        #expect(totals.cost == 0)
        #expect(totals.isEmpty)
    }

    @Test func statsThatAreNotReadableAreNothing() {
        #expect(OpenCodeStats.totals(from: "") == nil)
        #expect(OpenCodeStats.totals(from: "Error: no database") == nil)
        #expect(OpenCodeStats.totals(from: #"{"sessions":3}"#) == nil)
        #expect(OpenCodeStats.totals(from: #"{"tokens":{"input":1,"output":2},"cost":0}"#) == nil)
        #expect(OpenCodeStats.totals(from: #"{"sessions":"many","tokens":{"input":1,"output":2,"reasoning":0},"cost":0}"#) == nil)
    }

    @Test func missingCostOrReasoningCountsAsZero() throws {
        let totals = try #require(OpenCodeStats.totals(from: #"{"sessions":2,"tokens":{"input":10,"output":5}}"#))
        #expect(totals.tokens == 15)
        #expect(totals.cost == 0)
    }

    @Test func theTextAroundTheJSONIsIgnored() throws {
        let totals = try #require(OpenCodeStats.totals(from: "update available\n" + Self.statsJSON))
        #expect(totals.sessions == 132)
    }

    // MARK: Go usage

    private func body(_ json: String) -> Data { Data(json.utf8) }

    private static let goOK = #"""
    {"rolling":{"status":"ok","percent":12,"resetsAt":"2026-12-06T18:30:00.000Z"},"weekly":{"status":"ok","percent":34.5,"resetsAt":"2026-12-07T00:00:00Z"},"monthly":{"status":"ok","percent":8,"resetsAt":"2027-01-01T00:00:00Z"}}
    """#

    private func windows(_ result: OpenCodeGoUsage.Result) -> [LimitWindow]? {
        if case let .windows(windows) = result { return windows }
        return nil
    }

    @Test func theThreeMetersAreFiveHoursWeeklyAndMonthly() throws {
        let windows = try #require(windows(OpenCodeGoUsage.result(status: 200, body: body(Self.goOK), now: Self.now)))
        #expect(windows.map(\.kind) == [.fiveHour, .weekly, .monthly])
        #expect(windows.map(\.used) == [0.12, 0.345, 0.08])
        #expect(windows[0].resetsAt == date("2026-12-06T18:30:00Z"))
        #expect(windows[1].resetsAt == date("2026-12-07T00:00:00Z"))
        #expect(windows[0].minutes == 300)
        #expect(windows[1].minutes == 10080)
    }

    @Test func aRateLimitedMeterIsFull() throws {
        let json = #"{"rolling":{"status":"rate-limited","percent":93,"resetsAt":"2026-12-06T18:30:00Z"},"weekly":{"status":"ok","percent":40}}"#
        let windows = try #require(windows(OpenCodeGoUsage.result(status: 200, body: body(json), now: Self.now)))
        #expect(windows.map(\.used) == [1, 0.4])
        #expect(windows[1].resetsAt == nil)
    }

    @Test func aMeterWithoutAPercentIsLeftOut() throws {
        let json = #"{"rolling":{"status":"ok"},"weekly":{"status":"ok","percent":"lots"},"monthly":{"status":"ok","percent":8,"resetsAt":"2027-01-01T00:00:00Z"}}"#
        let windows = try #require(windows(OpenCodeGoUsage.result(status: 200, body: body(json), now: Self.now)))
        #expect(windows.map(\.kind) == [.monthly])
    }

    @Test func aPercentOutsideZeroToOneHundredIsKeptInRange() throws {
        let json = #"{"rolling":{"status":"ok","percent":-5},"weekly":{"status":"ok","percent":140}}"#
        let windows = try #require(windows(OpenCodeGoUsage.result(status: 200, body: body(json), now: Self.now)))
        #expect(windows.map(\.used) == [0, 1])
    }

    @Test func metersNestedUnderUsageAreFoundToo() throws {
        let json = #"{"usage":{"rolling":{"status":"ok","percent":20}}}"#
        let windows = try #require(windows(OpenCodeGoUsage.result(status: 200, body: body(json), now: Self.now)))
        #expect(windows.map(\.kind) == [.fiveHour])
    }

    @Test func aBodyWithNoMetersIsUnreadable() {
        for json in ["", "not json", "{}", #"{"rolling":"x"}"#, #"{"rolling":{"status":"ok"}}"#, "[1,2,3]"] {
            #expect(OpenCodeGoUsage.result(status: 200, body: body(json), now: Self.now) == .unreadable, "\(json)")
        }
    }

    @Test func theStatusSaysWhyThereAreNoLimits() {
        #expect(OpenCodeGoUsage.result(status: 401, body: body(#"{"error":"invalid key"}"#), now: Self.now) == .unauthorized)
        #expect(OpenCodeGoUsage.result(status: 403, body: body(#"{"type":"EntitlementError"}"#), now: Self.now) == .notCovered)
        #expect(OpenCodeGoUsage.result(status: 500, body: body(Self.goOK), now: Self.now) == .unreadable)
        #expect(OpenCodeGoUsage.result(status: 429, body: body(Self.goOK), now: Self.now) == .unreadable)
        #expect(OpenCodeGoUsage.result(status: 302, body: body(Self.goOK), now: Self.now) == .unreadable)
    }

    // MARK: The key

    @Test func onlyTheGoKeyIsTakenFromTheAuthFile() {
        let file = #"{"anthropic":{"type":"oauth","access":"other-secret","refresh":"other-refresh"},"opencode-go":{"type":"api","key":"test-key-123"},"openai":{"type":"api","key":"another-secret"}}"#
        #expect(OpenCodeAuth.goKey(in: Data(file.utf8)) == "test-key-123")
    }

    @Test func noUsableGoKeyIsNoKey() {
        let files = [
            "",
            "not json",
            "[]",
            #"{"openai":{"type":"api","key":"x"}}"#,
            #"{"opencode-go":{"type":"oauth","key":"x"}}"#,
            #"{"opencode-go":{"type":"api","key":""}}"#,
            #"{"opencode-go":{"type":"api","key":"   "}}"#,
            #"{"opencode-go":{"type":"api"}}"#,
            #"{"opencode-go":"x"}"#,
            #"{"opencode-go":{"type":"api","key":42}}"#,
        ]
        for file in files { #expect(OpenCodeAuth.goKey(in: Data(file.utf8)) == nil, "\(file)") }
    }

    @Test func theKeyIsNotKeptInWhatIsPrinted() {
        // The key never appears in a description, so a log line cannot carry it by accident.
        let result = OpenCodeGoUsage.result(status: 401, body: body(#"{"error":"bad test-key-123"}"#), now: Self.now)
        #expect(!"\(result)".contains("test-key-123"))
    }
}

@Suite struct OpenCodeGoClientTests {
    private static let now = Date(timeIntervalSince1970: 1_796_566_740)

    /// A session that answers with what it was told and remembers what it was asked.
    private final class Stub: AgentHTTPSession, @unchecked Sendable {
        var requests: [URLRequest] = []
        let status: Int
        let body: String
        let failure: (any Error)?

        init(status: Int = 200, body: String = "", failure: (any Error)? = nil) {
            self.status = status
            self.body = body
            self.failure = failure
        }

        func fetch(_ request: URLRequest) async throws -> (Data, URLResponse) {
            requests.append(request)
            if let failure { throw failure }
            let url = request.url ?? URL(string: "https://invalid")!
            return (Data(body.utf8), HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!)
        }
    }

    @Test func theRequestAsksOnlyOpenCodeForTheUsageWithTheKey() {
        let request = OpenCodeGoClient.request(key: "test-key-123")
        #expect(request.url?.absoluteString == "https://opencode.ai/inference/go/v1/usage")
        #expect(request.url?.scheme == "https")
        #expect(request.httpMethod == "GET")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer test-key-123")
        #expect(request.timeoutInterval == 20)
        #expect(request.cachePolicy == .reloadIgnoringLocalCacheData)
        #expect(request.httpShouldHandleCookies == false)
    }

    @Test func aGoodAnswerGivesTheLimits() async {
        let stub = Stub(body: #"{"rolling":{"status":"ok","percent":10,"resetsAt":"2026-12-06T18:30:00Z"}}"#)
        let result = await OpenCodeGoClient.read(key: "test-key-123", session: stub, now: Self.now)
        guard case let .windows(windows) = result else { Issue.record("expected windows, got \(result)"); return }
        #expect(windows.map(\.kind) == [.fiveHour])
        #expect(stub.requests.count == 1)
        #expect(stub.requests.first?.url?.host == "opencode.ai")
    }

    @Test func aRejectedKeyIsSaidSo() async {
        #expect(await OpenCodeGoClient.read(key: "k", session: Stub(status: 401), now: Self.now) == .unauthorized)
        #expect(await OpenCodeGoClient.read(key: "k", session: Stub(status: 403), now: Self.now) == .notCovered)
    }

    @Test func aFailedConnectionIsUnreadableNotACrash() async {
        let result = await OpenCodeGoClient.read(key: "k", session: Stub(failure: URLError(.notConnectedToInternet)), now: Self.now)
        #expect(result == .unreadable)
    }

    @Test func aNonHTTPResponseIsUnreadable() async {
        final class Odd: AgentHTTPSession, @unchecked Sendable {
            func fetch(_ request: URLRequest) async throws -> (Data, URLResponse) {
                (Data(), URLResponse(url: request.url!, mimeType: nil, expectedContentLength: 0, textEncodingName: nil))
            }
        }
        #expect(await OpenCodeGoClient.read(key: "k", session: Odd(), now: Self.now) == .unreadable)
    }

    @Test func aRedirectIsRefusedSoTheKeyGoesNowhereElse() {
        let delegate = OpenCodeGoClient.RefusesRedirects()
        let url = URL(string: "https://opencode.ai/inference/go/v1/usage")!
        let task = URLSession.shared.dataTask(with: url)
        let response = HTTPURLResponse(url: url, statusCode: 302, httpVersion: nil, headerFields: ["Location": "https://example.com/"])!
        final class Answer: @unchecked Sendable {
            var asked = false
            var followed: URLRequest?
        }
        let answer = Answer()
        delegate.urlSession(URLSession.shared, task: task, willPerformHTTPRedirection: response, newRequest: URLRequest(url: URL(string: "https://example.com/")!)) { request in
            answer.asked = true
            answer.followed = request
        }
        #expect(answer.asked)
        #expect(answer.followed == nil)
    }
}
