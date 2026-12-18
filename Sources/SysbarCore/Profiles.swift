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

    /// What "+ Add trigger" offers, in menu order.
    public enum Kind: String, CaseIterable, Sendable {
        case pluggedIn, onBattery, batteryBelow, batteryAbove, appOpen, schedule
        case externalDisplayConnected, externalDisplayDisconnected, idleAtLeast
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
    case keyboardLight(ProfileKeyboardLight)
    case fan(ProfileFan)
    case timer(ProfileTimer)
    /// Turns one of Sysbar's extensions on or off, by its setting in Extensions.
    case switchExtension(feature: FeatureID, isOn: Bool)
    case volume(percent: Int)
    case runShortcut(String)

    /// What an action controls, for the list and for the "+ Add action" menu.
    public enum Kind: String, CaseIterable, Sendable {
        case keepAwake, keyboardLight, fan, timer, extensionSwitch, volume, runShortcut
    }

    /// One setting an action controls. A profile keeps one action per target; extension switches
    /// are separate per extension, so a profile can turn several on or off.
    public enum Target: Hashable, Sendable {
        case keepAwake, keyboardLight, fan, timer, volume, runShortcut
        case extensionSwitch(FeatureID)
    }

    public var kind: Kind {
        switch self {
        case .keepAwake: .keepAwake
        case .keyboardLight: .keyboardLight
        case .fan: .fan
        case .timer: .timer
        case .switchExtension: .extensionSwitch
        case .volume: .volume
        case .runShortcut: .runShortcut
        }
    }

    public var target: Target {
        switch self {
        case .keepAwake: .keepAwake
        case .keyboardLight: .keyboardLight
        case .fan: .fan
        case .timer: .timer
        case .switchExtension(let feature, _): .extensionSwitch(feature)
        case .volume: .volume
        case .runShortcut: .runShortcut
        }
    }

    /// A new action of `kind`, with a sensible starting value.
    public static func defaultValue(for kind: Kind) -> ProfileAction {
        switch kind {
        case .keepAwake: .keepAwake(.untilTurnedOff)
        case .keyboardLight: .keyboardLight(.on(percent: 50))
        case .fan: .fan(.automatic)
        case .timer: .timer(.startFocus)
        case .extensionSwitch: .switchExtension(feature: .keyboardLight, isOn: true)
        case .volume: .volume(percent: 50)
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
    /// Five starter profiles for Profiles: an app trigger, a nightly schedule, a manual profile,
    /// and the two charger states last so the more specific profiles win while they match. They
    /// start switched off, so adding them changes nothing until the user turns one on.
    static func examples() -> [Profile] {
        [
            Profile(
                name: L("Coding"), isEnabled: false,
                triggers: [.appOpen(ProfileApp(bundleID: "com.apple.dt.Xcode", name: "Xcode"))],
                actions: [.keepAwake(.untilTurnedOff), .volume(percent: 30)]
            ),
            Profile(
                name: L("Night"), isEnabled: false,
                triggers: [.schedule(ProfileSchedule(
                    weekdays: Set(ProfileWeekday.allCases), startMinute: 23 * 60, endMinute: 7 * 60
                ))],
                actions: [.keyboardLight(.off), .volume(percent: 20)]
            ),
            Profile(
                name: L("Focus"), isEnabled: false,
                triggers: [],
                actions: [.keepAwake(.untilTurnedOff), .keyboardLight(.on(percent: 80))]
            ),
            Profile(
                name: L("Desk"), isEnabled: false,
                triggers: [.pluggedIn],
                actions: [.keepAwake(.whilePluggedIn), .keyboardLight(.on(percent: 70))]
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

/// Picks the one profile that is on: a manual override if one is set and still exists and is
/// enabled, otherwise the first enabled profile with triggers whose triggers match. It only
/// works out transitions; applying and undoing actions is the app's controller's job.
public struct ProfileEngine: Sendable {
    public private(set) var activeProfileID: UUID?
    public private(set) var manualProfileID: UUID?

    public init() {}

    /// The profile that should be on now, if any.
    public func winner(in profiles: [Profile], context: ProfileContext) -> UUID? {
        if let manualProfileID,
           profiles.contains(where: { $0.id == manualProfileID && $0.isEnabled }) {
            return manualProfileID
        }
        return profiles.first { $0.isEnabled && $0.matches(context) }?.id
    }

    /// Picks the profile that should be on now and reports the change. A manual override whose
    /// profile was deleted or disabled is dropped.
    @discardableResult
    public mutating func evaluate(profiles: [Profile], context: ProfileContext) -> ProfileTransition {
        if let manualProfileID,
           !profiles.contains(where: { $0.id == manualProfileID && $0.isEnabled }) {
            self.manualProfileID = nil
        }
        return move(to: winner(in: profiles, context: context))
    }

    /// Turns a profile on by hand (pass its id) or lets go of the manual override (pass nil).
    /// When the override is let go, a profile whose triggers match takes over at once.
    @discardableResult
    public mutating func setManual(
        _ id: UUID?, profiles: [Profile], context: ProfileContext
    ) -> ProfileTransition {
        if let id {
            if profiles.contains(where: { $0.id == id && $0.isEnabled }) { manualProfileID = id }
        } else {
            manualProfileID = nil
        }
        return evaluate(profiles: profiles, context: context)
    }

    /// Drops which profile is applied, keeping a manual override, so the same profile can be
    /// applied again with changed actions.
    @discardableResult
    public mutating func invalidateActive() -> ProfileTransition {
        let old = activeProfileID
        activeProfileID = nil
        return ProfileTransition(deactivated: old, activated: nil)
    }

    /// Ends the override and what is applied, as the feature is turned off or removed.
    @discardableResult
    public mutating func reset() -> ProfileTransition {
        manualProfileID = nil
        let old = activeProfileID
        activeProfileID = nil
        return ProfileTransition(deactivated: old, activated: nil)
    }

    private mutating func move(to target: UUID?) -> ProfileTransition {
        guard target != activeProfileID else { return .none }
        let old = activeProfileID
        activeProfileID = target
        return ProfileTransition(deactivated: old, activated: target)
    }
}
