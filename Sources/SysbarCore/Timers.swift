import Foundation

/// A stretch of time that can be paused: what was counted before the current run, and when the
/// current run began. Running clocks are stored as a start date, so they keep counting while Sysbar
/// is not running.
public struct TimerClock: Codable, Equatable, Sendable {
    public let counted: TimeInterval
    public let runningSince: Date?

    public init(counted: TimeInterval = 0, runningSince: Date? = nil) {
        self.counted = max(0, counted)
        self.runningSince = runningSince
    }

    public static func started(at now: Date) -> TimerClock { TimerClock(runningSince: now) }

    public var isRunning: Bool { runningSince != nil }

    public func elapsed(at now: Date) -> TimeInterval {
        counted + (runningSince.map { max(0, now.timeIntervalSince($0)) } ?? 0)
    }

    /// Stopped where it stood at `now`.
    public func pausing(at now: Date) -> TimerClock {
        isRunning ? TimerClock(counted: elapsed(at: now)) : self
    }

    public func resuming(at now: Date) -> TimerClock {
        isRunning ? self : TimerClock(counted: counted, runningSince: now)
    }

    /// The same clock with `seconds` more counted, as when time away is counted after all.
    public func adding(_ seconds: TimeInterval) -> TimerClock {
        TimerClock(counted: counted + seconds, runningSince: runningSince)
    }
}

/// The parts of a pomodoro cycle.
public enum FocusPhase: String, Codable, CaseIterable, Sendable {
    case focus, shortBreak, longBreak

    public var isBreak: Bool { self != .focus }
}

/// How long each part of the cycle lasts, in minutes, and how many focus rounds come before a long break.
public struct FocusPlan: Codable, Equatable, Sendable {
    public static let focusMinutes = [15, 20, 25, 30, 45, 50, 60, 90]
    public static let shortBreakMinutes = [3, 5, 10, 15]
    public static let longBreakMinutes = [10, 15, 20, 30]
    public static let roundChoices = [2, 3, 4, 5, 6]
    public static let standard = FocusPlan(focus: 25, shortBreak: 5, longBreak: 15, rounds: 4)

    public let focus: Int
    public let shortBreak: Int
    public let longBreak: Int
    public let rounds: Int

    /// Values that are not on offer fall back to the standard ones.
    public init(focus: Int, shortBreak: Int, longBreak: Int, rounds: Int) {
        self.focus = Self.focusMinutes.contains(focus) ? focus : 25
        self.shortBreak = Self.shortBreakMinutes.contains(shortBreak) ? shortBreak : 5
        self.longBreak = Self.longBreakMinutes.contains(longBreak) ? longBreak : 15
        self.rounds = Self.roundChoices.contains(rounds) ? rounds : 4
    }

    /// Ready-made lengths, picked on the Timers tab: the classic pomodoro, a longer one and a deep one.
    /// Their rounds are not theirs: picking one keeps the plan's.
    public static let presets = [
        FocusPlan(focus: 25, shortBreak: 5, longBreak: 15, rounds: 4),
        FocusPlan(focus: 50, shortBreak: 10, longBreak: 30, rounds: 4),
        FocusPlan(focus: 90, shortBreak: 15, longBreak: 30, rounds: 4),
    ]

    /// This plan with the preset's lengths and its own rounds.
    public func using(_ preset: FocusPlan) -> FocusPlan {
        FocusPlan(focus: preset.focus, shortBreak: preset.shortBreak, longBreak: preset.longBreak, rounds: rounds)
    }

    /// Whether the plan's lengths are the preset's, whatever its rounds.
    public func hasLengths(of preset: FocusPlan) -> Bool {
        focus == preset.focus && shortBreak == preset.shortBreak && longBreak == preset.longBreak
    }

    /// This plan with one length changed; a length not on offer becomes the standard one.
    public func with(focus: Int? = nil, shortBreak: Int? = nil) -> FocusPlan {
        FocusPlan(focus: focus ?? self.focus, shortBreak: shortBreak ?? self.shortBreak, longBreak: longBreak, rounds: rounds)
    }

    public func seconds(of phase: FocusPhase) -> TimeInterval {
        switch phase {
        case .focus: TimeInterval(focus * 60)
        case .shortBreak: TimeInterval(shortBreak * 60)
        case .longBreak: TimeInterval(longBreak * 60)
        }
    }
}

/// The pomodoro: which part of the cycle it is in, which round, and its clock. A part that has run its
/// time is `finished` and waits for the next one to be started, unless they start by themselves.
public struct FocusSession: Codable, Equatable, Sendable {
    public let phase: FocusPhase
    /// The focus round this part belongs to, from 1 to the plan's rounds.
    public let round: Int
    public let clock: TimerClock
    /// What the user is focusing on; may be empty.
    public let label: String
    public let finished: Bool

    public init(phase: FocusPhase = .focus, round: Int = 1, clock: TimerClock, label: String = "", finished: Bool = false) {
        self.phase = phase
        self.round = max(1, round)
        self.clock = clock
        self.label = label
        self.finished = finished
    }

    public static func starting(at now: Date, label: String = "") -> FocusSession {
        FocusSession(clock: .started(at: now), label: label)
    }

    public func remaining(at now: Date, plan: FocusPlan) -> TimeInterval {
        max(0, plan.seconds(of: phase) - clock.elapsed(at: now))
    }

    public func progress(at now: Date, plan: FocusPlan) -> Double {
        let total = plan.seconds(of: phase)
        return total > 0 ? min(1, clock.elapsed(at: now) / total) : 1
    }

    /// Has run its time but is not yet marked finished.
    public func isDue(at now: Date, plan: FocusPlan) -> Bool {
        !finished && clock.isRunning && remaining(at: now, plan: plan) <= 0
    }

    /// Stopped at its full length, waiting for the next part.
    public func finishing(plan: FocusPlan) -> FocusSession {
        FocusSession(phase: phase, round: round, clock: TimerClock(counted: plan.seconds(of: phase)), label: label, finished: true)
    }

    /// The part after this one, started at `now`: a break after focus (a long one after the last
    /// round), and the next round's focus after a break.
    public func next(at now: Date, plan: FocusPlan) -> FocusSession {
        switch phase {
        case .focus:
            let breakPhase: FocusPhase = round >= plan.rounds ? .longBreak : .shortBreak
            return FocusSession(phase: breakPhase, round: round, clock: .started(at: now), label: label)
        case .shortBreak:
            return FocusSession(phase: .focus, round: round + 1, clock: .started(at: now), label: label)
        case .longBreak:
            return FocusSession(phase: .focus, round: 1, clock: .started(at: now), label: label)
        }
    }

    public func with(clock: TimerClock) -> FocusSession {
        FocusSession(phase: phase, round: round, clock: clock, label: label, finished: finished)
    }
}

/// A named countdown, one of several that can run at once.
public struct Countdown: Codable, Equatable, Identifiable, Sendable {
    public static let quickMinutes = [1, 5, 10, 15, 30, 45, 60]
    /// Other lengths, in a menu beside the quick ones.
    public static let moreMinutes = [2, 3, 20, 25, 40, 90, 120, 180]
    /// The longest a countdown can be set to: a day.
    public static let maximumSeconds: TimeInterval = 24 * 3600

    public let id: UUID
    public let name: String
    public let duration: TimeInterval
    public let clock: TimerClock
    public let finished: Bool

    public init(id: UUID = UUID(), name: String, duration: TimeInterval, clock: TimerClock, finished: Bool = false) {
        self.id = id
        self.name = name
        self.duration = min(max(1, duration), Self.maximumSeconds)
        self.clock = clock
        self.finished = finished
    }

    public func remaining(at now: Date) -> TimeInterval { max(0, duration - clock.elapsed(at: now)) }

    public func progress(at now: Date) -> Double { min(1, clock.elapsed(at: now) / duration) }

    public func isDue(at now: Date) -> Bool { !finished && clock.isRunning && remaining(at: now) <= 0 }

    public func finishing() -> Countdown {
        Countdown(id: id, name: name, duration: duration, clock: TimerClock(counted: duration), finished: true)
    }

    /// `seconds` more to go; a finished countdown starts running again for them.
    public func extended(by seconds: TimeInterval, at now: Date) -> Countdown {
        guard finished else { return Countdown(id: id, name: name, duration: duration + seconds, clock: clock) }
        return Countdown(id: id, name: name, duration: seconds, clock: .started(at: now))
    }

    public func with(clock: TimerClock) -> Countdown {
        Countdown(id: id, name: name, duration: duration, clock: clock, finished: finished)
    }
}

/// A stopwatch with laps, each stored as the elapsed time it was taken at.
public struct Stopwatch: Codable, Equatable, Sendable {
    public let clock: TimerClock
    public let laps: [TimeInterval]

    public init(clock: TimerClock, laps: [TimeInterval] = []) {
        self.clock = clock
        self.laps = laps
    }

    public func lapping(at now: Date) -> Stopwatch {
        Stopwatch(clock: clock, laps: laps + [clock.elapsed(at: now)])
    }

    /// Each lap's own length, newest first.
    public var lapLengths: [TimeInterval] {
        zip(laps, [0] + laps).map { $0 - $1 }.reversed()
    }

    public func with(clock: TimerClock) -> Stopwatch { Stopwatch(clock: clock, laps: laps) }
}

/// Focus done on one day.
public struct FocusTally: Codable, Equatable, Sendable {
    public let day: Date
    public let rounds: Int
    public let seconds: TimeInterval

    public init(day: Date, rounds: Int = 0, seconds: TimeInterval = 0) {
        self.day = day
        self.rounds = rounds
        self.seconds = seconds
    }

    /// The tally for the day `now` is in: this one, or a fresh one after midnight.
    public func current(at now: Date, calendar: Calendar = .current) -> FocusTally {
        calendar.isDate(day, inSameDayAs: now) ? self : FocusTally(day: calendar.startOfDay(for: now))
    }

    public func adding(round: Bool, seconds more: TimeInterval, at now: Date, calendar: Calendar = .current) -> FocusTally {
        let today = current(at: now, calendar: calendar)
        return FocusTally(day: today.day, rounds: today.rounds + (round ? 1 : 0), seconds: today.seconds + max(0, more))
    }
}

/// Something that ran its time.
public enum TimerEnd: Equatable, Sendable {
    case focus(FocusSession)
    case countdown(Countdown)
}

/// Time away from the Mac: since when, and which clocks it paused.
public struct TimerAway: Codable, Equatable, Sendable {
    public let since: Date
    public let pausedFocus: Bool
    public let pausedStopwatch: Bool

    public init(since: Date, pausedFocus: Bool, pausedStopwatch: Bool) {
        self.since = since
        self.pausedFocus = pausedFocus
        self.pausedStopwatch = pausedStopwatch
    }
}

/// Every timer at once: the pomodoro, the countdowns and the stopwatch, and today's focus.
public struct TimerBoard: Codable, Equatable, Sendable {
    public let focus: FocusSession?
    public let countdowns: [Countdown]
    public let stopwatch: Stopwatch?
    public let tally: FocusTally
    public let away: TimerAway?

    public init(
        focus: FocusSession? = nil, countdowns: [Countdown] = [], stopwatch: Stopwatch? = nil,
        tally: FocusTally = FocusTally(day: .distantPast), away: TimerAway? = nil
    ) {
        self.focus = focus
        self.countdowns = countdowns
        self.stopwatch = stopwatch
        self.tally = tally
        self.away = away
    }

    /// Anything is counting, so the clock has to tick.
    public var isRunning: Bool {
        focus?.clock.isRunning == true || stopwatch?.clock.isRunning == true || countdowns.contains { $0.clock.isRunning }
    }

    /// Nothing is shown at all: no timer running, paused or waiting to be acknowledged.
    public var isEmpty: Bool { focus == nil && countdowns.isEmpty && stopwatch == nil }

    /// A copy with the given parts replaced; `.some(nil)` clears an optional part.
    public func with(
        focus: FocusSession?? = .none, countdowns: [Countdown]? = nil, stopwatch: Stopwatch?? = .none,
        tally: FocusTally? = nil, away: TimerAway?? = .none
    ) -> TimerBoard {
        TimerBoard(
            focus: focus ?? self.focus, countdowns: countdowns ?? self.countdowns,
            stopwatch: stopwatch ?? self.stopwatch, tally: tally ?? self.tally, away: away ?? self.away
        )
    }

    /// Marks what has run its time as finished, and says what that was. With `autoAdvance` the
    /// pomodoro moves straight on to its next part instead of waiting. A focus round that ends is
    /// added to today's tally.
    public func settling(at now: Date, plan: FocusPlan, autoAdvance: Bool) -> (board: TimerBoard, ended: [TimerEnd]) {
        var ended: [TimerEnd] = []
        var focus = self.focus
        var tally = self.tally.current(at: now)
        if let session = focus, session.isDue(at: now, plan: plan) {
            ended.append(.focus(session))
            if session.phase == .focus {
                tally = tally.adding(round: true, seconds: plan.seconds(of: .focus), at: now)
            }
            // The next part starts when this one ended, not when that was noticed; after a long gap, such
            // as the Mac sleeping, it starts now instead, so one wake does not run through several parts.
            let endedAt = now.addingTimeInterval(plan.seconds(of: session.phase) - session.clock.elapsed(at: now))
            let nextStart = now.timeIntervalSince(endedAt) > Self.catchUpSeconds ? now : endedAt
            focus = autoAdvance ? session.next(at: nextStart, plan: plan) : session.finishing(plan: plan)
        }
        let countdowns = countdowns.map { countdown -> Countdown in
            guard countdown.isDue(at: now) else { return countdown }
            ended.append(.countdown(countdown))
            return countdown.finishing()
        }
        return (with(focus: .some(focus), countdowns: countdowns, tally: tally), ended)
    }

    /// How late a part that ended may be noticed and still have the next one start when it ended.
    static let catchUpSeconds: TimeInterval = 60

    /// Nobody has touched the Mac since `since`: the pomodoro's focus and the stopwatch stop where
    /// they stood then. Breaks and countdowns go on. Already away, a focus round that has started
    /// since (after a break, by itself) stops too, at its start.
    public func pausingForAway(since: Date, at now: Date) -> TimerBoard {
        let at = min(away?.since ?? since, now)
        let pausedFocus = focus.flatMap { $0.phase == .focus && $0.clock.isRunning && !$0.finished ? $0 : nil }
        let pausedStopwatch = stopwatch.flatMap { $0.clock.isRunning ? $0 : nil }
        guard pausedFocus != nil || pausedStopwatch != nil else { return self }
        func paused(_ clock: TimerClock) -> TimerClock { clock.pausing(at: max(at, clock.runningSince ?? at)) }
        return with(
            focus: .some(pausedFocus.map { $0.with(clock: paused($0.clock)) } ?? focus),
            stopwatch: .some(pausedStopwatch.map { $0.with(clock: paused($0.clock)) } ?? stopwatch),
            away: .some(TimerAway(
                since: at, pausedFocus: pausedFocus != nil || away?.pausedFocus == true,
                pausedStopwatch: pausedStopwatch != nil || away?.pausedStopwatch == true
            ))
        )
    }

    /// Back at the Mac: what was paused runs again. With `counting`, the time away counts as if
    /// nothing had paused.
    public func returning(at now: Date, counting: Bool) -> TimerBoard {
        guard let away else { return self }
        let gone = counting ? max(0, now.timeIntervalSince(away.since)) : 0
        func resumed(_ clock: TimerClock) -> TimerClock { clock.adding(gone).resuming(at: now) }
        return with(
            focus: .some(away.pausedFocus ? focus.map { $0.with(clock: resumed($0.clock)) } : focus),
            stopwatch: .some(away.pausedStopwatch ? stopwatch.map { $0.with(clock: resumed($0.clock)) } : stopwatch),
            away: .some(nil)
        )
    }

    /// The board as it is read back after Sysbar starts again: time away is not carried over, and
    /// what it paused runs again from where it stopped.
    public func restored(at now: Date) -> TimerBoard {
        away == nil ? self : returning(at: now, counting: false)
    }
}

/// How the timers read: "4:05", "18:42", "1:02:03".
public enum TimerText {
    /// Remaining time rounds up, so a countdown never shows 0:00 while it still runs.
    public static func remaining(_ seconds: TimeInterval) -> String { clock(Int(seconds.rounded(.up))) }

    public static func elapsed(_ seconds: TimeInterval) -> String { clock(Int(seconds.rounded(.down))) }

    /// A stopwatch with tenths: "0:07.4", "12:03.9".
    public static func precise(_ seconds: TimeInterval) -> String {
        let tenths = Int((max(0, seconds) * 10).rounded(.down))
        return "\(clock(tenths / 10)).\(tenths % 10)"
    }

    private static func clock(_ total: Int) -> String {
        let total = max(0, total)
        let hours = total / 3600, minutes = total / 60 % 60, seconds = total % 60
        let tail = String(format: "%02d", seconds)
        return hours > 0 ? "\(hours):\(String(format: "%02d", minutes)):\(tail)" : "\(minutes):\(tail)"
    }
}

/// When the Mac counts as left alone, for pausing the timers.
public enum TimerAwayPolicy {
    public static let minuteChoices = [1, 2, 5, 10]
    public static let defaultMinutes = 2

    public static func normalizedMinutes(_ stored: Int?) -> Int {
        stored.flatMap { minuteChoices.contains($0) ? $0 : nil } ?? defaultMinutes
    }

    public static func isAway(idleSeconds: TimeInterval, minutes: Int) -> Bool {
        idleSeconds >= TimeInterval(minutes * 60)
    }
}

/// When the timers get an item of their own in the menu bar, beside Sysbar's.
public enum TimerMenuBarItem: String, CaseIterable, Sendable {
    case whileRunning, always, never

    public func isShown(hasTimers: Bool) -> Bool {
        switch self {
        case .whileRunning: hasTimers
        case .always: true
        case .never: false
        }
    }
}

/// The sounds a timer can end with: macOS's own alert sounds, by name.
public enum TimerSound {
    public static let standard = "Glass"
    public static let choices = ["Glass", "Blow", "Bottle", "Funk", "Hero", "Ping", "Pop", "Purr", "Submarine", "Tink"]
}
