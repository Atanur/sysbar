import Foundation
import Testing
@testable import SysbarCore

@Suite struct CopilotQuotaTests {
    private static let now = Date(timeIntervalSince1970: 1_796_566_740)

    private func date(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso)! }

    /// What `gh api copilot_internal/user` returned on a plan with 200 premium requests a month and
    /// unlimited chat and completions, trimmed to the fields the reader looks at.
    private static func snapshots(premium: String = #"{"unlimited":false,"entitlement":200,"remaining":200,"quota_remaining":200.0,"percent_remaining":100.0,"overage_permitted":false,"overage_count":0}"#) -> String {
        #"""
        {"copilot_plan":"individual","access_type_sku":"free_educational_quota","quota_reset_date":"2027-01-01","quota_snapshots":{"chat":{"unlimited":true,"entitlement":0,"remaining":0,"percent_remaining":100.0},"completions":{"unlimited":true,"entitlement":0,"remaining":0,"percent_remaining":100.0},"premium_interactions":\#(premium)}}
        """#
    }

    private func quota(_ reading: CopilotQuota.Reading) -> (windows: [LimitWindow], figures: [UsageFigure])? {
        if case let .quota(windows, figures) = reading { return (windows, figures) }
        return nil
    }

    // MARK: A plan with a limit

    @Test func premiumRequestsAreAMonthlyWindowAndUnlimitedOnesAreSaidSo() throws {
        let result = try #require(quota(CopilotQuota.reading(status: 0, output: Self.snapshots(), now: Self.now)))
        #expect(result.windows.count == 1)
        let premium = result.windows[0]
        #expect(premium.kind == .monthly)
        #expect(premium.used == 0)
        #expect(premium.amount == LimitAmount(used: 0, total: 200, unit: .premiumRequests))
        #expect(premium.resetsAt == date("2027-01-01T00:00:00Z"))
        #expect(result.figures == [.unlimited(.chat), .unlimited(.completions)])
    }

    @Test func whatIsUsedIsTheEntitlementLessWhatRemains() throws {
        let json = Self.snapshots(premium: #"{"unlimited":false,"entitlement":300,"remaining":120,"percent_remaining":40.0,"overage_count":0}"#)
        let premium = try #require(quota(CopilotQuota.reading(status: 0, output: json, now: Self.now))?.windows.first)
        #expect(premium.amount == LimitAmount(used: 180, total: 300, unit: .premiumRequests))
        #expect(abs(premium.used - 0.6) < 0.0001)
    }

    @Test func requestsPastTheEntitlementCountAsOverage() throws {
        let json = Self.snapshots(premium: #"{"unlimited":false,"entitlement":300,"remaining":0,"percent_remaining":0.0,"overage_permitted":true,"overage_count":25}"#)
        let premium = try #require(quota(CopilotQuota.reading(status: 0, output: json, now: Self.now))?.windows.first)
        #expect(premium.amount == LimitAmount(used: 325, total: 300, unit: .premiumRequests))
        #expect(premium.used > 1)
    }

    @Test func thePercentLeftIsUsedWhenTheCountsAreMissing() throws {
        let json = Self.snapshots(premium: #"{"unlimited":false,"entitlement":200,"percent_remaining":75.0}"#)
        let premium = try #require(quota(CopilotQuota.reading(status: 0, output: json, now: Self.now))?.windows.first)
        #expect(abs(premium.used - 0.25) < 0.0001)
        #expect(premium.amount == LimitAmount(used: 50, total: 200, unit: .premiumRequests))
    }

    @Test func aFreePlanHasLimitedChatAndCompletionsToo() throws {
        let json = #"""
        {"copilot_plan":"free","quota_reset_date":"2027-01-01","quota_snapshots":{"chat":{"unlimited":false,"entitlement":50,"remaining":20,"percent_remaining":40.0},"completions":{"unlimited":false,"entitlement":2000,"remaining":1500,"percent_remaining":75.0},"premium_interactions":{"unlimited":false,"entitlement":50,"remaining":50,"percent_remaining":100.0}}}
        """#
        let result = try #require(quota(CopilotQuota.reading(status: 0, output: json, now: Self.now)))
        let units = result.windows.compactMap { $0.amount?.unit }
        #expect(Set(units) == [.chatMessages, .completions, .premiumRequests])
        #expect(result.windows.allSatisfy { $0.kind == .monthly })
        // Each is its own window, so the ids differ.
        #expect(Set(result.windows.map(\.id)).count == 3)
        #expect(result.figures.isEmpty)
    }

    @Test func theResetCanBeAFullTimeToo() throws {
        let json = Self.snapshots().replacingOccurrences(of: #""quota_reset_date":"2027-01-01""#, with: #""quota_reset_date_utc":"2027-01-01T00:00:00.000Z""#)
        let premium = try #require(quota(CopilotQuota.reading(status: 0, output: json, now: Self.now))?.windows.first)
        #expect(premium.resetsAt == date("2027-01-01T00:00:00Z"))
    }

    @Test func aMissingResetIsNoResetNotAFailure() throws {
        let json = Self.snapshots().replacingOccurrences(of: #""quota_reset_date":"2027-01-01","#, with: "")
        let premium = try #require(quota(CopilotQuota.reading(status: 0, output: json, now: Self.now))?.windows.first)
        #expect(premium.resetsAt == nil)
    }

    @Test func jsonWithTextAroundItIsStillFound() throws {
        // The command's own notes and errors are read together with what it prints.
        let output = "note: using stored credentials\n" + Self.snapshots() + "\n"
        #expect(quota(CopilotQuota.reading(status: 0, output: output, now: Self.now))?.windows.count == 1)
    }

    // MARK: Not a Copilot account, not signed in

    @Test func anAccountWithoutCopilotIsSaidSo() {
        #expect(CopilotQuota.reading(status: 1, output: "{\"message\":\"Not Found\",\"status\":\"404\"}\ngh: Not Found (HTTP 404)", now: Self.now) == .noCopilot)
        #expect(CopilotQuota.reading(status: 0, output: #"{"copilot_plan":"none","quota_snapshots":{}}"#, now: Self.now) == .noCopilot)
    }

    @Test func notBeingSignedInToGHIsSaidSo() {
        let signedOut = "To get started with GitHub CLI, please run:  gh auth login\nAlternatively, populate the GH_TOKEN environment variable with a GitHub API authentication token."
        #expect(CopilotQuota.reading(status: 4, output: signedOut, now: Self.now) == .signedOut)
        #expect(CopilotQuota.reading(status: 1, output: "gh: Bad credentials (HTTP 401)", now: Self.now) == .signedOut)
    }

    @Test func aChangedShapeIsNeverAWrongNumber() {
        let shapes = [
            "",
            "hello",
            "{",
            #"{"something":1}"#,
            #"{"quota_snapshots":"oops"}"#,
            #"{"quota_snapshots":{"mystery":{"unlimited":false,"entitlement":10,"remaining":4}}}"#,
            // A limited premium entry that says neither what remains nor the percent left.
            Self.snapshots(premium: #"{"unlimited":false,"entitlement":200}"#),
            Self.snapshots(premium: #"{"unlimited":"maybe","entitlement":"two hundred","remaining":"all"}"#),
        ]
        for shape in shapes {
            let reading = CopilotQuota.reading(status: 0, output: shape, now: Self.now)
            // The unlimited chat and completions of the shapes above may still be shown; a number for the
            // entry that cannot be read must not be.
            if let result = quota(reading) { #expect(result.windows.isEmpty, "\(shape)") } else { #expect(reading == .unreadable, "\(shape)") }
        }
        #expect(CopilotQuota.reading(status: 0, output: "{", now: Self.now) == .unreadable)
        #expect(CopilotQuota.reading(status: 0, output: #"{"something":1}"#, now: Self.now) == .unreadable)
    }

    @Test func otherFailuresAreUnreadable() {
        #expect(CopilotQuota.reading(status: 1, output: "gh: HTTP 500", now: Self.now) == .unreadable)
        #expect(CopilotQuota.reading(status: 1, output: "", now: Self.now) == .unreadable)
    }
}
