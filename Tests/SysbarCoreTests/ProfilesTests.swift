import Foundation
import Testing
@testable import SysbarCore

private func utcCalendar() -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 0)!
    return calendar
}

/// Monday, 15 June 2026 at the given time, UTC.
private func monday(hour: Int, minute: Int = 0) -> Date {
    utcCalendar().date(from: DateComponents(year: 2026, month: 6, day: 15, hour: hour, minute: minute))!
}

/// Tuesday, 16 June 2026 at the given time, UTC.
private func tuesday(hour: Int, minute: Int = 0) -> Date {
    utcCalendar().date(from: DateComponents(year: 2026, month: 6, day: 16, hour: hour, minute: minute))!
}

private func wednesday(hour: Int, minute: Int = 0) -> Date {
    utcCalendar().date(from: DateComponents(year: 2026, month: 6, day: 17, hour: hour, minute: minute))!
}

@Suite struct ProfileScheduleTests {
    private let calendar = utcCalendar()

    @Test func aWindowRunsFromItsStartUpToItsEnd() {
        let schedule = ProfileSchedule(weekdays: [.monday], startMinute: 9 * 60, endMinute: 17 * 60)
        #expect(schedule.durationMinutes == 8 * 60)
        #expect(!schedule.matches(now: monday(hour: 8, minute: 59), calendar: calendar))
        #expect(schedule.matches(now: monday(hour: 9), calendar: calendar))
        #expect(schedule.matches(now: monday(hour: 16, minute: 59), calendar: calendar))
        #expect(!schedule.matches(now: monday(hour: 17), calendar: calendar))
    }

    @Test func onlyChosenWeekdaysMatch() {
        let schedule = ProfileSchedule(weekdays: [.monday], startMinute: 9 * 60, endMinute: 17 * 60)
        #expect(schedule.matches(now: monday(hour: 12), calendar: calendar))
        #expect(!schedule.matches(now: tuesday(hour: 12), calendar: calendar))
        #expect(!schedule.matches(now: wednesday(hour: 12), calendar: calendar))
    }

    @Test func anOvernightWindowMatchesAfterMidnightOnTheNextDay() {
        let schedule = ProfileSchedule(weekdays: [.monday], startMinute: 22 * 60, endMinute: 6 * 60)
        #expect(schedule.durationMinutes == 8 * 60)
        #expect(!schedule.matches(now: monday(hour: 21, minute: 59), calendar: calendar))
        #expect(schedule.matches(now: monday(hour: 22), calendar: calendar))
        #expect(schedule.matches(now: monday(hour: 23, minute: 59), calendar: calendar))
        // Tuesday early morning belongs to Monday's evening.
        #expect(schedule.matches(now: tuesday(hour: 0), calendar: calendar))
        #expect(schedule.matches(now: tuesday(hour: 5, minute: 59), calendar: calendar))
        #expect(!schedule.matches(now: tuesday(hour: 6), calendar: calendar))
        // Tuesday evening is not in the schedule.
        #expect(!schedule.matches(now: tuesday(hour: 22), calendar: calendar))
    }

    @Test func theSameStartAndEndIsTheWholeDayOnThoseWeekdays() {
        let schedule = ProfileSchedule(weekdays: [.wednesday], startMinute: 0, endMinute: 0)
        #expect(schedule.durationMinutes == 1440)
        #expect(schedule.matches(now: wednesday(hour: 0), calendar: calendar))
        #expect(schedule.matches(now: wednesday(hour: 23, minute: 59), calendar: calendar))
        #expect(!schedule.matches(now: tuesday(hour: 23), calendar: calendar))
        #expect(!schedule.matches(now: monday(hour: 0), calendar: calendar))

        // Any start minute works: it is the whole day, not a window after that minute.
        let nineToNine = ProfileSchedule(weekdays: [.wednesday], startMinute: 9 * 60, endMinute: 9 * 60)
        #expect(nineToNine.durationMinutes == 1440)
        #expect(nineToNine.matches(now: wednesday(hour: 8), calendar: calendar))
        #expect(nineToNine.matches(now: wednesday(hour: 12), calendar: calendar))
        #expect(!nineToNine.matches(now: tuesday(hour: 12), calendar: calendar))
    }

    @Test func noChosenWeekdaysNeverMatches() {
        let schedule = ProfileSchedule(weekdays: [], startMinute: 0, endMinute: 0)
        #expect(!schedule.matches(now: monday(hour: 12), calendar: calendar))
        #expect(schedule.nextStart(after: monday(hour: 12), calendar: calendar) == nil)
    }

    @Test func minutesAreClampedToTheDay() {
        let schedule = ProfileSchedule(weekdays: [.monday], startMinute: -50, endMinute: 5000)
        #expect(schedule.startMinute == 0)
        #expect(schedule.endMinute == 1439)
    }

    @Test func theNextStartIsStrictlyAhead() {
        let schedule = ProfileSchedule(weekdays: [.monday], startMinute: 9 * 60, endMinute: 17 * 60)
        #expect(schedule.nextStart(after: monday(hour: 8), calendar: calendar) == monday(hour: 9))
        #expect(schedule.nextStart(after: monday(hour: 9), calendar: calendar) == monday(hour: 9).addingTimeInterval(7 * 86_400))
    }

    @Test func weekdaysFollowTheCalendarsFirstDay() {
        var sundayFirst = calendar
        sundayFirst.firstWeekday = 1
        #expect(ProfileWeekday.ordered(for: sundayFirst).first == .sunday)
        #expect(ProfileWeekday.ordered(for: sundayFirst).last == .saturday)
        var mondayFirst = calendar
        mondayFirst.firstWeekday = 2
        #expect(ProfileWeekday.ordered(for: mondayFirst).first == .monday)
        #expect(ProfileWeekday.ordered(for: mondayFirst).last == .sunday)
    }
}

@Suite struct ProfileTriggerTests {
    private let calendar = utcCalendar()

    private func context(
        pluggedIn: Bool = true, percent: Int? = 80, apps: Set<String> = [],
        external: Bool = false, idle: Double = 0, now: Date = monday(hour: 12)
    ) -> ProfileContext {
        ProfileContext(
            isPluggedIn: pluggedIn, batteryPercent: percent, runningApps: apps,
            hasExternalDisplay: external, idleSeconds: idle, now: now, calendar: calendar
        )
    }

    @Test func chargerTriggersFollowThePowerSource() {
        #expect(ProfileTrigger.pluggedIn.matches(context(pluggedIn: true)))
        #expect(!ProfileTrigger.pluggedIn.matches(context(pluggedIn: false)))
        #expect(ProfileTrigger.onBattery.matches(context(pluggedIn: false)))
        #expect(!ProfileTrigger.onBattery.matches(context(pluggedIn: true)))
    }

    @Test func batteryThresholdsIncludeTheBoundaryAndNeedABattery() {
        #expect(ProfileTrigger.batteryBelow(percent: 20).matches(context(percent: 20)))
        #expect(ProfileTrigger.batteryBelow(percent: 20).matches(context(percent: 5)))
        #expect(!ProfileTrigger.batteryBelow(percent: 20).matches(context(percent: 21)))
        #expect(ProfileTrigger.batteryAbove(percent: 80).matches(context(percent: 80)))
        #expect(ProfileTrigger.batteryAbove(percent: 80).matches(context(percent: 100)))
        #expect(!ProfileTrigger.batteryAbove(percent: 80).matches(context(percent: 79)))
        // A desktop has no battery to read.
        #expect(!ProfileTrigger.batteryBelow(percent: 20).matches(context(percent: nil)))
        #expect(!ProfileTrigger.batteryAbove(percent: 80).matches(context(percent: nil)))
    }

    @Test func anAppTriggerNeedsThatAppRunningAndARealBundle() {
        let app = ProfileApp(bundleID: "com.example.App", name: "Example")
        #expect(ProfileTrigger.appOpen(app).matches(context(apps: ["com.example.App"])))
        #expect(!ProfileTrigger.appOpen(app).matches(context(apps: ["com.example.Other"])))
        #expect(!ProfileTrigger.appOpen(ProfileApp(bundleID: "", name: "Example")).matches(context(apps: [""])))
    }

    @Test func externalDisplayTriggersAreOpposites() {
        #expect(ProfileTrigger.externalDisplayConnected.matches(context(external: true)))
        #expect(!ProfileTrigger.externalDisplayConnected.matches(context(external: false)))
        #expect(ProfileTrigger.externalDisplayDisconnected.matches(context(external: false)))
        #expect(!ProfileTrigger.externalDisplayDisconnected.matches(context(external: true)))
    }

    @Test func idleMatchesFromItsMinuteOnward() {
        #expect(!ProfileTrigger.idleAtLeast(minutes: 5).matches(context(idle: 299.9)))
        #expect(ProfileTrigger.idleAtLeast(minutes: 5).matches(context(idle: 300)))
        #expect(ProfileTrigger.idleAtLeast(minutes: 1).matches(context(idle: 60)))
    }

    @Test func scheduleTriggersUseTheContextsClock() {
        let trigger = ProfileTrigger.schedule(ProfileSchedule(
            weekdays: [.monday], startMinute: 9 * 60, endMinute: 17 * 60
        ))
        #expect(trigger.matches(context(now: monday(hour: 12))))
        #expect(!trigger.matches(context(now: tuesday(hour: 12))))
    }

    @Test func aProfileMatchesWhenAnyTriggerHolds() {
        let profile = Profile(name: "Work", triggers: [.pluggedIn, .idleAtLeast(minutes: 5)])
        #expect(profile.matches(context(pluggedIn: true, idle: 0)))
        #expect(profile.matches(context(pluggedIn: false, idle: 600)))
        #expect(!profile.matches(context(pluggedIn: false, idle: 10)))
        #expect(profile.matchingTrigger(in: context(pluggedIn: false, idle: 600)) == .idleAtLeast(minutes: 5))
    }

    @Test func defaultValuesAreUsable() {
        let appTrigger = ProfileTrigger.defaultValue(for: .appOpen)
        #expect(appTrigger == .appOpen(ProfileApp(bundleID: "", name: "")))
        #expect(ProfileTrigger.defaultValue(for: .schedule) == .schedule(ProfileSchedule()))
        #expect(ProfileTrigger.defaultValue(for: .batteryBelow) == .batteryBelow(percent: 20))
        #expect(ProfileTrigger.defaultValue(for: .idleAtLeast) == .idleAtLeast(minutes: 5))
        #expect(ProfileTrigger.Kind.allCases.allSatisfy { ProfileTrigger.defaultValue(for: $0).kind == $0 })
        #expect(ProfileAction.Kind.allCases.allSatisfy { ProfileAction.defaultValue(for: $0).kind == $0 })
    }
}

@Suite struct ProfileEngineTests {
    private let calendar = utcCalendar()

    private func context(plugged: Bool) -> ProfileContext {
        ProfileContext(isPluggedIn: plugged, now: monday(hour: 12), calendar: calendar)
    }

    private let alpha = UUID()
    private let beta = UUID()
    private let manual = UUID()
    private let disabled = UUID()

    private var profiles: [Profile] {
        [
            Profile(id: alpha, name: "Desk", triggers: [.pluggedIn]),
            Profile(id: beta, name: "Battery", triggers: [.onBattery]),
            Profile(id: manual, name: "Focus"),
            Profile(id: disabled, name: "Off", isEnabled: false, triggers: [.pluggedIn]),
        ]
    }

    @Test func aMatchingProfileTurnsOnAndSwitchesWithTheTrigger() {
        var engine = ProfileEngine()
        let first = engine.evaluate(profiles: profiles, context: context(plugged: true))
        #expect(first == ProfileTransition(deactivated: nil, activated: alpha))
        #expect(engine.activeProfileID == alpha)

        // Still matching: nothing changes.
        #expect(engine.evaluate(profiles: profiles, context: context(plugged: true)) == .none)

        let second = engine.evaluate(profiles: profiles, context: context(plugged: false))
        #expect(second == ProfileTransition(deactivated: alpha, activated: beta))
        #expect(engine.activeProfileID == beta)
    }

    @Test func whenNothingMatchesTheActiveProfileTurnsOff() {
        var engine = ProfileEngine()
        _ = engine.evaluate(profiles: [profiles[0]], context: context(plugged: true))
        let off = engine.evaluate(profiles: [profiles[0]], context: context(plugged: false))
        #expect(off == ProfileTransition(deactivated: alpha, activated: nil))
        #expect(engine.activeProfileID == nil)
    }

    @Test func aDisabledProfileNeverTurnsOn() {
        var engine = ProfileEngine()
        #expect(engine.evaluate(profiles: [profiles[3]], context: context(plugged: true)) == .none)
        #expect(engine.activeProfileID == nil)
    }

    @Test func aManualProfileNeverTurnsOnByItself() {
        var engine = ProfileEngine()
        #expect(engine.evaluate(profiles: [profiles[2]], context: context(plugged: true)) == .none)
        #expect(engine.activeProfileID == nil)
    }

    @Test func theFirstMatchingProfileInTheListWins() {
        let duplicate = Profile(name: "Other desk", triggers: [.pluggedIn])
        var engine = ProfileEngine()
        let result = engine.evaluate(profiles: [profiles[0], duplicate], context: context(plugged: true))
        #expect(result.activated == alpha)
        let reversed = engine.evaluate(profiles: [duplicate, profiles[0]], context: context(plugged: true))
        #expect(reversed == ProfileTransition(deactivated: alpha, activated: duplicate.id))
    }

    @Test func aManualOverrideWinsUntilItIsTurnedOff() {
        var engine = ProfileEngine()
        let auto = engine.evaluate(profiles: profiles, context: context(plugged: true))
        #expect(auto.activated == alpha)

        let forced = engine.setManual(manual, profiles: profiles, context: context(plugged: true))
        #expect(forced == ProfileTransition(deactivated: alpha, activated: manual))
        #expect(engine.manualProfileID == manual)
        #expect(engine.activeProfileID == manual)

        // Triggers changing do not take over while the override holds.
        #expect(engine.evaluate(profiles: profiles, context: context(plugged: false)) == .none)
        #expect(engine.activeProfileID == manual)

        // Letting go hands over to whatever matches now.
        let released = engine.setManual(nil, profiles: profiles, context: context(plugged: false))
        #expect(released == ProfileTransition(deactivated: manual, activated: beta))
        #expect(engine.manualProfileID == nil)

        // With no profile matching, letting go turns everything off.
        let none = engine.setManual(nil, profiles: [profiles[1]], context: context(plugged: true))
        #expect(none == ProfileTransition(deactivated: beta, activated: nil))
        #expect(engine.activeProfileID == nil)
    }

    @Test func aManualProfileCanBeTurnedOffWhenNothingMatches() {
        var engine = ProfileEngine()
        _ = engine.setManual(manual, profiles: profiles, context: context(plugged: true))
        _ = engine.setManual(nil, profiles: profiles, context: context(plugged: true))
        let on = engine.setManual(manual, profiles: profiles, context: context(plugged: false))
        #expect(on.activated == manual)
        // With a trigger matching, letting go hands over to it.
        let handover = engine.setManual(nil, profiles: profiles, context: context(plugged: false))
        #expect(handover == ProfileTransition(deactivated: manual, activated: beta))
    }

    @Test func aManualOverrideCannotPickADisabledOrMissingProfile() {
        var engine = ProfileEngine()
        let onlyManualAndDisabled = [profiles[2], profiles[3]]
        #expect(engine.setManual(disabled, profiles: onlyManualAndDisabled, context: context(plugged: true)) == .none)
        #expect(engine.manualProfileID == nil)
        #expect(engine.setManual(UUID(), profiles: onlyManualAndDisabled, context: context(plugged: true)) == .none)
        #expect(engine.setManual(manual, profiles: onlyManualAndDisabled, context: context(plugged: true)).activated == manual)
        // Disabling the profile in use drops the override and applies what matches.
        var changed = profiles
        changed[2].isEnabled = false
        let result = engine.evaluate(profiles: changed, context: context(plugged: true))
        #expect(result == ProfileTransition(deactivated: manual, activated: alpha))
        #expect(engine.manualProfileID == nil)
    }

    @Test func deletingTheActiveManualProfileTurnsItOff() {
        var engine = ProfileEngine()
        _ = engine.setManual(manual, profiles: profiles, context: context(plugged: false))
        let result = engine.evaluate(profiles: Array(profiles.dropFirst(3)), context: context(plugged: false))
        #expect(result == ProfileTransition(deactivated: manual, activated: nil))
        #expect(engine.manualProfileID == nil)
        #expect(engine.activeProfileID == nil)
    }

    @Test func disablingTheActiveAutomaticProfileTurnsItOff() {
        var engine = ProfileEngine()
        _ = engine.evaluate(profiles: profiles, context: context(plugged: true))
        var changed = profiles
        changed[0].isEnabled = false
        let result = engine.evaluate(profiles: changed, context: context(plugged: true))
        #expect(result == ProfileTransition(deactivated: alpha, activated: nil))
    }

    @Test func invalidatingActiveKeepsTheManualOverrideSoItCanBeAppliedAgain() {
        var engine = ProfileEngine()
        _ = engine.setManual(manual, profiles: profiles, context: context(plugged: true))
        let drop = engine.invalidateActive()
        #expect(drop == ProfileTransition(deactivated: manual, activated: nil))
        #expect(engine.activeProfileID == nil)
        #expect(engine.manualProfileID == manual)
        let again = engine.evaluate(profiles: profiles, context: context(plugged: true))
        #expect(again == ProfileTransition(deactivated: nil, activated: manual))
    }

    @Test func resetEndsEverything() {
        var engine = ProfileEngine()
        _ = engine.setManual(manual, profiles: profiles, context: context(plugged: true))
        let cleared = engine.reset()
        #expect(cleared == ProfileTransition(deactivated: manual, activated: nil))
        #expect(engine.activeProfileID == nil)
        #expect(engine.manualProfileID == nil)
        #expect(engine.reset() == .none)
    }
}

@Suite struct ProfileModelTests {
    @Test func profilesRoundTripThroughJSON() throws {
        let profile = Profile(
            name: "Everything",
            triggers: [
                .pluggedIn, .onBattery, .batteryBelow(percent: 20), .batteryAbove(percent: 80),
                .appOpen(ProfileApp(bundleID: "com.example.App", name: "Example")),
                .schedule(ProfileSchedule(weekdays: [.monday, .friday], startMinute: 540, endMinute: 1020)),
                .externalDisplayConnected, .externalDisplayDisconnected, .idleAtLeast(minutes: 10),
            ],
            actions: [
                .keepAwake(.whilePluggedIn), .keyboardLight(.on(percent: 70)), .fan(.manual(percent: 60)),
                .timer(.startFocus), .switchExtension(feature: .keyboardLight, isOn: false),
                .switchExtension(feature: .timers, isOn: true), .volume(percent: 30),
                .runShortcut("Start focus"),
            ]
        )
        let data = try JSONEncoder().encode(profile)
        let decoded = try JSONDecoder().decode(Profile.self, from: data)
        #expect(decoded == profile)
        #expect(decoded.isManual == false)
    }

    @Test func aProfileWithoutTriggersIsManual() {
        #expect(Profile(name: "Focus").isManual)
        #expect(!Profile(name: "Desk", triggers: [.pluggedIn]).isManual)
    }

    @Test func settingAnActionReplacesTheSameTargetButKeepsSeveralExtensions() {
        var profile = Profile(name: "Desk")
        profile.setAction(.volume(percent: 20))
        profile.setAction(.keepAwake(.oneHour))
        profile.setAction(.volume(percent: 60))
        profile.setAction(.switchExtension(feature: .keyboardLight, isOn: true))
        profile.setAction(.switchExtension(feature: .timers, isOn: true))
        profile.setAction(.switchExtension(feature: .keyboardLight, isOn: false))
        #expect(profile.actions == [
            .volume(percent: 60), .keepAwake(.oneHour),
            .switchExtension(feature: .keyboardLight, isOn: false),
            .switchExtension(feature: .timers, isOn: true),
        ])
    }

    @Test func extensionFeaturesAreSeparateActionTargets() {
        #expect(ProfileAction.fan(.automatic).kind == .fan)
        #expect(ProfileAction.timer(.startFocus).kind == .timer)
        #expect(ProfileAction.switchExtension(feature: .fans, isOn: true).kind == .extensionSwitch)
        #expect(ProfileAction.switchExtension(feature: .fans, isOn: true).target == .extensionSwitch(.fans))
        #expect(ProfileAction.switchExtension(feature: .fans, isOn: false).target == .extensionSwitch(.fans))
        #expect(ProfileAction.switchExtension(feature: .fans, isOn: true).target
            != ProfileAction.switchExtension(feature: .timers, isOn: true).target)
        #expect(ProfileAction.keepAwake(.off).kind == .keepAwake)
        #expect(ProfileAction.keepAwake(.off).target == .keepAwake)
        #expect(ProfileAction.defaultValue(for: .extensionSwitch).kind == .extensionSwitch)
    }

    @Test func namesAreTrimmed() {
        #expect(Profile(name: "  Desk \n").normalized().name == "Desk")
    }

    @Test func theStarterProfilesAreFiveDistinctDisabledExamples() {
        let examples = Profile.examples()
        #expect(examples.count == 5)
        #expect(Set(examples.map(\.id)).count == 5)
        #expect(examples.allSatisfy { !$0.isEnabled })
        #expect(examples.map(\.name) == ["Coding", "Night", "Focus", "Desk", "Battery"])
        #expect(examples[2].isManual)
        #expect(examples[0].triggers == [.appOpen(ProfileApp(bundleID: "com.apple.dt.Xcode", name: "Xcode"))])
        guard case .schedule(let night) = examples[1].triggers.first else {
            Issue.record("Night should use a schedule")
            return
        }
        #expect(night.startMinute == 23 * 60)
        #expect(night.endMinute == 7 * 60)
        #expect(examples[3].triggers == [.pluggedIn])
        #expect(examples[4].triggers == [.onBattery])
    }

    @Test func theSpecificStarterProfilesWinOverTheChargerFallbacks() throws {
        let examples = Profile.examples().map { profile in
            var copy = profile
            copy.isEnabled = true
            return copy
        }
        let calendar = utcCalendar()
        let night = utcCalendar().date(from: DateComponents(year: 2026, month: 6, day: 15, hour: 23, minute: 30))!
        let day = utcCalendar().date(from: DateComponents(year: 2026, month: 6, day: 15, hour: 12))!

        // At night on the charger, Night beats Desk because it comes first.
        var engine = ProfileEngine()
        let nightly = engine.evaluate(
            profiles: examples,
            context: ProfileContext(isPluggedIn: true, now: night, calendar: calendar)
        )
        #expect(nightly.activated == examples[1].id)

        // During the day with Xcode open, Coding beats Night.
        let coding = engine.evaluate(
            profiles: examples,
            context: ProfileContext(
                isPluggedIn: true, runningApps: ["com.apple.dt.Xcode"], now: day, calendar: calendar
            )
        )
        #expect(coding.activated == examples[0].id)

        // During the day nothing specific matches, so Desk takes over on power and Battery off it.
        let desk = engine.evaluate(
            profiles: examples, context: ProfileContext(isPluggedIn: true, now: day, calendar: calendar)
        )
        #expect(desk.activated == examples[3].id)
        let battery = engine.evaluate(
            profiles: examples, context: ProfileContext(isPluggedIn: false, now: day, calendar: calendar)
        )
        #expect(battery.activated == examples[4].id)
    }

    @Test func keepAwakeChoicesAreStable() {
        #expect(ProfileKeepAwake.allCases == [.off, .untilTurnedOff, .whilePluggedIn, .oneHour, .fourHours])
    }
}
