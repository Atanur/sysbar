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

    @Test func aProfileChosenByHandTurnsOnAndStaysWhileTheAutomaticOneStays() {
        var engine = ProfileEngine()
        _ = engine.evaluate(profiles: profiles, context: context(plugged: true))
        let pinned = engine.pin(manual, profiles: profiles, context: context(plugged: true))
        #expect(pinned == ProfileTransition(deactivated: alpha, activated: manual))
        #expect(engine.isPinned(manual))
        #expect(engine.evaluate(profiles: profiles, context: context(plugged: true)) == .none)
        #expect(engine.activeProfileID == manual)
    }

    @Test func theAutomaticProfileTakesBackOverWhenItsTriggersChange() {
        var engine = ProfileEngine()
        _ = engine.evaluate(profiles: profiles, context: context(plugged: true))
        _ = engine.pin(manual, profiles: profiles, context: context(plugged: true))
        let back = engine.evaluate(profiles: profiles, context: context(plugged: false))
        #expect(back == ProfileTransition(deactivated: manual, activated: beta))
        #expect(!engine.isPinned(manual))
    }

    @Test func chosenAgainItGoesBackToTheAutomaticProfile() {
        var engine = ProfileEngine()
        _ = engine.evaluate(profiles: profiles, context: context(plugged: true))
        _ = engine.pin(manual, profiles: profiles, context: context(plugged: true))
        let off = engine.unpin(profiles: profiles, context: context(plugged: true))
        #expect(off == ProfileTransition(deactivated: manual, activated: alpha))
    }

    @Test func choosingAnotherProfileReplacesTheOneChosenBefore() {
        var engine = ProfileEngine()
        _ = engine.pin(manual, profiles: profiles, context: context(plugged: true))
        _ = engine.pin(beta, profiles: profiles, context: context(plugged: true))
        #expect(engine.activeProfileID == beta)
        #expect(!engine.isPinned(manual))
    }

    @Test func aDisabledOrDeletedProfileCannotBeChosen() {
        var engine = ProfileEngine()
        #expect(engine.pin(disabled, profiles: profiles, context: context(plugged: true)) == .none)
        _ = engine.pin(manual, profiles: profiles, context: context(plugged: true))
        let gone = engine.evaluate(profiles: [profiles[0]], context: context(plugged: true))
        #expect(gone == ProfileTransition(deactivated: manual, activated: alpha))
    }

    @Test func aProfileWithoutTriggersNeverTurnsOn() {
        var engine = ProfileEngine()
        #expect(engine.evaluate(profiles: [profiles[2]], context: context(plugged: true)) == .none)
        #expect(engine.activeProfileID == nil)
        #expect(profiles[2].isManual)
    }

    @Test func theFirstMatchingProfileInTheListWins() {
        let duplicate = Profile(name: "Other desk", triggers: [.pluggedIn])
        var engine = ProfileEngine()
        let result = engine.evaluate(profiles: [profiles[0], duplicate], context: context(plugged: true))
        #expect(result.activated == alpha)
        let reversed = engine.evaluate(profiles: [duplicate, profiles[0]], context: context(plugged: true))
        #expect(reversed == ProfileTransition(deactivated: alpha, activated: duplicate.id))
    }

    @Test func deletingTheActiveProfileTurnsItOff() {
        var engine = ProfileEngine()
        _ = engine.evaluate(profiles: profiles, context: context(plugged: true))
        let result = engine.evaluate(profiles: [profiles[1]], context: context(plugged: false))
        #expect(result == ProfileTransition(deactivated: alpha, activated: beta))
        let gone = engine.evaluate(profiles: [], context: context(plugged: false))
        #expect(gone == ProfileTransition(deactivated: beta, activated: nil))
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

    @Test func invalidatingActiveLetsTheSameProfileBeAppliedAgain() {
        var engine = ProfileEngine()
        _ = engine.evaluate(profiles: profiles, context: context(plugged: true))
        let drop = engine.invalidateActive()
        #expect(drop == ProfileTransition(deactivated: alpha, activated: nil))
        #expect(engine.activeProfileID == nil)
        let again = engine.evaluate(profiles: profiles, context: context(plugged: true))
        #expect(again == ProfileTransition(deactivated: nil, activated: alpha))
    }

    @Test func resetEndsWhatIsApplied() {
        var engine = ProfileEngine()
        _ = engine.evaluate(profiles: profiles, context: context(plugged: true))
        let cleared = engine.reset()
        #expect(cleared == ProfileTransition(deactivated: alpha, activated: nil))
        #expect(engine.activeProfileID == nil)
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

    @Test func keepAwakeWaysShareOneTargetAndReplaceEachOther() {
        let app = ProfileApp(bundleID: "com.example.App", name: "Example")
        var profile = Profile(name: "P", actions: [.keepAwake(.oneHour)])
        profile.setAction(.keepAwakeUntil(minuteOfDay: 23 * 60))
        #expect(profile.actions == [.keepAwakeUntil(minuteOfDay: 23 * 60)])
        profile.setAction(.keepAwakeWhileApp(app))
        #expect(profile.actions == [.keepAwakeWhileApp(app)])
        // Moving the mouse is its own setting, so it sits beside the way of keeping awake.
        profile.setAction(.keepAwakeMovesMouse(true))
        #expect(profile.actions == [.keepAwakeWhileApp(app), .keepAwakeMovesMouse(true)])
        #expect(ProfileAction.keepAwakeMovesMouse(true).target == .keepAwakeMouse)
    }

    @Test func variantsIgnoreNumbersAndApps() {
        #expect(ProfileAction.keyboardLight(.on(percent: 20)).variant == ProfileAction.keyboardLight(.on(percent: 90)).variant)
        #expect(ProfileAction.keyboardLight(.on(percent: 20)).variant != ProfileAction.keyboardLight(.off).variant)
        #expect(ProfileAction.fan(.manual(percent: 30)).variant == ProfileAction.fan(.manual(percent: 80)).variant)
        #expect(ProfileAction.keepAwake(.oneHour).variant != ProfileAction.keepAwake(.fourHours).variant)
        #expect(ProfileAction.keepAwakeUntil(minuteOfDay: 60).variant == ProfileAction.keepAwakeUntil(minuteOfDay: 90).variant)
    }

    @Test func newKeepAwakeActionsRoundTripThroughJSON() throws {
        let actions: [ProfileAction] = [
            .keepAwakeUntil(minuteOfDay: 1320),
            .keepAwakeWhileApp(ProfileApp(bundleID: "com.example.App", name: "Example")),
            .keepAwakeMovesMouse(false),
        ]
        let data = try JSONEncoder().encode(actions)
        #expect(try JSONDecoder().decode([ProfileAction].self, from: data) == actions)
    }

    @Test func keyboardLightModeIsItsOwnSetting() throws {
        var profile = Profile(name: "P", actions: [.keyboardLight(.on(percent: 40))])
        profile.setAction(.keyboardLightMode(.breathing))
        profile.setAction(.keyboardLightMode(.typingGlow))
        #expect(profile.actions == [.keyboardLight(.on(percent: 40)), .keyboardLightMode(.typingGlow)])
        #expect(ProfileAction.keyboardLightMode(.breathing).variant != ProfileAction.keyboardLightMode(.typingGlow).variant)
        let data = try JSONEncoder().encode(ProfileAction.keyboardLightMode(.typingSpeed))
        #expect(try JSONDecoder().decode(ProfileAction.self, from: data) == .keyboardLightMode(.typingSpeed))
    }

    @Test func displayBrightnessIsItsOwnSetting() throws {
        var profile = Profile(name: "P", actions: [.volume(percent: 20), .displayBrightness(percent: 40)])
        profile.setAction(.displayBrightness(percent: 80))
        #expect(profile.actions == [.volume(percent: 20), .displayBrightness(percent: 80)])
        #expect(ProfileAction.displayBrightness(percent: 1).target == .displayBrightness)
        #expect(ProfileAction.displayBrightness(percent: 1).variant == ProfileAction.displayBrightness(percent: 99).variant)
        let data = try JSONEncoder().encode(ProfileAction.displayBrightness(percent: 55))
        #expect(try JSONDecoder().decode(ProfileAction.self, from: data) == .displayBrightness(percent: 55))
    }

    @Test func extensionSetAndAppearanceAreTheirOwnSettings() throws {
        var profile = Profile(name: "Work", actions: [.keyboardLight(.off)])
        profile.setAction(.extensionSet([.dictation, .meetings]))
        profile.setAction(.extensionSet([.clipboard]))
        profile.setAction(.appearance(ProfileAppearance(placement: "notch", notchVisibility: "always")))
        #expect(profile.actions.count == 3)
        #expect(profile.actions.contains(.extensionSet([.clipboard])))
        #expect(ProfileAction.extensionSet([]).applyOrder < ProfileAction.volume(percent: 1).applyOrder)
        #expect(ProfileAction.appearance(ProfileAppearance()).applyOrder == 0)
        let data = try JSONEncoder().encode(profile)
        #expect(try JSONDecoder().decode(Profile.self, from: data) == profile)
        #expect(ProfileAppearance().isEmpty)
        #expect(!ProfileAppearance(showsApps: false).isEmpty)
    }

    @Test func theAlwaysTriggerHoldsForEveryContext() {
        #expect(ProfileTrigger.always.matches(ProfileContext(isPluggedIn: true)))
        #expect(ProfileTrigger.always.kind == .always)
        #expect(ProfileTrigger.defaultValue(for: .always) == .always)
    }

    @Test func aDuplicateHasItsOwnIdAndIsOff() {
        let original = Profile(name: "Work", isEnabled: true, triggers: [.pluggedIn], actions: [.volume(percent: 10)])
        let copy = original.duplicated()
        #expect(copy.id != original.id)
        #expect(copy.isEnabled == false)
        #expect(copy.triggers == original.triggers && copy.actions == original.actions)
        #expect(copy.name.contains("Work"))
    }

    @Test func importedProfilesAreNewOffAndSafe() throws {
        let original = Profile(
            name: "Work", isEnabled: true, triggers: [.pluggedIn],
            actions: [.volume(percent: 300), .runShortcut("Do it"), .keepAwakeUntil(minuteOfDay: 5000), .displayBrightness(percent: -5)]
        )
        let data = try ProfileExchange.export([original])
        let imported = try ProfileExchange.importProfiles(from: data)
        let profile = try #require(imported.profiles.first)
        #expect(profile.id != original.id)
        #expect(profile.isEnabled == false)
        #expect(profile.actions == [.volume(percent: 100), .keepAwakeUntil(minuteOfDay: 1439), .displayBrightness(percent: 0)])
        #expect(imported.skippedShortcuts == 1)
    }

    @Test func anUnknownActionIsDroppedAndTheRestLoads() throws {
        let json = """
        {"format":"sysbar-profiles","version":1,"profiles":[{"name":"X","triggers":[{"pluggedIn":{}},{"fromTheFuture":{}}],
        "actions":[{"volume":{"percent":20}},{"teleport":{"_0":1}}]}]}
        """
        let imported = try ProfileExchange.importProfiles(from: Data(json.utf8))
        #expect(imported.profiles.first?.actions == [.volume(percent: 20)])
        #expect(imported.profiles.first?.triggers == [.pluggedIn])
        #expect(imported.skippedItems == 2)
    }

    @Test func notAProfileFileIsRefused() {
        #expect(throws: ProfileExchange.ImportError.notAProfileFile) {
            try ProfileExchange.importProfiles(from: Data("{\"hello\":1}".utf8))
        }
        #expect(throws: ProfileExchange.ImportError.newerVersion) {
            try ProfileExchange.importProfiles(from: Data("{\"format\":\"sysbar-profiles\",\"version\":99,\"profiles\":[]}".utf8))
        }
    }

    @Test func connectionsSoundAndScriptsAreSeparateSettings() throws {
        var profile = Profile(name: "P", actions: [.wifi(true), .bluetooth(false)])
        profile.setAction(.wifi(false))
        profile.setAction(.audioOutput(uid: "a", name: "Speakers"))
        profile.setAction(.audioOutput(uid: "b", name: "Headphones"))
        profile.setAction(.audioInput(uid: "m", name: "Mic"))
        profile.setAction(.runScripts(["say hi", "open -a Notes"]))
        #expect(profile.actions == [
            .wifi(false), .bluetooth(false), .audioOutput(uid: "b", name: "Headphones"),
            .audioInput(uid: "m", name: "Mic"), .runScripts(["say hi", "open -a Notes"]),
        ])
        #expect(ProfileAction.wifi(true).variant != ProfileAction.wifi(false).variant)
        #expect(ProfileAction.audioOutput(uid: "a", name: "x").variant != ProfileAction.audioOutput(uid: "b", name: "x").variant)
        let data = try JSONEncoder().encode(profile)
        #expect(try JSONDecoder().decode(Profile.self, from: data) == profile)
    }

    @Test func importRefusesScriptsAsItRefusesShortcuts() throws {
        let original = Profile(name: "P", actions: [.runScripts(["rm -rf ~"]), .runShortcut("S"), .wifi(true)])
        let imported = try ProfileExchange.importProfiles(from: ProfileExchange.export([original]))
        #expect(imported.profiles.first?.actions == [.wifi(true)])
        #expect(imported.skippedShortcuts == 2)
    }

    @Test func lowPowerAndDisplayRoutingAreSeparateSettings() throws {
        var profile = Profile(name: "P", actions: [.lowPowerMode(true), .mirrorDisplays(true)])
        profile.setAction(.lowPowerMode(false))
        profile.setAction(.mainDisplay(key: "builtin", name: "Built-in"))
        profile.setAction(.mainDisplay(key: "1-2-3", name: "SAMSUNG"))
        #expect(profile.actions == [.lowPowerMode(false), .mirrorDisplays(true), .mainDisplay(key: "1-2-3", name: "SAMSUNG")])
        #expect(ProfileAction.mainDisplay(key: "a", name: "x").variant != ProfileAction.mainDisplay(key: "b", name: "x").variant)
        #expect(ProfileAction.mirrorDisplays(true).applyOrder > ProfileAction.mainDisplay(key: "a", name: "x").applyOrder)
        let data = try JSONEncoder().encode(profile)
        #expect(try JSONDecoder().decode(Profile.self, from: data) == profile)
    }

    @Test func lowPowerModeIsReadFromPmsetOutput() {
        #expect(PowerManagementSetting.lowPowerMode(in: "System-wide power settings:\n lowpowermode         1\n sleep 1") == true)
        #expect(PowerManagementSetting.lowPowerMode(in: " lowpowermode 0") == false)
        #expect(PowerManagementSetting.lowPowerMode(in: " sleep 1") == nil)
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

    @Test func theStarterProfilesAreThreeDistinctDisabledExamples() {
        let examples = Profile.examples()
        #expect(examples.count == 3)
        #expect(Set(examples.map(\.id)).count == 3)
        #expect(examples.allSatisfy { !$0.isEnabled })
        #expect(examples.map(\.name) == ["Desk", "Night", "Battery"])
        #expect(examples.allSatisfy { !$0.isManual })
        #expect(examples[0].triggers == [.externalDisplayConnected])
        guard case .schedule(let night) = examples[1].triggers.first else {
            Issue.record("Night should use a schedule")
            return
        }
        #expect(night.startMinute == 23 * 60)
        #expect(night.endMinute == 7 * 60)
        #expect(examples[2].triggers == [.onBattery])
    }

    @Test func theStarterProfilesPickTheRightOneForTheMoment() throws {
        let examples = Profile.examples().map { profile in
            var copy = profile
            copy.isEnabled = true
            return copy
        }
        let calendar = utcCalendar()
        let night = calendar.date(from: DateComponents(year: 2026, month: 6, day: 15, hour: 23, minute: 30))!
        let day = calendar.date(from: DateComponents(year: 2026, month: 6, day: 15, hour: 12))!
        var engine = ProfileEngine()

        // With a display connected, Desk comes first, even at night.
        let desk = engine.evaluate(
            profiles: examples,
            context: ProfileContext(isPluggedIn: true, hasExternalDisplay: true, now: night, calendar: calendar)
        )
        #expect(desk.activated == examples[0].id)

        // At night without one, Night.
        let nightly = engine.evaluate(
            profiles: examples, context: ProfileContext(isPluggedIn: true, now: night, calendar: calendar)
        )
        #expect(nightly.activated == examples[1].id)

        // By day on battery, Battery; by day on the charger, none.
        let battery = engine.evaluate(
            profiles: examples, context: ProfileContext(isPluggedIn: false, now: day, calendar: calendar)
        )
        #expect(battery.activated == examples[2].id)
        let none = engine.evaluate(
            profiles: examples, context: ProfileContext(isPluggedIn: true, now: day, calendar: calendar)
        )
        #expect(none.activated == nil)
        #expect(none.deactivated == examples[2].id)
    }

    @Test func keepAwakeChoicesAreStable() {
        #expect(ProfileKeepAwake.allCases == [.off, .untilTurnedOff, .whilePluggedIn, .oneHour, .fourHours])
    }
}
