import Foundation

// MARK: - Model

/// One weekday, numbered as `Calendar.weekday` numbers them: 1 is Sunday, 7 is Saturday.
public enum ProfileWeekday: Int, CaseIterable, Codable, Equatable, Hashable, Sendable {
    case sunday = 1, monday, tuesday, wednesday, thursday, friday, saturday

    /// The weekdays in the order the current calendar shows them, starting on its first day.
    public static func ordered(for calendar: Calendar) -> [ProfileWeekday] {
        let first = calendar.firstWeekday
        let raw = (0..<7).map { ((first - 1 + $0) % 7) + 1 }
        return raw.compactMap(ProfileWeekday.init(rawValue:))
    }
}

/// A time window on chosen weekdays. Minutes are counted from midnight, 0 to 1439. An end before
/// the start wraps past midnight into the next day; a start and end at the same minute is the
/// whole day.
public struct ProfileSchedule: Codable, Equatable, Sendable {
    public var weekdays: Set<ProfileWeekday>
    public var startMinute: Int
    public var endMinute: Int

    public static let minuteRange = 0...1439
    public static let defaultStart = 9 * 60
    public static let defaultEnd = 18 * 60

    public init(
        weekdays: Set<ProfileWeekday> = Set(ProfileWeekday.allCases),
        startMinute: Int = ProfileSchedule.defaultStart,
        endMinute: Int = ProfileSchedule.defaultEnd
    ) {
        self.weekdays = weekdays
        self.startMinute = min(max(startMinute, Self.minuteRange.lowerBound), Self.minuteRange.upperBound)
        self.endMinute = min(max(endMinute, Self.minuteRange.lowerBound), Self.minuteRange.upperBound)
    }

    /// How many minutes the window lasts: 1440 for a whole day, otherwise at most 1439.
    public var durationMinutes: Int {
        startMinute == endMinute ? 1440 : (endMinute - startMinute + 1440) % 1440
    }

    /// Whether `now` falls inside the window in `calendar`'s time zone. Yesterday is looked at
    /// too, so a window that wraps past midnight still matches after midnight on the next day.
    public func matches(now: Date, calendar: Calendar = .current) -> Bool {
        guard !weekdays.isEmpty else { return false }
        // The same start and end means the whole day; matching it as a window from midnight keeps
        // times before that minute inside it.
        let allDay = startMinute == endMinute
        let start = allDay ? 0 : startMinute
        let duration = allDay ? 1440 : (endMinute - start + 1440) % 1440
        for dayOffset in [0, -1] {
            let day = dayOffset == 0 ? now : (calendar.date(byAdding: .day, value: -1, to: now) ?? now)
            let parts = calendar.dateComponents([.weekday, .hour, .minute], from: day)
            guard let raw = parts.weekday, let weekday = ProfileWeekday(rawValue: raw),
                  weekdays.contains(weekday), let hour = parts.hour, let minute = parts.minute
            else { continue }
            let elapsed = (dayOffset == 0 ? 0 : 1440) + hour * 60 + minute - start
            if elapsed >= 0, elapsed < duration { return true }
        }
        return false
    }

    /// The next moment the window starts, strictly after `now`; nil when no weekday is chosen.
    public func nextStart(after now: Date, calendar: Calendar = .current) -> Date? {
        guard !weekdays.isEmpty else { return nil }
        for dayOffset in 0..<8 {
            guard let day = calendar.date(byAdding: .day, value: dayOffset, to: calendar.startOfDay(for: now)) else { continue }
            let weekdayRaw = calendar.component(.weekday, from: day)
            guard let weekday = ProfileWeekday(rawValue: weekdayRaw), weekdays.contains(weekday) else { continue }
            guard let candidate = calendar.date(byAdding: .minute, value: startMinute, to: day) else { continue }
            if candidate > now { return candidate }
        }
        return nil
    }
}

/// An app, remembered by its bundle identifier and its name for display.
public struct ProfileApp: Codable, Equatable, Hashable, Sendable {
    public var bundleID: String
    public var name: String

    public init(bundleID: String, name: String) {
        self.bundleID = bundleID
        self.name = name
    }

    public var isValid: Bool { !bundleID.isEmpty }
}

/// When a profile turns on. Every trigger is a condition on the Mac's state; a profile with
/// several triggers turns on while any of them is true.
public enum ProfileTrigger: Codable, Equatable, Sendable {
    case pluggedIn
    case onBattery
    case batteryBelow(percent: Int)
    case batteryAbove(percent: Int)
    case appOpen(ProfileApp)
    case schedule(ProfileSchedule)
    case externalDisplayConnected
    case externalDisplayDisconnected
    case idleAtLeast(minutes: Int)
    /// Holds all the time: a profile that is on when no profile above it is, such as a Personal one.
    case always

    /// What "+ Add trigger" offers, in menu order.
    public enum Kind: String, CaseIterable, Sendable {
        case pluggedIn, onBattery, batteryBelow, batteryAbove, appOpen, schedule
        case externalDisplayConnected, externalDisplayDisconnected, idleAtLeast, always
    }

    public var kind: Kind {
        switch self {
        case .pluggedIn: .pluggedIn
        case .onBattery: .onBattery
        case .batteryBelow: .batteryBelow
        case .batteryAbove: .batteryAbove
        case .appOpen: .appOpen
        case .schedule: .schedule
        case .externalDisplayConnected: .externalDisplayConnected
        case .externalDisplayDisconnected: .externalDisplayDisconnected
        case .idleAtLeast: .idleAtLeast
        case .always: .always
        }
    }

    public static let batteryPercentChoices = Array(stride(from: 5, through: 95, by: 5))
    public static let idleMinuteChoices = [1, 5, 10, 15, 30, 60]

    /// A new trigger of `kind`, with a usable starting value.
    public static func defaultValue(for kind: Kind) -> ProfileTrigger {
        switch kind {
        case .pluggedIn: .pluggedIn
        case .onBattery: .onBattery
        case .batteryBelow: .batteryBelow(percent: 20)
        case .batteryAbove: .batteryAbove(percent: 80)
        case .appOpen: .appOpen(ProfileApp(bundleID: "", name: ""))
        case .schedule: .schedule(ProfileSchedule())
        case .externalDisplayConnected: .externalDisplayConnected
        case .externalDisplayDisconnected: .externalDisplayDisconnected
        case .idleAtLeast: .idleAtLeast(minutes: 5)
        case .always: .always
        }
    }

    /// Whether the Mac looks like this now.
    public func matches(_ context: ProfileContext) -> Bool {
        switch self {
        case .pluggedIn:
            context.isPluggedIn
        case .onBattery:
            !context.isPluggedIn
        case .batteryBelow(let percent):
            context.batteryPercent.map { $0 <= percent } ?? false
        case .batteryAbove(let percent):
            context.batteryPercent.map { $0 >= percent } ?? false
        case .appOpen(let app):
            app.isValid && context.runningApps.contains(app.bundleID)
        case .schedule(let schedule):
            schedule.matches(now: context.now, calendar: context.calendar)
        case .externalDisplayConnected:
            context.hasExternalDisplay
        case .externalDisplayDisconnected:
            !context.hasExternalDisplay
        case .always:
            true
        case .idleAtLeast(let minutes):
            context.idleSeconds >= Double(max(1, minutes)) * 60
        }
    }
}

/// What a profile changes while it is on.
public enum ProfileKeepAwake: String, Codable, CaseIterable, Sendable {
    case off
    case untilTurnedOff
    case whilePluggedIn
    case oneHour
    case fourHours
}

public enum ProfileKeyboardLight: Codable, Equatable, Sendable {
    case off
    case on(percent: Int)
}

/// What the fans do while a profile is on: macOS's automatic control or a speed set by hand.
/// Manual speeds go through the helper, like the fans' own page.
public enum ProfileFan: Codable, Equatable, Sendable {
    case automatic
    case manual(percent: Int)
}

/// What a profile does to the Timers extension.
public enum ProfileTimer: String, Codable, CaseIterable, Sendable {
    case startFocus
    case stopFocus
}

public enum ProfileAction: Codable, Equatable, Sendable {
    case keepAwake(ProfileKeepAwake)
    /// Keep awake until the next time the clock shows this minute of the day.
    case keepAwakeUntil(minuteOfDay: Int)
    /// Keep awake while this app is open.
    case keepAwakeWhileApp(ProfileApp)
    /// Whether keep awake moves the mouse while the Mac is left alone.
    case keepAwakeMovesMouse(Bool)
    case keyboardLight(ProfileKeyboardLight)
    /// What drives the keyboard light: manual, off when idle, typing glow, breathing, typing speed.
    case keyboardLightMode(KeyboardLightMode)
    case fan(ProfileFan)
    case timer(ProfileTimer)
    /// Turns one of Sysbar's extensions on or off. No longer offered: profiles use what extensions
    /// can do, not their switches. Kept so profiles saved with it still load.
    case switchExtension(feature: FeatureID, isOn: Bool)
    /// Exactly these extensions are on, and every other one that can be switched is off.
    case extensionSet(Set<FeatureID>)
    /// The look of the notch or menu bar and whether the apps list shows.
    case appearance(ProfileAppearance)
    case volume(percent: Int)
    /// The built-in display's brightness.
    case displayBrightness(percent: Int)
    case wifi(Bool)
    case bluetooth(Bool)
    /// Low Power Mode, set through Sysbar's helper because macOS only lets an administrator change it.
    case lowPowerMode(Bool)
    /// Whether the other displays mirror the main one.
    case mirrorDisplays(Bool)
    /// Which display is the main one, named by a key that survives unplugging, with the name it had.
    case mainDisplay(key: String, name: String)
    /// The sound output or input, named by its stable id, with the name it had when it was chosen.
    case audioOutput(uid: String, name: String)
    case audioInput(uid: String, name: String)
    case runShortcut(String)
    /// Commands or script files, run in order by the shell when the profile turns on; not undone.
    case runScripts([String])

    /// What an action controls, for the list and for the "+ Add action" menu.
    public enum Kind: String, CaseIterable, Sendable {
        case keepAwake, keepAwakeUntil, keepAwakeWhileApp, keepAwakeMovesMouse
        case keyboardLight, keyboardLightMode, fan, timer, extensionSwitch, extensionSet, appearance, volume, displayBrightness
        case wifi, bluetooth, lowPowerMode, mirrorDisplays, mainDisplay, audioOutput, audioInput, runShortcut, runScripts
    }

    /// One setting an action controls. A profile keeps one action per target; extension switches
    /// are separate per extension, so a profile can turn several on or off.
    public enum Target: Hashable, Sendable {
        case keepAwake, keepAwakeMouse, keyboardLight, keyboardLightMode, fan, timer, volume, extensionSet, appearance, displayBrightness
        case wifi, bluetooth, lowPowerMode, mirrorDisplays, mainDisplay, audioOutput, audioInput, runShortcut, runScripts
        case extensionSwitch(FeatureID)
    }

    public var kind: Kind {
        switch self {
        case .keepAwake: .keepAwake
        case .keepAwakeUntil: .keepAwakeUntil
        case .keepAwakeWhileApp: .keepAwakeWhileApp
        case .keepAwakeMovesMouse: .keepAwakeMovesMouse
        case .keyboardLight: .keyboardLight
        case .keyboardLightMode: .keyboardLightMode
        case .fan: .fan
        case .timer: .timer
        case .switchExtension: .extensionSwitch
        case .extensionSet: .extensionSet
        case .appearance: .appearance
        case .volume: .volume
        case .displayBrightness: .displayBrightness
        case .wifi: .wifi
        case .bluetooth: .bluetooth
        case .lowPowerMode: .lowPowerMode
        case .mirrorDisplays: .mirrorDisplays
        case .mainDisplay: .mainDisplay
        case .audioOutput: .audioOutput
        case .audioInput: .audioInput
        case .runScripts: .runScripts
        case .runShortcut: .runShortcut
        }
    }

    public var target: Target {
        switch self {
        case .keepAwake, .keepAwakeUntil, .keepAwakeWhileApp: .keepAwake
        case .keepAwakeMovesMouse: .keepAwakeMouse
        case .keyboardLight: .keyboardLight
        case .keyboardLightMode: .keyboardLightMode
        case .fan: .fan
        case .timer: .timer
        case .switchExtension(let feature, _): .extensionSwitch(feature)
        case .extensionSet: .extensionSet
        case .appearance: .appearance
        case .volume: .volume
        case .displayBrightness: .displayBrightness
        case .wifi: .wifi
        case .bluetooth: .bluetooth
        case .lowPowerMode: .lowPowerMode
        case .mirrorDisplays: .mirrorDisplays
        case .mainDisplay: .mainDisplay
        case .audioOutput: .audioOutput
        case .audioInput: .audioInput
        case .runScripts: .runScripts
        case .runShortcut: .runShortcut
        }
    }

    /// Which way of using a setting this action is, ignoring its number or app: the picker marks a
    /// way as added only when the profile uses that way, and choosing another way replaces it.
    public var variant: String {
        switch self {
        case .keepAwake(let choice): "keepAwake.\(choice.rawValue)"
        case .keepAwakeUntil: "keepAwake.until"
        case .keepAwakeWhileApp: "keepAwake.app"
        case .keepAwakeMovesMouse(let isOn): "keepAwake.mouse.\(isOn)"
        case .keyboardLight(.off): "keyboardLight.off"
        case .keyboardLight(.on): "keyboardLight.on"
        case .keyboardLightMode(let mode): "keyboardLight.mode.\(mode.rawValue)"
        case .fan(.automatic): "fan.automatic"
        case .fan(.manual): "fan.manual"
        case .timer(let timer): "timer.\(timer.rawValue)"
        case .switchExtension(let feature, let isOn): "extension.\(feature.rawValue).\(isOn)"
        case .extensionSet: "extensions"
        case .appearance: "appearance"
        case .volume: "volume"
        case .displayBrightness: "display.brightness"
        case .wifi(let isOn): "wifi.\(isOn)"
        case .bluetooth(let isOn): "bluetooth.\(isOn)"
        case .lowPowerMode(let isOn): "lowPower.\(isOn)"
        case .mirrorDisplays(let isOn): "mirror.\(isOn)"
        case .mainDisplay(let key, _): "mainDisplay.\(key)"
        case .audioOutput(let uid, _): "audioOutput.\(uid)"
        case .audioInput(let uid, _): "audioInput.\(uid)"
        case .runScripts: "runScripts"
        case .runShortcut: "runShortcut"
        }
    }

    /// A new action of `kind`, with a sensible starting value.
    public static func defaultValue(for kind: Kind) -> ProfileAction {
        switch kind {
        case .keepAwake: .keepAwake(.untilTurnedOff)
        case .keepAwakeUntil: .keepAwakeUntil(minuteOfDay: 22 * 60)
        case .keepAwakeWhileApp: .keepAwakeWhileApp(ProfileApp(bundleID: "", name: ""))
        case .keepAwakeMovesMouse: .keepAwakeMovesMouse(true)
        case .keyboardLight: .keyboardLight(.on(percent: 50))
        case .keyboardLightMode: .keyboardLightMode(.breathing)
        case .fan: .fan(.automatic)
        case .timer: .timer(.startFocus)
        case .extensionSwitch: .switchExtension(feature: .keyboardLight, isOn: true)
        case .extensionSet: .extensionSet([.clipboard])
        case .appearance: .appearance(ProfileAppearance())
        case .volume: .volume(percent: 50)
        case .displayBrightness: .displayBrightness(percent: 70)
        case .wifi: .wifi(true)
        case .bluetooth: .bluetooth(true)
        case .lowPowerMode: .lowPowerMode(true)
        case .mirrorDisplays: .mirrorDisplays(true)
        case .mainDisplay: .mainDisplay(key: "builtin", name: "")
        case .audioOutput: .audioOutput(uid: "", name: "")
        case .audioInput: .audioInput(uid: "", name: "")
        case .runScripts: .runScripts([])
        case .runShortcut: .runShortcut("")
        }
    }
}

/// A named bundle of triggers and actions.
public struct Profile: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var isEnabled: Bool
    public var triggers: [ProfileTrigger]
    public var actions: [ProfileAction]

    public init(
        id: UUID = UUID(), name: String, isEnabled: Bool = true,
        triggers: [ProfileTrigger] = [], actions: [ProfileAction] = []
    ) {
        self.id = id
        self.name = name
        self.isEnabled = isEnabled
        self.triggers = triggers
        self.actions = actions
    }

    /// With no triggers it turns on and off only by hand.
    public var isManual: Bool { triggers.isEmpty }

    /// Whether any trigger holds now.
    public func matches(_ context: ProfileContext) -> Bool {
        triggers.contains { $0.matches(context) }
    }

    /// The first trigger holding now, for showing why the profile is on.
    public func matchingTrigger(in context: ProfileContext) -> ProfileTrigger? {
        triggers.first { $0.matches(context) }
    }

    /// Adds an action, replacing an existing one that controls the same setting.
    public mutating func setAction(_ action: ProfileAction) {
        if let index = actions.firstIndex(where: { $0.target == action.target }) {
            actions[index] = action
        } else {
            actions.append(action)
        }
    }

    /// Keeps display names and default values tidy when read back from storage.
    public func normalized() -> Profile {
        var copy = self
        copy.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return copy
    }
}

public extension Profile {
    /// Three starter profiles that need nothing installed: an external display, a nightly
    /// schedule and the battery. They start switched off, so adding them changes nothing until
    /// the user turns one on.
    static func examples() -> [Profile] {
        [
            Profile(
                name: L("Desk"), isEnabled: false,
                triggers: [.externalDisplayConnected],
                actions: [.keepAwake(.untilTurnedOff), .keyboardLight(.on(percent: 70))]
            ),
            Profile(
                name: L("Night"), isEnabled: false,
                triggers: [.schedule(ProfileSchedule(
                    weekdays: Set(ProfileWeekday.allCases), startMinute: 23 * 60, endMinute: 7 * 60
                ))],
                actions: [.keyboardLight(.off), .volume(percent: 20)]
            ),
            Profile(
                name: L("Battery"), isEnabled: false,
                triggers: [.onBattery],
                actions: [.keepAwake(.off), .keyboardLight(.off)]
            ),
        ]
    }
}

// MARK: - Context and engine

/// What the Mac looks like at one moment, for matching triggers.
public struct ProfileContext: Equatable, Sendable {
    /// External power is connected. On a Mac without a battery this is true.
    public var isPluggedIn: Bool
    /// Charge, 0 to 100; nil on a Mac without a battery.
    public var batteryPercent: Int?
    /// Bundle identifiers of the running apps.
    public var runningApps: Set<String>
    public var hasExternalDisplay: Bool
    public var idleSeconds: Double
    public var now: Date
    public var calendar: Calendar

    public init(
        isPluggedIn: Bool = true, batteryPercent: Int? = nil, runningApps: Set<String> = [],
        hasExternalDisplay: Bool = false, idleSeconds: Double = 0, now: Date = Date(),
        calendar: Calendar = .current
    ) {
        self.isPluggedIn = isPluggedIn
        self.batteryPercent = batteryPercent
        self.runningApps = runningApps
        self.hasExternalDisplay = hasExternalDisplay
        self.idleSeconds = idleSeconds
        self.now = now
        self.calendar = calendar
    }
}

/// Which profile changed between two moments: the one that stopped applying and the one that
/// applies now. Either may be nil.
public struct ProfileTransition: Equatable, Sendable {
    public var deactivated: UUID?
    public var activated: UUID?

    public static let none = ProfileTransition()

    public init(deactivated: UUID? = nil, activated: UUID? = nil) {
        self.deactivated = deactivated
        self.activated = activated
    }

    public var isChanged: Bool { deactivated != nil || activated != nil }
}

/// Picks the one profile that is on: the first enabled profile whose triggers match. It only
/// works out transitions; applying and undoing actions is the app's controller's job.
public struct ProfileEngine: Sendable {
    public private(set) var activeProfileID: UUID?
    /// A profile chosen by hand, and the profile the triggers wanted when it was chosen.
    private var pin: (id: UUID, automatic: UUID?)?

    public init() {}

    /// The profile the triggers alone pick: the first enabled one whose triggers match. A profile
    /// without triggers never matches.
    public func automaticWinner(in profiles: [Profile], context: ProfileContext) -> UUID? {
        profiles.first { $0.isEnabled && $0.matches(context) }?.id
    }

    /// The profile that should be on now, if any: the one chosen by hand while the triggers still
    /// pick what they picked then, otherwise the automatic winner.
    public func winner(in profiles: [Profile], context: ProfileContext) -> UUID? {
        let automatic = automaticWinner(in: profiles, context: context)
        if let pin, pin.automatic == automatic, profiles.contains(where: { $0.id == pin.id && $0.isEnabled }) {
            return pin.id
        }
        return automatic
    }

    public func isPinned(_ id: UUID) -> Bool { pin?.id == id }

    /// Picks the profile that should be on now and reports the change.
    @discardableResult
    public mutating func evaluate(profiles: [Profile], context: ProfileContext) -> ProfileTransition {
        let target = winner(in: profiles, context: context)
        if let pin, pin.id != target { self.pin = nil }
        return move(to: target)
    }

    /// Turns a profile on by hand, even when its triggers do not hold. It stays on until the
    /// triggers pick a different profile, another is chosen, or `unpin` is called.
    @discardableResult
    public mutating func pin(_ id: UUID, profiles: [Profile], context: ProfileContext) -> ProfileTransition {
        guard profiles.contains(where: { $0.id == id && $0.isEnabled }) else { return .none }
        pin = (id, automaticWinner(in: profiles, context: context))
        return move(to: id)
    }

    /// Lets the triggers choose again.
    @discardableResult
    public mutating func unpin(profiles: [Profile], context: ProfileContext) -> ProfileTransition {
        pin = nil
        return move(to: automaticWinner(in: profiles, context: context))
    }

    /// Drops which profile is applied so the same profile can be applied again with changed
    /// actions or triggers.
    @discardableResult
    public mutating func invalidateActive() -> ProfileTransition {
        let old = activeProfileID
        activeProfileID = nil
        return ProfileTransition(deactivated: old, activated: nil)
    }

    /// Ends what is applied, as Sysbar quits.
    @discardableResult
    public mutating func reset() -> ProfileTransition {
        let old = activeProfileID
        activeProfileID = nil
        pin = nil
        return ProfileTransition(deactivated: old, activated: nil)
    }

    private mutating func move(to target: UUID?) -> ProfileTransition {
        guard target != activeProfileID else { return .none }
        let old = activeProfileID
        activeProfileID = target
        return ProfileTransition(deactivated: old, activated: target)
    }
}
