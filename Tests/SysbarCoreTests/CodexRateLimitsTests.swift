import Foundation
import Testing
@testable import SysbarCore

/// The lines are shaped as Codex writes them (codex-rs: a rollout line is `{timestamp, type, payload}`,
/// and a `token_count` event carries `rate_limits` with a `primary` and a `secondary` window of
/// `used_percent`, `window_minutes` and `resets_at`, in seconds). No Codex install was available to
/// check them against, so these are fixtures from its public source, not a recording.
@Suite struct CodexRateLimitsTests {
    private static let now = Date(timeIntervalSince1970: 1_796_551_200)

    private func tokenCount(primary: String, secondary: String, id: String = "null", name: String = "null") -> String {
        """
        {"timestamp":"2026-12-06T09:59:00.000Z","type":"event_msg","payload":{"type":"token_count","info":null,\
        "rate_limits":{"limit_id":\(id),"limit_name":\(name),"primary":\(primary),"secondary":\(secondary),\
        "credits":null,"plan_type":"plus"}}}
        """
    }

    private let fiveHour = #"{"used_percent":23.5,"window_minutes":300,"resets_at":1796562000}"#
    private let weekly = #"{"used_percent":8.0,"window_minutes":10080,"resets_at":1797000000}"#

    @Test func theNewestEventsLimitsAreRead() {
        let older = tokenCount(primary: #"{"used_percent":1.0,"window_minutes":300,"resets_at":1796000000}"#, secondary: weekly)
        let newest = tokenCount(primary: fiveHour, secondary: weekly)
        let windows = CodexRateLimits.windows(inTail: older + "\n" + newest + "\n", now: Self.now)
        #expect(windows.map(\.kind) == [.fiveHour, .weekly])
        #expect(windows.map(\.used) == [0.235, 0.08])
        #expect(windows[0].resetsAt == Date(timeIntervalSince1970: 1_796_562_000))
        #expect(windows.allSatisfy { $0.model == nil })
    }

    @Test func windowLengthsDecideTheType() {
        #expect(CodexRateLimits.kind(forMinutes: 300) == .fiveHour)
        #expect(CodexRateLimits.kind(forMinutes: 1440) == .daily)
        #expect(CodexRateLimits.kind(forMinutes: 10080) == .weekly)
        #expect(CodexRateLimits.kind(forMinutes: 43200) == .monthly)
        #expect(CodexRateLimits.kind(forMinutes: 45) == .other)
        #expect(CodexRateLimits.kind(forMinutes: nil) == .other)
    }

    @Test func aWindowWithOnlyAPrimaryIsFine() {
        let line = tokenCount(primary: fiveHour, secondary: "null")
        let windows = CodexRateLimits.windows(inTail: line, now: Self.now)
        #expect(windows.map(\.kind) == [.fiveHour])
    }

    @Test func eventsWithoutLimitsAreSkippedForAnEarlierOne() {
        let withLimits = tokenCount(primary: fiveHour, secondary: weekly)
        let without = #"{"timestamp":"2026-12-06T09:59:30.000Z","type":"event_msg","payload":{"type":"token_count","info":null,"rate_limits":null}}"#
        let other = #"{"timestamp":"2026-12-06T09:59:40.000Z","type":"response_item","payload":{"type":"message"}}"#
        let windows = CodexRateLimits.windows(inTail: [withLimits, without, other].joined(separator: "\n"), now: Self.now)
        #expect(windows.count == 2)
    }

    @Test func aCutOffFirstLineIsIgnored() {
        let cut = #"ssage":"x"}}"# + "\n" + tokenCount(primary: fiveHour, secondary: weekly)
        #expect(CodexRateLimits.windows(inTail: cut, now: Self.now).count == 2)
    }

    @Test func eachNamedLimitKeepsItsLatestWindows() {
        let base = tokenCount(primary: fiveHour, secondary: weekly, id: "\"codex\"")
        let model = tokenCount(primary: #"{"used_percent":40,"window_minutes":300,"resets_at":1796562000}"#,
                               secondary: weekly, id: "\"codex_bengalfox\"", name: "\"GPT-5.3-Codex-Spark\"")
        let windows = CodexRateLimits.windows(inTail: base + "\n" + model, now: Self.now)
        #expect(windows.count == 4)
        #expect(Set(windows.compactMap(\.model)) == ["GPT-5.3-Codex-Spark"])
        #expect(windows.filter { $0.model == nil }.count == 2)
    }

    @Test func garbageGivesNoWindows() {
        #expect(CodexRateLimits.windows(inTail: "", now: Self.now).isEmpty)
        #expect(CodexRateLimits.windows(inTail: "not json\n{}\n[]", now: Self.now).isEmpty)
        let noPercent = tokenCount(primary: #"{"window_minutes":300}"#, secondary: "null")
        #expect(CodexRateLimits.windows(inTail: noPercent, now: Self.now).isEmpty)
    }

    @Test func theNewestRolloutIsFoundByItsDatedFolders() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("codex-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        func make(_ path: String) throws {
            let url = root.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("x".utf8).write(to: url)
        }
        try make("2026/11/30/rollout-2026-11-30T10-00-00-aaa.jsonl")
        try make("2026/12/05/rollout-2026-12-05T10-00-00-bbb.jsonl")
        try make("2026/12/05/rollout-2026-12-05T18-00-00-ccc.jsonl")
        try make("2026/12/05/notes.txt")
        let newest = CodexRateLimits.newestRollouts(in: root, limit: 2)
        #expect(newest.map(\.lastPathComponent) == ["rollout-2026-12-05T18-00-00-ccc.jsonl", "rollout-2026-12-05T10-00-00-bbb.jsonl"])
        #expect(CodexRateLimits.newestRollouts(in: root.appendingPathComponent("nothing"), limit: 2).isEmpty)
    }

    @Test func onlyTheTailOfAFileIsRead() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("tail-\(UUID().uuidString).jsonl")
        defer { try? FileManager.default.removeItem(at: url) }
        let filler = String(repeating: "a", count: 5_000) + "\n"
        try (filler + "LAST\n").write(to: url, atomically: true, encoding: .utf8)
        let tail = CodexRateLimits.tail(of: url, bytes: 100)
        #expect(tail?.hasSuffix("LAST\n") == true)
        #expect((tail?.utf8.count ?? .max) <= 100)
    }
}
