import SysbarCore
import SwiftUI

/// The Keep awake tab: whether the Mac is kept awake and until when, as a ring that empties with the
/// time left; a tile per way of keeping it awake, the one running marked; the time or the app to
/// wait for, when one of those is picked; moving the mouse; and what needs setting up.
struct KeepAwakeTabPage: View {
    @ObservedObject var keepAwake: KeepAwakeController
    @ObservedObject var helper: HelperConnection
    let isWide: Bool
    /// Whether the list of open apps is shown, and the apps in it as of when it was opened.
    @State private var choosingApp = false
    @State private var openApps: [KeepAwakeController.WatchedApp] = []
    /// Whether the time of day is being picked, and the time shown in the picker.
    @State private var choosingTime = false
    @State private var untilTime = KeepAwakeTabPage.defaultUntilTime

    private enum Choice: Hashable {
        case duration(KeepAwakeDuration)
        case untilTime
        case whileCharging
        case app
    }

    /// Where the time picker starts: 8 in the morning, when a night's keeping awake would usually end.
    private static var defaultUntilTime: Date {
        Calendar.current.date(bySettingHour: 8, minute: 0, second: 0, of: Date()) ?? Date()
    }

    /// Without the helper the lid cannot be kept from sleeping the Mac, so nothing can be started.
    private var canStart: Bool { !KeepAwakeController.hasLid || helper.state == .ready }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            hero
            tiles.disabled(!canStart).opacity(canStart ? 1 : 0.5)
            if choosingTime { timeChooser.tabCard() }
            if choosingApp { appList.tabCard() }
            mouseCard
            notes
        }
        .onAppear { keepAwake.refreshMouseAccess() }
        .motion(.snappy(duration: 0.22), value: choosingTime || choosingApp)
    }

    // MARK: State

    /// A large icon in a disc that takes the accent while the Mac is kept awake, ringed by the time
    /// left; what is going on in words; the countdown; and a button to stop.
    private var hero: some View {
        HStack(alignment: .center, spacing: 14) {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                StateDisc(isActive: keepAwake.isActive, remaining: remainingFraction(at: context.date))
            }
            .frame(width: 64, height: 64)
            VStack(alignment: .leading, spacing: 4) {
                Text(headline).font(.headline)
                Text(detail).font(.caption).foregroundStyle(.secondary)
                    .lineLimit(2).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 6) {
                if case .on(_, let endsAt?) = keepAwake.state {
                    Text(endsAt, style: .timer)
                        .font(.system(size: 20, weight: .semibold, design: .rounded)).monospacedDigit()
                        .multilineTextAlignment(.trailing)
                }
                if keepAwake.isActive {
                    Button(L("Turn off")) {
                        closeChoosers()
                        keepAwake.stop()
                    }
                    .controlSize(.small)
                }
            }
        }
        .tabCard()
        .help(explanation)
    }

    private var headline: String {
        let active = keepAwake.isActive
        if KeepAwakeController.hasLid { return active ? L("Lid closed, Mac awake") : L("Lid open, Mac may sleep") }
        return active ? L("Mac kept awake") : L("Mac may sleep")
    }

    /// The plan running and when it ends, why it last stopped, or what this does.
    private var detail: String {
        switch keepAwake.state {
        case .off:
            if let reason = keepAwake.stopReason { return text(for: reason) }
            return L("Choose how long below.")
        case .on(let plan, let endsAt):
            let ends = endsAt.map { L("Turns off at %@", $0.formatted(date: .omitted, time: .shortened)) }
            switch plan {
            case .duration(.untilOff): return L("Until you turn it off")
            case .duration, .until: return ends ?? ""
            case .whileCharging: return L("While charging")
            case .app(let app): return L("While %@ is open", app.name)
            }
        case .outside:
            return L("Turned on outside Sysbar.")
        }
    }

    /// How much of a set time is left, for the ring; nil when there is no set time to count down from.
    private func remainingFraction(at now: Date) -> Double? {
        guard case .on(.duration(let duration), let endsAt?) = keepAwake.state, let total = duration.seconds else { return nil }
        return min(max(endsAt.timeIntervalSince(now) / total, 0), 1)
    }

    private var explanation: String {
        KeepAwakeController.hasLid
            ? L("The Mac stays awake even when the lid is closed, so it can get warm in a bag. It sleeps again when Sysbar quits.")
            : L("The Mac does not go to sleep while this is on. It sleeps again when Sysbar quits.")
    }

    private func text(for reason: KeepAwakeStop) -> String {
        switch reason {
        case .timeUp: L("Turned off: the time was up.")
        case .lowBattery: L("Turned off: the battery was low.")
        case .appQuit: L("Turned off: the app was closed.")
        case .unplugged: L("Turned off: the charger was unplugged.")
        }
    }

    // MARK: Choices

    private var options: [(title: String, symbol: String, value: Choice)] {
        var options: [(title: String, symbol: String, value: Choice)] = [
            (L("1 hour"), "1.circle", .duration(.oneHour)),
            (L("4 hours"), "4.circle", .duration(.fourHours)),
            (L("Until off"), "infinity", .duration(.untilOff)),
            (L("Until a time…"), "alarm", .untilTime),
        ]
        if KeepAwakeController.hasLid { options.append((L("While charging"), "bolt.fill", .whileCharging)) }
        options.append((L("While an app is open"), "macwindow", .app))
        return options
    }

    /// The choice running, or the one being set up.
    private var selection: Choice? {
        if choosingApp { return .app }
        if choosingTime { return .untilTime }
        switch keepAwake.state {
        case .on(.duration(let duration), _): return .duration(duration)
        case .on(.until, _): return .untilTime
        case .on(.whileCharging, _): return .whileCharging
        case .on(.app, _): return .app
        case .off, .outside: return nil
        }
    }

    /// A tile per way to keep the Mac awake: in one row under the notch, in rows of three otherwise.
    private var tiles: some View {
        let options = options
        let columns = isWide ? options.count : 3
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: columns), spacing: 6) {
            ForEach(options.indices, id: \.self) { index in
                let option = options[index]
                tile(option.title, symbol: option.symbol, isSelected: option.value == selection) { choose(option.value) }
            }
        }
    }

    private func tile(_ title: String, symbol: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: symbol).font(.system(size: 17, weight: .medium))
                    .frame(height: 20)
                Text(title).font(.caption.weight(isSelected ? .semibold : .regular))
                    .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.85)
            }
            .foregroundStyle(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
            .frame(maxWidth: .infinity, minHeight: 64)
            .padding(.horizontal, 4)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(isSelected ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.06))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(Color.accentColor.opacity(isSelected ? 0.6 : 0), lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(PressScaleButtonStyle(scale: 0.96))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// A tile starts keeping awake for it; while on, another replaces the plan and starts its
    /// countdown again. The time and the app are asked for first.
    private func choose(_ choice: Choice) {
        switch choice {
        case .duration(let duration):
            closeChoosers()
            keepAwake.start(.duration(duration))
        case .whileCharging:
            closeChoosers()
            keepAwake.start(.whileCharging)
        case .untilTime:
            choosingApp = false
            choosingTime.toggle()
        case .app:
            openApps = KeepAwakeController.openApps()
            choosingTime = false
            choosingApp.toggle()
        }
    }

    private func closeChoosers() {
        choosingApp = false
        choosingTime = false
    }

    // MARK: Time

    private var timeChooser: some View {
        HStack(spacing: 10) {
            Image(systemName: "alarm").foregroundStyle(.secondary)
            Text(L("Keep awake until")).font(.callout)
            DatePicker(L("Until a time…"), selection: $untilTime, displayedComponents: .hourAndMinute)
                .labelsHidden()
                .datePickerStyle(.stepperField)
            Spacer(minLength: 0)
            Button(L("Start"), action: startUntilTime)
                .controlSize(.small)
                .keyboardShortcut(.defaultAction)
        }
    }

    /// Ends at the next time the clock shows the chosen hour and minute: today, or tomorrow if it has passed.
    private func startUntilTime() {
        let time = Calendar.current.dateComponents([.hour, .minute], from: untilTime)
        let end = KeepAwakeSchedule.nextOccurrence(hour: time.hour ?? 0, minute: time.minute ?? 0, after: Date())
        closeChoosers()
        keepAwake.start(.until(end))
    }

    // MARK: Apps

    private var appList: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L("Keep awake while this app is open")).font(.callout)
            if openApps.isEmpty {
                Text(L("No other apps are open.")).font(.caption).foregroundStyle(.secondary)
            } else {
                // A fixed height: the panel sizes itself to its content, and a scroll view alone would collapse.
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: isWide ? 3 : 2), spacing: 2) {
                        ForEach(openApps, id: \.bundleID) { app in appRow(app) }
                    }
                }
                .frame(height: min(CGFloat((openApps.count + (isWide ? 2 : 1)) / (isWide ? 3 : 2)) * (Self.appRowHeight + 2), Self.appListMaxHeight))
            }
        }
    }

    private func appRow(_ app: KeepAwakeController.WatchedApp) -> some View {
        Button {
            closeChoosers()
            keepAwake.start(.app(app))
        } label: {
            HStack(spacing: 6) {
                AppIcon(bundleID: app.bundleID)
                Text(app.name).font(.caption).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 6)
            .frame(height: Self.appRowHeight)
            .contentShape(Rectangle())
            .hoverHighlight()
        }
        .buttonStyle(.plain)
    }

    private static let appRowHeight: CGFloat = 26
    private static let appListMaxHeight: CGFloat = 140

    // MARK: Mouse and notes

    private var mouseCard: some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: "cursorarrow.motionlines").font(.body).foregroundStyle(.secondary).frame(width: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text(L("Move the mouse when idle")).font(.callout)
                Text(L("While you are away, the cursor moves a little, so apps see you as active. Settings says how soon."))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Toggle(L("Move the mouse when idle"), isOn: $keepAwake.movesMouse)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
        }
        .tabCard()
    }

    /// What needs attention: the missing mouse access, the helper's setup, the last error.
    @ViewBuilder
    private var notes: some View {
        if keepAwake.movesMouse, !keepAwake.hasMouseAccess {
            HelperNote(text: L("Moving the mouse needs Sysbar to be allowed in System Settings → Privacy & Security → Accessibility.")) {
                Button(L("Open System Settings")) { keepAwake.openMouseAccessSettings() }
            }
        }
        // Only the lid needs the helper.
        if KeepAwakeController.hasLid { helperState }
        if let error = keepAwake.lastError ?? (KeepAwakeController.hasLid ? helper.setupError : nil) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(error).font(.caption).foregroundStyle(LoadLevel.high.color)
                Spacer(minLength: 0)
                if helper.isUnresponsive {
                    Button(L("Set up again")) { Task { await helper.reinstall() } }.controlSize(.small)
                }
            }
        }
    }

    @ViewBuilder
    private var helperState: some View {
        switch helper.state {
        case .ready:
            EmptyView()
        case .needsApproval:
            HelperNote(text: L("Allow Sysbar's helper in System Settings → General → Login Items to keep the Mac awake.")) {
                Button(L("Open System Settings")) { helper.openApprovalSettings() }
            }
        case .notInstalled:
            HelperNote(text: L("Keeping the Mac awake needs a small helper, set up once with your administrator approval.")) {
                Button(L("Set up…")) { helper.install() }
            }
        case .unavailable:
            HelperNote(text: L("Keeping the Mac awake needs a signed copy of Sysbar.")) { EmptyView() }
        }
    }
}

/// Keep awake's icon, large, in a disc that takes the accent while the Mac is kept awake, and a ring
/// around it that empties as a set time runs out.
private struct StateDisc: View {
    let isActive: Bool
    /// What is left of a set time, 0...1; nil without one.
    let remaining: Double?

    var body: some View {
        ZStack {
            Circle().fill(isActive ? Color.accentColor.opacity(0.2) : Color.primary.opacity(0.07))
                .padding(6)
            Circle().stroke(Color.primary.opacity(isActive ? 0.08 : 0), lineWidth: 4)
            if let remaining {
                Circle().trim(from: 0, to: remaining)
                    .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .motion(.linear(duration: 1), value: remaining)
            } else if isActive {
                Circle().stroke(Color.accentColor.opacity(0.6), lineWidth: 4)
            }
            KeepAwakeIcon(isKeptAwake: isActive, size: 24)
                .foregroundStyle(isActive ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
        }
        .padding(2)
        .accessibilityHidden(true)
    }
}

/// An app's icon, found by its bundle identifier.
private struct AppIcon: View {
    let bundleID: String

    var body: some View {
        Image(nsImage: icon).resizable().frame(width: 16, height: 16)
    }

    private var icon: NSImage {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            return NSWorkspace.shared.icon(for: .application)
        }
        return NSWorkspace.shared.icon(forFile: url.path)
    }
}
