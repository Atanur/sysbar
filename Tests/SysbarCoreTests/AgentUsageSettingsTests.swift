import Foundation
import Testing
@testable import SysbarCore

@Suite struct AgentUsageSettingsTests {
    private static let now = Date(timeIntervalSince1970: 1_796_551_200)

    private func window(_ kind: LimitKind, _ used: Double, resets: TimeInterval? = 3600, model: String? = nil) -> LimitWindow {
        LimitWindow(kind: kind, model: model, name: "", used: used, resetsAt: resets.map { Self.now.addingTimeInterval($0) })
    }

    // MARK: Windows

    @Test func aWindowThatHasResetCountsAsEmpty() {
        let past = window(.fiveHour, 0.9, resets: -60).current(at: Self.now)
        #expect(past.used == 0)
        #expect(past.resetsAt == nil)
        let future = window(.fiveHour, 0.9, resets: 60).current(at: Self.now)
        #expect(future.used == 0.9)
    }

    @Test func percentIsUsedOrLeftAndStaysInRange() {
        let half = window(.weekly, 0.58)
        #expect(half.percent(showingLeft: false) == 58)
        #expect(half.percent(showingLeft: true) == 42)
        let over = window(.weekly, 1.04)
        #expect(over.percent(showingLeft: false) == 100)
        #expect(over.percent(showingLeft: true) == 0)
    }

    @Test func theMostUsedWindowDecidesTheRing() {
        let windows = [window(.fiveHour, 0.2), window(.weekly, 0.6), window(.weekly, 0.1, model: "Fable")]
        #expect(AgentIslandRule.mostUsed(windows, now: Self.now)?.used == 0.6)
        #expect(AgentIslandRule.mostUsed([], now: Self.now) == nil)
        // A window that reset does not count any more.
        let stale = [window(.fiveHour, 0.95, resets: -5), window(.weekly, 0.3)]
        #expect(AgentIslandRule.mostUsed(stale, now: Self.now)?.used == 0.3)
    }

    @Test func aLimitIsHighFromTheChosenPercent() {
        let windows = [window(.fiveHour, 0.79), window(.weekly, 0.2)]
        #expect(!AgentIslandRule.isHigh(windows, alertPercent: 80, now: Self.now))
        #expect(AgentIslandRule.isHigh(windows, alertPercent: 70, now: Self.now))
        #expect(AgentIslandRule.isHigh([window(.fiveHour, 0.8)], alertPercent: 80, now: Self.now))
        #expect(!AgentIslandRule.isHigh([], alertPercent: 50, now: Self.now))
    }

    @Test func aRingIsHighFromTheChosenPercentAndCriticalNearTheEnd() {
        #expect(AgentLevel(used: 0.5, alertPercent: 80) == .normal)
        #expect(AgentLevel(used: 0.8, alertPercent: 80) == .high)
        #expect(AgentLevel(used: 0.94, alertPercent: 80) == .high)
        #expect(AgentLevel(used: 0.95, alertPercent: 80) == .critical)
        #expect(AgentLevel(used: 1.2, alertPercent: 50) == .critical)
        #expect(AgentLevel(used: 0.5, alertPercent: 50) == .high)
        // A chosen percent above 95 is where it turns critical.
        #expect(AgentLevel(used: 0.93, alertPercent: 90) == .high)
    }

    // MARK: Refresh

    @Test func theRefreshChoicesAreTheOnesOffered() {
        #expect(AgentRefresh.allCases.map(\.seconds) == [300, 600, 900, 1800, 3600, nil])
        #expect(AgentRefresh.standard == .minutes10)
    }

    @Test func aFailedReadWaitsLongerEachTimeUpToAnHour() {
        #expect(AgentRefreshPlan.delay(after: .minutes10, failures: 0) == 600)
        #expect(AgentRefreshPlan.delay(after: .minutes10, failures: 1) == 1200)
        #expect(AgentRefreshPlan.delay(after: .minutes10, failures: 2) == 2400)
        #expect(AgentRefreshPlan.delay(after: .minutes10, failures: 3) == 3600)
        #expect(AgentRefreshPlan.delay(after: .minutes10, failures: 9) == 3600)
        #expect(AgentRefreshPlan.delay(after: .minutes5, failures: 1) == 600)
        #expect(AgentRefreshPlan.delay(after: .minutes60, failures: 5) == 3600)
    }

    @Test func onlyOpeningThePanelRefreshesWhenThatIsChosen() {
        #expect(AgentRefreshPlan.delay(after: .onOpen, failures: 0) == nil)
        #expect(AgentRefreshPlan.delay(after: .onOpen, failures: 4) == nil)
    }

    @Test func openingThePanelReadsAgainWhenTheDataIsOlderThanTwoMinutes() {
        let now = Self.now
        #expect(AgentRefreshPlan.opensWarrantRead(lastRead: nil, lastAttempt: nil, now: now))
        #expect(!AgentRefreshPlan.opensWarrantRead(lastRead: now.addingTimeInterval(-100), lastAttempt: now.addingTimeInterval(-100), now: now))
        #expect(AgentRefreshPlan.opensWarrantRead(lastRead: now.addingTimeInterval(-130), lastAttempt: now.addingTimeInterval(-130), now: now))
    }

    @Test func aReadJustTriedIsNotTriedAgainAtOnce() {
        let now = Self.now
        // The last read failed and was tried 10 s ago: no new read for the half minute's gap.
        #expect(!AgentRefreshPlan.opensWarrantRead(lastRead: nil, lastAttempt: now.addingTimeInterval(-10), now: now))
        #expect(AgentRefreshPlan.opensWarrantRead(lastRead: nil, lastAttempt: now.addingTimeInterval(-40), now: now))
    }

    // MARK: Settings

    @Test func theStandardSettings() {
        let settings = AgentUsageSettings.standard
        #expect(settings.refresh == .minutes10)
        #expect(settings.alertPercent == 80)
        #expect(!settings.showsLeft)
        #expect(settings.hidden.isEmpty)
        #expect(AgentUsageSettings.alertChoices == [50, 70, 80, 90])
    }

    @Test func settingsSurviveBeingStored() throws {
        var settings = AgentUsageSettings.standard
        settings.refresh = .onOpen
        settings.alertPercent = 90
        settings.showsLeft = true
        settings.hidden = [.codex]
        let data = try JSONEncoder().encode(settings)
        #expect(try JSONDecoder().decode(AgentUsageSettings.self, from: data) == settings)
        #expect(!settings.shows(.codex))
        #expect(settings.shows(.claudeCode))
    }

    @Test func storedSettingsFromAnotherVersionAreReadLeniently() throws {
        let json = #"{"refresh":"hourly-ish","alertPercent":65,"hidden":["codex","telepathy"],"showsLeft":true,"newThing":1}"#
        let settings = try JSONDecoder().decode(AgentUsageSettings.self, from: Data(json.utf8))
        #expect(settings.refresh == .minutes10)
        // 65 is not a choice; the nearest offered one is used.
        #expect(settings.alertPercent == 70)
        #expect(settings.hidden == [.codex])
        #expect(settings.showsLeft)
        let empty = try JSONDecoder().decode(AgentUsageSettings.self, from: Data("{}".utf8))
        #expect(empty == .standard)
    }

    // MARK: Reading limits from an account, and the icons

    @Test func theKeyReadingAndTheIconChoicesStartOffAndEmpty() {
        let settings = AgentUsageSettings.standard
        #expect(!settings.readsOpenCodeGoLimits)
        #expect(settings.islandHidden.isEmpty)
    }

    @Test func theNewChoicesSurviveBeingStored() throws {
        var settings = AgentUsageSettings.standard
        settings.readsOpenCodeGoLimits = true
        settings.islandHidden = [.gemini, .copilot]
        let data = try JSONEncoder().encode(settings)
        let read = try JSONDecoder().decode(AgentUsageSettings.self, from: data)
        #expect(read == settings)
        #expect(read.readsOpenCodeGoLimits)
        #expect(read.islandHidden == [.gemini, .copilot])
    }

    @Test func settingsStoredBeforeTheNewChoicesStillReadAndKeepTheKeyOff() throws {
        let json = #"{"refresh":"minutes5","hidden":["codex"],"showsLeft":false,"alertPercent":90}"#
        let settings = try JSONDecoder().decode(AgentUsageSettings.self, from: Data(json.utf8))
        #expect(settings.refresh == .minutes5)
        #expect(settings.alertPercent == 90)
        #expect(!settings.readsOpenCodeGoLimits)
        #expect(settings.islandHidden.isEmpty)
    }

    @Test func aToolHasAnIconOnlyWhileItIsShownAndNotLeftOutOfTheIcons() {
        var settings = AgentUsageSettings.standard
        #expect(settings.showsIcon(.gemini))
        settings.islandHidden = [.gemini]
        #expect(!settings.showsIcon(.gemini))
        #expect(settings.shows(.gemini))
        settings.islandHidden = []
        settings.hidden = [.gemini]
        #expect(!settings.showsIcon(.gemini))
    }

    @Test func everyToolReportsSomethingAndOnlyOpenCodeHasNoRingWithoutAKey() {
        for agent in AgentID.allCases where agent != .opencode {
            #expect(agent.reportsLimits)
            #expect(agent.canShowRing(readingOpenCodeLimits: false))
        }
        #expect(!AgentID.opencode.reportsLimits)
        #expect(!AgentID.opencode.canShowRing(readingOpenCodeLimits: false))
        #expect(AgentID.opencode.canShowRing(readingOpenCodeLimits: true))
    }

    @Test func theThresholdMattersOnlyWhenTheIconsShowWhileALimitRunsHigh() {
        #expect(NotchVisibility.activeOrOpen.usesAlertThreshold(for: .agentUsage))
        #expect(!NotchVisibility.always.usesAlertThreshold(for: .agentUsage))
        #expect(!NotchVisibility.whenOpen.usesAlertThreshold(for: .agentUsage))
        #expect(!NotchVisibility.hidden.usesAlertThreshold(for: .agentUsage))
        // The fans' and keep awake's "while on, and when open" is not about a percent.
        #expect(!NotchVisibility.activeOrOpen.usesAlertThreshold(for: .temperature))
        #expect(!NotchVisibility.activeOrOpen.usesAlertThreshold(for: .keepAwake))
    }

    // MARK: Amounts and figures

    @Test func aWindowThatHasResetKeepsItsAmountButEmpty() {
        let window = LimitWindow(
            kind: .monthly, model: nil, name: "", used: 0.5, resetsAt: Self.now.addingTimeInterval(-60),
            amount: LimitAmount(used: 100, total: 200, unit: .premiumRequests)
        )
        let reset = window.current(at: Self.now)
        #expect(reset.used == 0)
        #expect(reset.amount == LimitAmount(used: 0, total: 200, unit: .premiumRequests))
        let live = LimitWindow(
            kind: .monthly, model: nil, name: "", used: 0.5, resetsAt: Self.now.addingTimeInterval(60),
            amount: LimitAmount(used: 100, total: 200, unit: .premiumRequests)
        )
        #expect(live.current(at: Self.now) == live)
    }

    @Test func windowsOfDifferentUnitsAreDifferentWindows() {
        func monthly(_ unit: LimitUnit) -> LimitWindow {
            LimitWindow(kind: .monthly, model: nil, name: "", used: 0, resetsAt: nil, amount: LimitAmount(used: 0, total: 10, unit: unit))
        }
        #expect(monthly(.chatMessages).id != monthly(.completions).id)
        #expect(monthly(.chatMessages).id != monthly(.premiumRequests).id)
    }

    @Test func totalsWithNothingInThemAreEmpty() {
        #expect(UsageTotals(sessions: 0, tokens: 0, cost: 0).isEmpty)
        #expect(!UsageTotals(sessions: 1, tokens: 0, cost: 0).isEmpty)
        #expect(!UsageTotals(sessions: 0, tokens: 5, cost: 0).isEmpty)
        #expect(!UsageTotals(sessions: 0, tokens: 0, cost: 0.01).isEmpty)
    }

    // MARK: Reset text

    @Test func timeLeftIsSplitIntoDaysHoursAndMinutes() {
        let now = Self.now
        #expect(ResetCountdown(until: now.addingTimeInterval(3 * 86400 + 4 * 3600 + 20 * 60 + 30), now: now) == ResetCountdown(days: 3, hours: 4, minutes: 20))
        #expect(ResetCountdown(until: now.addingTimeInterval(45 * 60), now: now) == ResetCountdown(days: 0, hours: 0, minutes: 45))
        #expect(ResetCountdown(until: now.addingTimeInterval(20), now: now) == ResetCountdown(days: 0, hours: 0, minutes: 0))
        #expect(ResetCountdown(until: now.addingTimeInterval(-5), now: now) == nil)
    }
}
