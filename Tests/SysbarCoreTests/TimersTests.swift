import Foundation
import Testing

@testable import SysbarCore

private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
private func at(_ seconds: TimeInterval) -> Date { start.addingTimeInterval(seconds) }
private let plan = FocusPlan.standard

@Suite("Timer clock")
struct TimerClockTests {
    @Test("counts while running and holds while paused")
    func pauseAndResume() {
        let clock = TimerClock.started(at: start)
        #expect(clock.elapsed(at: at(90)) == 90)
        let paused = clock.pausing(at: at(90))
        #expect(paused.elapsed(at: at(500)) == 90)
        #expect(paused.resuming(at: at(500)).elapsed(at: at(510)) == 100)
    }

    @Test("time before the start counts as nothing")
    func neverNegative() {
        #expect(TimerClock.started(at: start).elapsed(at: at(-5)) == 0)
    }
}

@Suite("Focus plan")
struct FocusPlanTests {
    @Test("unknown lengths fall back to the standard ones")
    func normalised() {
        #expect(FocusPlan(focus: 7, shortBreak: 99, longBreak: 0, rounds: 40) == .standard)
        #expect(FocusPlan(focus: 50, shortBreak: 10, longBreak: 30, rounds: 2).seconds(of: .focus) == 3000)
    }

    @Test func aPresetGivesItsLengthsAndKeepsTheRounds() {
        let mine = FocusPlan(focus: 30, shortBreak: 3, longBreak: 10, rounds: 6)
        let deep = mine.using(FocusPlan.presets[2])
        #expect(deep == FocusPlan(focus: 90, shortBreak: 15, longBreak: 30, rounds: 6))
        #expect(deep.hasLengths(of: FocusPlan.presets[2]))
        #expect(!mine.hasLengths(of: FocusPlan.presets[0]))
        #expect(FocusPlan.standard.hasLengths(of: FocusPlan.presets[0]))
    }

    @Test func oneLengthChangesAtATime() {
        let plan = FocusPlan.standard.with(focus: 45)
        #expect(plan == FocusPlan(focus: 45, shortBreak: 5, longBreak: 15, rounds: 4))
        #expect(plan.with(shortBreak: 10).shortBreak == 10)
        #expect(plan.with(focus: 7).focus == 25)
    }
}

@Suite("Pomodoro")
struct FocusSessionTests {
    @Test("a break follows focus, a long one after the last round")
    func cycle() {
        let first = FocusSession.starting(at: start)
        let shortBreak = first.next(at: at(1500), plan: plan)
        #expect(shortBreak.phase == .shortBreak)
        let second = shortBreak.next(at: at(1800), plan: plan)
        #expect(second.phase == .focus && second.round == 2)
        let fourth = FocusSession(phase: .focus, round: 4, clock: .started(at: start))
        let longBreak = fourth.next(at: at(1500), plan: plan)
        #expect(longBreak.phase == .longBreak)
        #expect(longBreak.next(at: at(2400), plan: plan).round == 1)
    }

    @Test("remaining time and progress follow the phase's length")
    func remaining() {
        let session = FocusSession.starting(at: start)
        #expect(session.remaining(at: at(300), plan: plan) == 1200)
        #expect(session.progress(at: at(750), plan: plan) == 0.5)
        #expect(session.isDue(at: at(1499), plan: plan) == false)
        #expect(session.isDue(at: at(1500), plan: plan) == true)
    }
}

@Suite("Timer board")
struct TimerBoardTests {
    @Test("a finished focus waits, counts towards today, and does not fire twice")
    func settlesFocus() {
        let board = TimerBoard(focus: .starting(at: start))
        let (settled, ended) = board.settling(at: at(1501), plan: plan, autoAdvance: false)
        #expect(ended.count == 1)
        #expect(settled.focus?.finished == true)
        #expect(settled.focus?.clock.isRunning == false)
        #expect(settled.tally.rounds == 1 && settled.tally.seconds == 1500)
        #expect(settled.settling(at: at(1600), plan: plan, autoAdvance: false).ended.isEmpty)
    }

    @Test("with auto advance the break starts when focus ended")
    func autoAdvance() {
        let board = TimerBoard(focus: .starting(at: start))
        let settled = board.settling(at: at(1510), plan: plan, autoAdvance: true).board
        #expect(settled.focus?.phase == .shortBreak)
        #expect(settled.focus?.clock.elapsed(at: at(1510)) == 10)
    }

    @Test("after a long gap, such as sleep, the next part starts now and only one part ends")
    func catchUp() {
        let board = TimerBoard(focus: .starting(at: start))
        let (settled, ended) = board.settling(at: at(7200), plan: plan, autoAdvance: true)
        #expect(ended.count == 1)
        #expect(settled.focus?.phase == .shortBreak)
        #expect(settled.focus?.clock.elapsed(at: at(7200)) == 0)
    }

    @Test("a focus round that starts while away is paused at its start")
    func awayMerges() {
        let board = TimerBoard(
            focus: FocusSession(phase: .shortBreak, clock: .started(at: start)),
            stopwatch: Stopwatch(clock: .started(at: start))
        )
        let away = board.pausingForAway(since: at(60), at: at(200))
        #expect(away.away?.pausedFocus == false)
        let next = away.with(focus: .some(FocusSession(phase: .focus, round: 2, clock: .started(at: at(300)))))
        let paused = next.pausingForAway(since: at(400), at: at(420))
        #expect(paused.away?.since == at(60))
        #expect(paused.away?.pausedFocus == true)
        #expect(paused.focus?.clock.elapsed(at: at(900)) == 0)
    }

    @Test("countdowns end on their own")
    func countdowns() {
        let tea = Countdown(name: "Tea", duration: 120, clock: .started(at: start))
        let call = Countdown(name: "Call", duration: 600, clock: .started(at: start))
        let (settled, ended) = TimerBoard(countdowns: [tea, call]).settling(at: at(121), plan: plan, autoAdvance: false)
        #expect(ended == [.countdown(tea)])
        #expect(settled.countdowns.map(\.finished) == [true, false])
        #expect(settled.isRunning)
    }

    @Test("a snoozed countdown runs again for the extra time")
    func snooze() {
        let done = Countdown(name: "Tea", duration: 120, clock: .started(at: start)).finishing()
        let again = done.extended(by: 300, at: at(200))
        #expect(again.finished == false)
        #expect(again.remaining(at: at(260)) == 240)
    }

    @Test("away pauses focus and the stopwatch where they stood, not breaks or countdowns")
    func away() {
        let board = TimerBoard(
            focus: .starting(at: start),
            countdowns: [Countdown(name: "Tea", duration: 900, clock: .started(at: start))],
            stopwatch: Stopwatch(clock: .started(at: start))
        )
        let paused = board.pausingForAway(since: at(600), at: at(720))
        #expect(paused.focus?.clock.elapsed(at: at(720)) == 600)
        #expect(paused.stopwatch?.clock.elapsed(at: at(720)) == 600)
        #expect(paused.countdowns[0].clock.isRunning)
        #expect(paused.away?.since == at(600))

        let resumed = paused.returning(at: at(900), counting: false)
        #expect(resumed.away == nil)
        #expect(resumed.focus?.clock.elapsed(at: at(960)) == 660)
        let counted = paused.returning(at: at(900), counting: true)
        #expect(counted.focus?.clock.elapsed(at: at(960)) == 960)
    }

    @Test("a break is not paused for being away")
    func breakGoesOn() {
        let resting = TimerBoard(focus: FocusSession(phase: .shortBreak, clock: .started(at: start)))
        #expect(resting.pausingForAway(since: at(60), at: at(200)) == resting)
    }

    @Test("a board read back after a restart does not keep its time away")
    func restored() {
        let paused = TimerBoard(focus: .starting(at: start)).pausingForAway(since: at(100), at: at(300))
        let restored = paused.restored(at: at(300))
        #expect(restored.away == nil)
        #expect(restored.focus?.clock.elapsed(at: at(350)) == 150)
    }

    @Test("survives being stored")
    func codable() throws {
        let board = TimerBoard(
            focus: .starting(at: start, label: "Write"), countdowns: [Countdown(name: "Tea", duration: 60, clock: .started(at: start))],
            stopwatch: Stopwatch(clock: .started(at: start), laps: [10, 25])
        )
        let data = try JSONEncoder().encode(board)
        #expect(try JSONDecoder().decode(TimerBoard.self, from: data) == board)
    }
}

@Suite("Focus tally")
struct FocusTallyTests {
    @Test("starts afresh on a new day")
    func newDay() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let tally = FocusTally(day: calendar.startOfDay(for: start), rounds: 3, seconds: 4500)
        #expect(tally.current(at: start, calendar: calendar).rounds == 3)
        #expect(tally.current(at: at(86_400 * 2), calendar: calendar).rounds == 0)
    }
}

@Suite("Timer text")
struct TimerTextTests {
    @Test("reads like a clock")
    func clock() {
        #expect(TimerText.remaining(0.2) == "0:01")
        #expect(TimerText.remaining(1122) == "18:42")
        #expect(TimerText.elapsed(3723.9) == "1:02:03")
        #expect(TimerText.precise(7.46) == "0:07.4")
    }

    @Test("laps read newest first, each its own length")
    func laps() {
        #expect(Stopwatch(clock: TimerClock(), laps: [10, 25, 45]).lapLengths == [20, 15, 10])
    }

    @Test("away after the chosen minutes")
    func awayPolicy() {
        #expect(TimerAwayPolicy.isAway(idleSeconds: 119, minutes: 2) == false)
        #expect(TimerAwayPolicy.isAway(idleSeconds: 120, minutes: 2))
        #expect(TimerAwayPolicy.normalizedMinutes(7) == 2)
    }
}
