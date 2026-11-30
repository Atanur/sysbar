import SwiftUI
import SysbarCore

/// The panel's Timers tab: the pomodoro, countdowns and the stopwatch, one at a time, with the other
/// timers that run listed under it, and an alert on top when something ended or the user came back.
struct TimerPage: View {
    /// The pomodoro, and the timers that count down a length or up from nothing.
    enum Mode: CaseIterable { case focus, timer }

    @ObservedObject var timers: TimerController
    @ObservedObject var preferences: Preferences
    let isWide: Bool

    @State private var mode: Mode = .focus

    var body: some View {
        Group {
            if isWide {
                // The modes down the side, each with its time, so the list of the others is not needed.
                HStack(alignment: .top, spacing: 16) {
                    modeRail
                    VStack(alignment: .leading, spacing: 12) {
                        if let alert = timers.alert { TimerAlertBanner(timers: timers, alert: alert) }
                        modeSection
                    }
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                }
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    if let alert = timers.alert { TimerAlertBanner(timers: timers, alert: alert) }
                    Picker(L("Timers"), selection: $mode) {
                        ForEach(Mode.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                    modeSection
                    otherTimers
                }
            }
        }
        .onAppear { mode = Self.initialMode(timers.board) }
    }

    @ViewBuilder
    private var modeSection: some View {
        switch mode {
        case .focus: focusSection
        case .timer: timerSection
        }
    }

    private var modeRail: some View {
        PanelRail(rows: Mode.allCases.count, room: .greatestFiniteMagnitude) {
            ForEach(Mode.allCases, id: \.self) { item in
                TimerModeRow(mode: item, rings: timers.rings.filter(item.covers), isSelected: mode == item) {
                    withAnimation(.snappy(duration: 0.2)) { mode = item }
                }
            }
        }
    }

    /// The part that runs, the pomodoro first.
    private static func initialMode(_ board: TimerBoard) -> Mode {
        board.focus == nil && (!board.countdowns.isEmpty || board.stopwatch != nil) ? .timer : .focus
    }

    // MARK: Pomodoro

    @ViewBuilder
    private var focusSection: some View {
        if let focus = timers.board.focus {
            let layout = isWide ? AnyLayout(HStackLayout(spacing: 24)) : AnyLayout(VStackLayout(spacing: 14))
            layout {
                focusDial(focus)
                VStack(alignment: isWide ? .leading : .center, spacing: 14) {
                    focusHeading(focus)
                    focusButtons(focus)
                }
                .frame(maxWidth: isWide ? .infinity : nil, alignment: .leading)
            }
            .frame(maxWidth: .infinity)
        } else {
            planChips
        }
    }

    /// Starts a round on the plan; picking a length is starting.
    private func startFocus(_ plan: FocusPlan) {
        preferences.timerPlan = plan
        timers.startFocus(label: "")
    }

    private func focusDial(_ focus: FocusSession) -> some View {
        let ring = timers.rings.first { $0.id == TimerRing.focusID }
        let side: CGFloat = isWide ? 108 : 112
        return ZStack {
            if let ring { TimerRingView(ring: ring, lineWidth: 6) }
            Text(ring?.time ?? "")
                // An hour or more is longer; it is set smaller so it stays inside the ring.
                .font(.system(size: (ring?.time.count ?? 0) > 5 ? 20 : 26, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, 12)
                .opacity(focus.clock.isRunning || focus.finished ? 1 : 0.55)
        }
        .frame(width: side, height: side)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(TimerController.title(of: focus.phase))
        .accessibilityValue(ring?.time ?? "")
    }

    /// The part it is in, what it is about, and the rounds as dots, those done filled.
    private func focusHeading(_ focus: FocusSession) -> some View {
        let tint = focus.phase.isBreak ? Color.green : Color.orange
        let round = L("Round %1$@ of %2$@", "\(focus.round)", "\(timers.plan.rounds)")
        return VStack(alignment: isWide ? .leading : .center, spacing: 5) {
            HStack(spacing: 6) {
                Text(TimerController.title(of: focus.phase)).font(.title3.weight(.semibold))
                if !focus.clock.isRunning && !focus.finished {
                    Text(L("Paused")).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                }
            }
            if !focus.label.isEmpty { Text(focus.label).font(.callout).foregroundStyle(.secondary).lineLimit(1) }
            HStack(spacing: 5) {
                ForEach(1...timers.plan.rounds, id: \.self) { index in
                    let done = index < focus.round || (index == focus.round && focus.phase.isBreak)
                    Capsule()
                        .fill(done ? tint : index == focus.round ? tint.opacity(0.45) : Color.primary.opacity(0.18))
                        .frame(width: 14, height: 4)
                }
                Text(round).font(.caption).foregroundStyle(.secondary).padding(.leading, 3)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(round)
        }
    }

    /// The main action large and filled in the part's colour, skipping and stopping beside it.
    private func focusButtons(_ focus: FocusSession) -> some View {
        let tint = focus.phase.isBreak ? Color.green : Color.orange
        return HStack(spacing: 10) {
            if focus.finished {
                RoundIconButton(
                    symbol: "play.fill", title: focus.phase == .focus ? L("Start break") : L("Start focus"),
                    tint: tint, side: 44
                ) { timers.advanceFocus() }
            } else {
                RoundIconButton(
                    symbol: focus.clock.isRunning ? "pause.fill" : "play.fill",
                    title: focus.clock.isRunning ? L("Pause") : L("Resume"), tint: tint, side: 44
                ) { timers.toggleFocusPause() }
                RoundIconButton(
                    symbol: "forward.end.fill", title: focus.phase == .focus ? L("Skip to break") : L("Skip break")
                ) { timers.advanceFocus() }
            }
            RoundIconButton(symbol: "stop.fill", title: L("Stop")) { timers.stopFocus() }
        }
    }

    private static func planText(_ plan: FocusPlan) -> String {
        L(
            "%1$@ of focus, then a %2$@ break", TimerController.length(plan.seconds(of: .focus)),
            TimerController.length(plan.seconds(of: .shortBreak))
        )
    }

    /// The ready-made lengths as tiles, and a tile with a menu of any other focus length and of the
    /// break's; a click on a length starts the round. The one last used is lit.
    private var planChips: some View {
        let plan = timers.plan
        let isPreset = FocusPlan.presets.contains(where: plan.hasLengths)
        return LazyVGrid(columns: Self.tileColumns, spacing: Self.tileSpacing) {
            ForEach(FocusPlan.presets, id: \.focus) { preset in
                Button { startFocus(plan.using(preset)) } label: {
                    LengthTile(
                        length: TimerController.length(preset.seconds(of: .focus)),
                        detail: L("%@ break", TimerController.length(preset.seconds(of: .shortBreak))),
                        tint: .orange, isOn: plan.hasLengths(of: preset), height: Self.focusTileHeight
                    )
                }
                .buttonStyle(PressScaleButtonStyle(scale: 0.96))
                .accessibilityLabel(Self.planText(preset))
            }
            Menu {
                Section(L("Focus")) {
                    ForEach(FocusPlan.focusMinutes, id: \.self) { minutes in
                        Button(TimerController.length(TimeInterval(minutes * 60))) { startFocus(plan.with(focus: minutes)) }
                    }
                }
                Picker(L("Short break"), selection: breakBinding) {
                    ForEach(FocusPlan.shortBreakMinutes, id: \.self) { Text(TimerController.length(TimeInterval($0 * 60))).tag($0) }
                }
            } label: {
                if isPreset {
                    CustomTile(height: Self.focusTileHeight)
                } else {
                    LengthTile(
                        length: TimerController.length(plan.seconds(of: .focus)),
                        detail: L("%@ break", TimerController.length(plan.seconds(of: .shortBreak))),
                        tint: .orange, isOn: true, height: Self.focusTileHeight
                    )
                }
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .accessibilityLabel(L("Custom"))
            .accessibilityValue(isPreset ? "" : Self.planText(plan))
        }
    }

    /// Four to a row; a focus tile is as tall as the rail's two rows, so the page is one even band.
    private static let tileColumns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 4)
    private static let tileSpacing: CGFloat = 8
    private static let focusTileHeight: CGFloat = 2 * RailMetrics.rowHeight + RailMetrics.spacing
    private static let timerTileHeight: CGFloat = 52

    /// The break's length is chosen without starting anything.
    private var breakBinding: Binding<Int> {
        Binding(
            get: { preferences.timerPlan.shortBreak },
            set: { preferences.timerPlan = preferences.timerPlan.with(shortBreak: $0) }
        )
    }

    // MARK: Timers

    /// Countdowns: a click on a length starts one, and each tile says when it would end; what runs
    /// is below.
    private var timerSection: some View {
        let running = timers.rings.filter(Mode.timer.covers)
        return VStack(alignment: .leading, spacing: 10) {
            // The clock ticks only while a timer runs; the end times follow the minute on their own.
            TimelineView(.everyMinute) { context in
                countdownTiles(now: context.date)
            }
            if !running.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    Divider().padding(.bottom, 2)
                    ForEach(running) { TimerRingRow(timers: timers, ring: $0, removable: true) }
                }
            }
            if let watch = timers.board.stopwatch, !watch.laps.isEmpty { laps(watch) }
        }
    }

    private func countdownTiles(now: Date) -> some View {
        LazyVGrid(columns: Self.tileColumns, spacing: Self.tileSpacing) {
            ForEach(Countdown.quickMinutes, id: \.self) { minutes in
                Button { startCountdown(minutes: minutes) } label: {
                    LengthTile(
                        length: TimerController.length(TimeInterval(minutes * 60)),
                        detail: L("until %@", now.addingTimeInterval(TimeInterval(minutes * 60)).formatted(date: .omitted, time: .shortened)),
                        tint: .primary, isOn: false, height: Self.timerTileHeight
                    )
                }
                .buttonStyle(PressScaleButtonStyle(scale: 0.96))
            }
            Menu {
                ForEach(Countdown.moreMinutes, id: \.self) { minutes in
                    Button(TimerController.length(TimeInterval(minutes * 60))) { startCountdown(minutes: minutes) }
                }
            } label: {
                CustomTile(height: Self.timerTileHeight)
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .accessibilityLabel(L("Custom"))
        }
    }

    private func startCountdown(minutes: Int) {
        timers.addCountdown(seconds: TimeInterval(minutes * 60), name: "")
    }

    private func laps(_ watch: Stopwatch) -> some View {
        ScrollView {
            VStack(spacing: 4) {
                ForEach(Array(watch.lapLengths.enumerated()), id: \.offset) { index, length in
                    HStack {
                        Text(L("Lap %@", "\(watch.laps.count - index)")).foregroundStyle(.secondary)
                        Spacer()
                        Text(TimerText.precise(length)).monospacedDigit()
                    }
                    .font(.caption)
                }
            }
        }
        .frame(maxHeight: 100)
    }

    // MARK: The rest

    /// The timers the shown mode does not cover, so everything running is in view.
    @ViewBuilder
    private var otherTimers: some View {
        let others = timers.rings.filter { !mode.covers($0) }
        if !others.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                Divider().padding(.bottom, 6)
                Text(L("Also running")).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                ForEach(others) { TimerRingRow(timers: timers, ring: $0) }
            }
        }
    }
}

extension TimerPage.Mode {
    var title: String {
        switch self {
        case .focus: L("Focus")
        case .timer: L("Timer")
        }
    }

    var symbol: String {
        switch self {
        case .focus: "target"
        case .timer: "timer"
        }
    }

    /// The kind of ring the mode shows while nothing of it runs, for its colour.
    var kind: TimerRing.Kind {
        switch self {
        case .focus: .focus
        case .timer: .countdown
        }
    }

    /// Whether the ring is one of this mode's timers.
    func covers(_ ring: TimerRing) -> Bool {
        switch self {
        case .focus: ring.kind == .focus || ring.kind == .rest
        case .timer: ring.kind == .countdown || ring.kind == .stopwatch
        }
    }
}

/// A mode on the wide panel's rail: its symbol and name, and the time of its timer when one runs, in
/// the timer's colour. Several show how many, and the first one's time.
private struct TimerModeRow: View {
    let mode: TimerPage.Mode
    let rings: [TimerRing]
    let isSelected: Bool
    let action: () -> Void

    private var tint: Color {
        (rings.first?.kind ?? mode.kind).color
    }

    private var time: String? {
        guard let first = rings.first else { return nil }
        return rings.count > 1 ? "\(rings.count) · \(first.time)" : first.time
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: mode.symbol)
                    .frame(width: 16)
                    .foregroundStyle(isSelected ? tint : .secondary)
                    .accessibilityHidden(true)
                Text(mode.title).lineLimit(1)
                Spacer(minLength: 4)
                if let time {
                    Text(time)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(tint)
                        .opacity(rings.allSatisfy(\.isPaused) ? 0.55 : 1)
                }
            }
            .font(.callout.weight(isSelected ? .semibold : .regular))
            .railRow(selected: isSelected, tint: tint)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(mode.title)
        .accessibilityValue(time ?? "")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}

/// A length to start, as a tile: its number large and its unit beside it, and a line under them.
/// Lit in `tint` while it is the one picked.
private struct LengthTile: View {
    let length: String
    let detail: String
    let tint: Color
    let isOn: Bool
    let height: CGFloat

    var body: some View {
        let (number, unit) = Self.split(length)
        VStack(alignment: .leading, spacing: 1) {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(number).font(.system(size: 20, weight: .semibold, design: .rounded)).monospacedDigit()
                Text(unit).font(.caption.weight(.medium)).foregroundStyle(.secondary)
            }
            Text(detail).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
        }
        .foregroundStyle(isOn ? tint : Color.primary)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .modifier(TileBackground(tint: tint, isOn: isOn, height: height))
    }

    /// "25 min" as "25" and "min"; a length whose number does not lead stays whole.
    private static func split(_ text: String) -> (String, String) {
        let number = text.prefix { $0.isNumber || $0 == "." || $0 == "," }
        guard !number.isEmpty else { return (text, "") }
        return (String(number), text.dropFirst(number.count).trimmingCharacters(in: .whitespaces))
    }
}

/// The tile that opens a menu of other lengths.
private struct CustomTile: View {
    let height: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Image(systemName: "slider.horizontal.3").font(.system(size: 15, weight: .medium)).accessibilityHidden(true)
            HStack(spacing: 3) {
                Text(L("Custom")).font(.caption.weight(.medium))
                Image(systemName: "chevron.down").font(.system(size: 7, weight: .bold)).accessibilityHidden(true)
            }
        }
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .modifier(TileBackground(tint: .primary, isOn: false, height: height))
    }
}

private struct TileBackground: ViewModifier {
    let tint: Color
    let isOn: Bool
    let height: CGFloat
    @State private var hovering = false

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        content
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: height)
            .background(shape.fill(isOn ? tint.opacity(0.16) : Color.primary.opacity(hovering ? 0.11 : 0.06)))
            .overlay(shape.strokeBorder(isOn ? tint.opacity(0.45) : Color.clear))
            .contentShape(shape)
            .onHover { hovering = $0 }
    }
}

/// What ended, or the time away, with what can be done about it.
private struct TimerAlertBanner: View {
    @ObservedObject var timers: TimerController
    let alert: TimerAlert

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline)
            if let detail { Text(detail).font(.callout).foregroundStyle(.secondary) }
            HStack(spacing: 8) { buttons }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.accentColor.opacity(0.16)))
        .accessibilityElement(children: .contain)
    }

    /// The pomodoro waits for a click, unless its next part started by itself.
    private var waits: Bool { timers.board.focus?.finished == true }

    private var title: String {
        switch alert {
        case .focusEnded(let phase): phase == .focus ? L("Focus is over") : L("Break is over")
        case .countdownEnded(let countdown): L("%@ is done", TimerController.name(of: countdown))
        case .returned(let seconds): L("You were away for %@", TimerController.length(seconds))
        }
    }

    private var detail: String? {
        switch alert {
        case .focusEnded(let phase):
            guard waits else { return phase == .focus ? L("Your break has started.") : L("The next round has started.") }
            return phase == .focus ? L("Time for a break.") : L("Ready for the next round?")
        case .countdownEnded: return nil
        case .returned: return L("Focus paused while you were away.")
        }
    }

    @ViewBuilder
    private var buttons: some View {
        switch alert {
        case .focusEnded(let phase):
            if waits {
                Button(phase == .focus ? L("Start break") : L("Start focus")) { timers.advanceFocus() }
                    .buttonStyle(.borderedProminent)
                Button(L("Stop")) { timers.stopFocus() }
            } else {
                Button(L("OK")) { timers.dismissAlert() }.buttonStyle(.borderedProminent)
            }
        case .countdownEnded(let countdown):
            Button(L("OK")) { timers.dismissAlert() }.buttonStyle(.borderedProminent)
            Button(L("5 more minutes")) { timers.extendCountdown(countdown.id, by: 300) }
        case .returned:
            Button(L("Resume")) { timers.returnToWork(counting: false) }.buttonStyle(.borderedProminent)
            Button(L("Count the time away")) { timers.returnToWork(counting: true) }
            Button(L("End focus")) { timers.endAfterReturn() }
        }
    }
}
