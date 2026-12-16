import AppKit
import IOKit.pwr_mgt
import OSLog
import SysbarCore

/// Something the timers want the user to see: a part of the pomodoro or a countdown that ended,
/// or a return to the Mac after focus paused for the time away.
enum TimerAlert: Equatable {
    case focusEnded(FocusPhase)
    case countdownEnded(Countdown)
    case returned(seconds: TimeInterval)
}

/// One small ring of the closed island or the menu bar: what it counts and how far along it is.
struct TimerRing: Equatable, Identifiable {
    enum Kind: Equatable { case focus, rest, countdown, stopwatch }

    /// The pomodoro's and the stopwatch's ids; a countdown's is its own.
    static let focusID = "focus"
    static let stopwatchID = "stopwatch"

    let id: String
    let kind: Kind
    let progress: Double
    let isPaused: Bool
    /// Ran its time and waits to be acknowledged.
    var isFinished = false
    /// The name and the time, for the preview, tooltips and VoiceOver.
    let title: String
    let time: String
}

/// The pomodoro, the countdowns and the stopwatch. The board is a value, replaced on every change and
/// kept in the defaults, so running timers carry on across a restart. The clock ticks once a second,
/// and only while something runs or the Mac is watched for the user coming back.
@MainActor
final class TimerController: ObservableObject {
    nonisolated private static let log = Logger(subsystem: "com.atanur.sysbar", category: "timers")
    private static let storeKey = "timerBoard"
    /// Where the lengths of a round started from the tab are kept, so a restart keeps timing it with them.
    private static let oneOffKey = "timerOneOffPlan"
    /// `kCGAnyInputEventType`, as for the mouse mover.
    private static let anyInputEvent = CGEventType(rawValue: 0xFFFF_FFFF)!
    /// Input this soon after the mouse mover moved the cursor is its own, not the user's.
    private static let moverSlack: TimeInterval = 3
    /// Input this recent means the user is back.
    private static let backWithin: TimeInterval = 2

    @Published private(set) var board: TimerBoard
    /// The time the views read; moved on by the tick.
    @Published private(set) var now = Date()
    @Published private(set) var alert: TimerAlert?
    /// Something ended or the user came back: the panel opens on the timers.
    var onAlert: (TimerAlert) -> Void = { _ in }

    private let preferences: Preferences
    private let defaults: UserDefaults
    private var ticker: Timer?
    private var sleepAssertion: IOPMAssertionID = 0
    /// Whether the shortcuts last turned the Focus on, so each runs once per change.
    private var focusModeOn = false
    /// The shortcut run last, which the next one waits for, so they finish in the order they were started.
    private var shortcutRun: Task<Void, Never>?
    /// The last input that was the user's, not the mouse mover's.
    private var lastUserInput = Date()

    init(preferences: Preferences, defaults: UserDefaults = .standard) {
        self.preferences = preferences
        self.defaults = defaults
        let stored = defaults.data(forKey: Self.storeKey).flatMap { try? JSONDecoder().decode(TimerBoard.self, from: $0) }
        board = (stored ?? TimerBoard()).restored(at: Date())
        oneOffPlan = defaults.data(forKey: Self.oneOffKey).flatMap { try? JSONDecoder().decode(FocusPlan.self, from: $0) }
    }

    /// The lengths of a round the Timers tab started with a choice of its own; Settings' plan is not
    /// changed by it. It is kept across a restart, and replaced when the next round starts.
    @Published private var oneOffPlan: FocusPlan? {
        didSet {
            if let oneOffPlan, let data = try? JSONEncoder().encode(oneOffPlan) {
                defaults.set(data, forKey: Self.oneOffKey)
            } else {
                defaults.removeObject(forKey: Self.oneOffKey)
            }
        }
    }

    /// The plan the round under way follows: its one-off lengths, else the one saved in Settings.
    var plan: FocusPlan {
        board.focus == nil ? preferences.timerPlan : oneOffPlan ?? preferences.timerPlan
    }

    /// Starts or stops the clock and what hangs on it, to match Settings and the board.
    func sync() {
        guard preferences.timerEnabled else {
            stopTicking()
            applyKeepAwake(false)
            applyFocusMode(false)
            return
        }
        tick()
    }

    func appWillTerminate() {
        save()
        applyKeepAwake(false)
        applyFocusMode(false)
    }

    // MARK: The clock

    private func tick() {
        now = Date()
        // Away first: after the Mac slept, a round that overran stops where the user left, not at its end.
        watchAway()
        let (settled, ended) = board.settling(at: now, plan: plan, autoAdvance: preferences.timerAutoAdvance)
        if settled != board { replace(settled) }
        ended.forEach(announce)
        applyKeepAwake(preferences.timerKeepsAwake && board.isRunning)
        applyFocusMode(preferences.timerFocusMode && isFocusing)
        // A time away waiting for its answer needs no clock of its own.
        var waitsForAnswer = false
        if case .returned = alert { waitsForAnswer = true }
        board.isRunning || (board.away != nil && !waitsForAnswer) ? startTicking() : stopTicking()
    }

    private func startTicking() {
        guard ticker == nil else { return }
        lastUserInput = Date().addingTimeInterval(-Self.idleSeconds)
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        timer.tolerance = 0.1
        RunLoop.main.add(timer, forMode: .common)
        ticker = timer
    }

    private func stopTicking() {
        ticker?.invalidate()
        ticker = nil
    }

    private func replace(_ next: TimerBoard) {
        board = next
        save()
    }

    private func change(_ transform: (TimerBoard) -> TimerBoard) {
        now = Date()
        replace(transform(board))
        tick()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(board) { defaults.set(data, forKey: Self.storeKey) }
    }

    // MARK: Ends and alerts

    private func announce(_ end: TimerEnd) {
        let shown: TimerAlert
        switch end {
        case .focus(let session): shown = .focusEnded(session.phase)
        case .countdown(let countdown): shown = .countdownEnded(countdown)
        }
        if !preferences.timerSound.isEmpty { NSSound(named: preferences.timerSound)?.play() }
        raise(shown)
    }

    private func raise(_ shown: TimerAlert) {
        alert = shown
        onAlert(shown)
    }

    /// The alert's plain answer: an ended countdown goes, time away is not counted, a finished part
    /// of the pomodoro stays until the next one is started.
    func dismissAlert() {
        switch alert {
        case .countdownEnded(let countdown): removeCountdown(countdown.id)
        case .returned: returnToWork(counting: false)
        case .focusEnded, nil: alert = nil
        }
    }

    // MARK: Away from the Mac

    private static var idleSeconds: TimeInterval {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInputEvent)
    }

    /// Pauses focus and the stopwatch once nobody has used the Mac for the chosen time, and notices
    /// the user coming back.
    private func watchAway() {
        guard preferences.timerPausesWhenAway else {
            if board.away != nil { replace(board.returning(at: now, counting: false)) }
            return
        }
        let idle = userIdleSeconds()
        if TimerAwayPolicy.isAway(idleSeconds: idle, minutes: preferences.timerAwayMinutes) {
            let paused = board.pausingForAway(since: now.addingTimeInterval(-idle), at: now)
            if paused != board { replace(paused) }
            return
        }
        guard let away = board.away, idle < Self.backWithin else { return }
        if case .returned = alert { return }
        if preferences.timerAsksOnReturn {
            raise(.returned(seconds: now.timeIntervalSince(away.since)))
        } else {
            returnToWork(counting: false)
        }
    }

    /// How long since the user, not the mouse mover, last touched the Mac. The mover's cursor counts as
    /// input for the system, so input that came with it is left out.
    private func userIdleSeconds() -> TimeInterval {
        let lastInput = now.addingTimeInterval(-Self.idleSeconds)
        let byMover = MouseMover.lastMoved.map { abs(lastInput.timeIntervalSince($0)) < Self.moverSlack } ?? false
        if !byMover, lastInput > lastUserInput { lastUserInput = lastInput }
        return max(0, now.timeIntervalSince(lastUserInput))
    }

    /// Back after time away: carry on from where focus paused, or count the time away too.
    func returnToWork(counting: Bool) {
        alert = nil
        change { $0.returning(at: Date(), counting: counting) }
    }

    /// Back after time away, and done: the round ends where it paused.
    func endAfterReturn() {
        stopFocus()
    }

    // MARK: Pomodoro

    /// A focus round is under way, running or paused.
    var isFocusing: Bool {
        guard let focus = board.focus else { return false }
        return focus.phase == .focus && !focus.finished
    }

    /// Starts a round. With `plan`, this round follows it and the saved plan stays as it was.
    func startFocus(label: String, plan: FocusPlan? = nil) {
        oneOffPlan = plan
        let date = Date()
        let session = FocusSession.starting(at: date, label: label.trimmingCharacters(in: .whitespacesAndNewlines))
        change { back($0, at: date).with(focus: .some(session)) }
    }

    /// The board with what time away paused running again: the user is here, changing it.
    private func back(_ board: TimerBoard, at date: Date) -> TimerBoard {
        if case .returned = alert { alert = nil }
        return board.returning(at: date, counting: false)
    }

    func toggleFocusPause() {
        guard let focus = board.focus, !focus.finished else { return }
        let date = Date()
        let clock = focus.clock.isRunning ? focus.clock.pausing(at: date) : focus.clock.resuming(at: date)
        change { $0.with(focus: .some(focus.with(clock: clock))) }
    }

    /// The next part now: the break after focus, or focus after a break. A focus round cut short
    /// counts what it ran towards today.
    func advanceFocus() {
        guard let focus = board.focus else { return }
        let date = Date()
        if case .focusEnded = alert { alert = nil }
        change { back($0, at: date).with(focus: .some(focus.next(at: date, plan: plan)), tally: tally(counting: focus, in: $0, at: date)) }
    }

    func stopFocus() {
        guard let focus = board.focus else { return }
        let date = Date()
        if case .focusEnded = alert { alert = nil }
        change { back($0, at: date).with(focus: .some(nil), tally: tally(counting: focus, in: $0, at: date)) }
    }

    /// Today's tally with an unfinished focus round's time added, never more than a round.
    private func tally(counting focus: FocusSession, in board: TimerBoard, at date: Date) -> FocusTally {
        guard focus.phase == .focus, !focus.finished else { return board.tally }
        let ran = min(focus.clock.elapsed(at: date), plan.seconds(of: .focus))
        return board.tally.adding(round: false, seconds: ran, at: date)
    }

    /// Today's focus, as it stands now.
    var tally: FocusTally { board.tally.current(at: now) }

    // MARK: Countdowns

    func addCountdown(seconds: TimeInterval, name: String) {
        let countdown = Countdown(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines), duration: seconds, clock: .started(at: Date())
        )
        change { $0.with(countdowns: $0.countdowns + [countdown]) }
    }

    func toggleCountdownPause(_ id: UUID) {
        let date = Date()
        updateCountdown(id) { countdown in
            guard !countdown.finished else { return countdown }
            return countdown.with(clock: countdown.clock.isRunning ? countdown.clock.pausing(at: date) : countdown.clock.resuming(at: date))
        }
    }

    func extendCountdown(_ id: UUID, by seconds: TimeInterval) {
        if case .countdownEnded(let ended) = alert, ended.id == id { alert = nil }
        let date = Date()
        updateCountdown(id) { $0.extended(by: seconds, at: date) }
    }

    func removeCountdown(_ id: UUID) {
        if case .countdownEnded(let ended) = alert, ended.id == id { alert = nil }
        change { $0.with(countdowns: $0.countdowns.filter { $0.id != id }) }
    }

    private func updateCountdown(_ id: UUID, _ transform: (Countdown) -> Countdown) {
        change { $0.with(countdowns: $0.countdowns.map { $0.id == id ? transform($0) : $0 }) }
    }

    // MARK: Stopwatch

    func toggleStopwatch() {
        let date = Date()
        change { board in
            guard let watch = board.stopwatch else { return board.with(stopwatch: .some(Stopwatch(clock: .started(at: date)))) }
            let clock = watch.clock.isRunning ? watch.clock.pausing(at: date) : watch.clock.resuming(at: date)
            return board.with(stopwatch: .some(watch.with(clock: clock)))
        }
    }

    func lapStopwatch() {
        guard let watch = board.stopwatch, watch.clock.isRunning else { return }
        let date = Date()
        change { $0.with(stopwatch: .some(watch.lapping(at: date))) }
    }

    func resetStopwatch() {
        change { $0.with(stopwatch: .some(nil)) }
    }

    // MARK: What the island and the menu bar show

    /// How many timers there are, each a ring: the island's item is as wide as they need.
    static func ringCount(_ board: TimerBoard) -> Int {
        (board.focus == nil ? 0 : 1) + board.countdowns.count + (board.stopwatch == nil ? 0 : 1)
    }

    /// One ring per timer, the pomodoro first.
    var rings: [TimerRing] {
        var rings: [TimerRing] = []
        if let focus = board.focus {
            rings.append(TimerRing(
                id: TimerRing.focusID, kind: focus.phase == .focus ? .focus : .rest,
                progress: focus.progress(at: now, plan: plan), isPaused: !focus.clock.isRunning, isFinished: focus.finished,
                title: Self.title(of: focus.phase), time: TimerText.remaining(focus.remaining(at: now, plan: plan))
            ))
        }
        for countdown in board.countdowns {
            rings.append(TimerRing(
                id: countdown.id.uuidString, kind: .countdown, progress: countdown.progress(at: now),
                isPaused: !countdown.clock.isRunning, isFinished: countdown.finished,
                title: Self.name(of: countdown), time: TimerText.remaining(countdown.remaining(at: now))
            ))
        }
        if let watch = board.stopwatch {
            let elapsed = watch.clock.elapsed(at: now)
            rings.append(TimerRing(
                id: TimerRing.stopwatchID, kind: .stopwatch, progress: elapsed.truncatingRemainder(dividingBy: 60) / 60,
                isPaused: !watch.clock.isRunning, title: L("Stopwatch"), time: TimerText.elapsed(elapsed)
            ))
        }
        return rings
    }

    static func title(of phase: FocusPhase) -> String {
        switch phase {
        case .focus: L("Focus")
        case .shortBreak: L("Break")
        case .longBreak: L("Long break")
        }
    }

    /// A countdown's name, or its length when it has none.
    static func name(of countdown: Countdown) -> String {
        countdown.name.isEmpty ? length(countdown.duration) : countdown.name
    }

    /// "5 min", "1 hr, 30 min", in the app's language.
    static func length(_ seconds: TimeInterval) -> String {
        let formatter = DateComponentsFormatter()
        formatter.allowedUnits = seconds >= 3600 ? [.hour, .minute] : seconds >= 60 ? [.minute] : [.second]
        formatter.unitsStyle = .short
        return formatter.string(from: seconds) ?? TimerText.elapsed(seconds)
    }

    // MARK: Keeping awake and Focus

    private func applyKeepAwake(_ on: Bool) {
        if on, sleepAssertion == 0 {
            let created = IOPMAssertionCreateWithName(
                kIOPMAssertionTypePreventUserIdleSystemSleep as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn),
                "Sysbar timer" as CFString, &sleepAssertion
            )
            if created != kIOReturnSuccess { sleepAssertion = 0 }
        } else if !on, sleepAssertion != 0 {
            IOPMAssertionRelease(sleepAssertion)
            sleepAssertion = 0
        }
    }

    /// The shortcuts that turn the Focus on and off, which the user makes once in Shortcuts.
    nonisolated static let focusOnShortcut = "Sysbar Focus On"
    nonisolated static let focusOffShortcut = "Sysbar Focus Off"
    nonisolated private static let shortcutsTool = URL(fileURLWithPath: "/usr/bin/shortcuts")

    private func applyFocusMode(_ on: Bool) {
        guard on != focusModeOn else { return }
        focusModeOn = on
        let name = on ? Self.focusOnShortcut : Self.focusOffShortcut
        let previous = shortcutRun
        shortcutRun = Task.detached {
            await previous?.value
            let process = Process()
            process.executableURL = Self.shortcutsTool
            process.arguments = ["run", name]
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            do {
                try process.run()
                process.waitUntilExit()
            } catch {
                Self.log.error("Running the shortcut \(name, privacy: .public) failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    /// Whether both shortcuts exist in Shortcuts.
    static func hasFocusShortcuts() async -> Bool {
        await Task.detached {
            let process = Process()
            process.executableURL = shortcutsTool
            process.arguments = ["list"]
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = FileHandle.nullDevice
            guard (try? process.run()) != nil else { return false }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            let names = Set(String(decoding: data, as: UTF8.self).split(separator: "\n").map(String.init))
            return names.contains(focusOnShortcut) && names.contains(focusOffShortcut)
        }.value
    }
}
