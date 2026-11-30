import AppKit
import SwiftUI
import SysbarCore

/// The timers: whether they are on, how long focus and the breaks last, what stepping away does,
/// the Focus that rounds turn on, and how a timer ending is told.
struct TimerSettingsPage: View {
    @ObservedObject var preferences: Preferences
    /// Whether the two shortcuts exist; nil until Shortcuts has been asked.
    @State private var hasShortcuts: Bool?

    var body: some View {
        SettingsPageScaffold(page: .timer) {
            SettingsGroup(footer: L("A pomodoro, countdowns and a stopwatch, in a tab of their own. Running timers show as rings on the island; rest the pointer on them, or open the tab, for their times.")) {
                SettingsRow(symbol: "timer", title: L("Timers"), subtitle: L("Adds the Timers tab and its item on the island.")) {
                    RowToggle(isOn: $preferences.timerEnabled)
                }
            }

            Group {
                SettingsGroup(title: L("Focus"), footer: L("Off: each break and each round starts with a click.")) {
                    SettingsRow(title: L("Focus")) { minutes(L("Focus"), \.focus, FocusPlan.focusMinutes) }
                    RowDivider(inset: 12)
                    SettingsRow(title: L("Short break")) { minutes(L("Short break"), \.shortBreak, FocusPlan.shortBreakMinutes) }
                    RowDivider(inset: 12)
                    SettingsRow(title: L("Long break")) { minutes(L("Long break"), \.longBreak, FocusPlan.longBreakMinutes) }
                    RowDivider(inset: 12)
                    SettingsRow(title: L("Long break after")) {
                        menu(L("Long break after"), plan(\.rounds), FocusPlan.roundChoices) { L("%@ rounds", "\($0)") }
                    }
                    RowDivider(inset: 12)
                    SettingsRow(title: L("Start the next part by itself")) {
                        RowToggle(isOn: $preferences.timerAutoAdvance)
                    }
                }

                SettingsGroup(
                    title: L("When you step away"),
                    footer: L("Focus and the stopwatch stop where they were when you left; breaks and countdowns go on. The cursor that keep awake moves does not count as you.")
                ) {
                    SettingsRow(symbol: "figure.walk", title: L("Pause when away")) {
                        RowToggle(isOn: $preferences.timerPausesWhenAway)
                    }
                    RowDivider(inset: 12)
                    SettingsRow(title: L("Away after")) {
                        menu(L("Away after"), $preferences.timerAwayMinutes, TimerAwayPolicy.minuteChoices) {
                            TimerController.length(TimeInterval($0 * 60))
                        }
                    }
                    .disabled(!preferences.timerPausesWhenAway)
                    RowDivider(inset: 12)
                    SettingsRow(title: L("Ask when you come back"), subtitle: L("Off: the timers carry on where they stopped.")) {
                        RowToggle(isOn: $preferences.timerAsksOnReturn)
                    }
                    .disabled(!preferences.timerPausesWhenAway)
                }

                SettingsGroup(
                    title: L("Focus mode"),
                    footer: L("In Shortcuts, make two shortcuts named “%1$@” and “%2$@”, each with the Set Focus action turning your Focus on or off. Sysbar runs them as focus rounds start and end.", TimerController.focusOnShortcut, TimerController.focusOffShortcut)
                ) {
                    SettingsRow(symbol: "moon", title: L("Turn on a Focus during focus rounds")) {
                        RowToggle(isOn: $preferences.timerFocusMode)
                    }
                    RowDivider(inset: 12)
                    SettingsRow(symbol: "square.stack.3d.up", title: L("Shortcuts"), subtitle: shortcutsText) {
                        Button(L("Open Shortcuts")) { openShortcuts() }
                    }
                }

                SettingsGroup(title: L("Alerts and menu bar"), footer: L("When a timer ends, the island or the menu bar's panel opens on the Timers tab. The menu bar item is used while Sysbar is in the menu bar.")) {
                    SettingsRow(symbol: "speaker.wave.2", title: L("Sound")) {
                        Picker(L("Sound"), selection: soundBinding) {
                            Text(L("None")).tag("")
                            ForEach(TimerSound.choices, id: \.self) { Text($0).tag($0) }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .fixedSize()
                    }
                    RowDivider(inset: 12)
                    SettingsRow(symbol: "menubar.rectangle", title: L("Menu bar item")) {
                        menu(L("Menu bar item"), $preferences.timerMenuBar, TimerMenuBarItem.allCases) { $0.title }
                    }
                    RowDivider(inset: 12)
                    SettingsRow(symbol: "cup.and.saucer", title: L("Keep the Mac awake while a timer runs")) {
                        RowToggle(isOn: $preferences.timerKeepsAwake)
                    }
                }
            }
            .disabled(!preferences.timerEnabled)
        }
        .task { hasShortcuts = await TimerController.hasFocusShortcuts() }
    }

    private var shortcutsText: String {
        switch hasShortcuts {
        case nil: L("Looking…")
        case true?: L("Both shortcuts are there.")
        case false?: L("Not found yet.")
        }
    }

    /// Choosing a sound plays it.
    private var soundBinding: Binding<String> {
        Binding(
            get: { preferences.timerSound },
            set: { name in
                preferences.timerSound = name
                if !name.isEmpty { NSSound(named: name)?.play() }
            }
        )
    }

    private func openShortcuts() {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.shortcuts") else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        // Looked at again, once the user may have made them.
        Task {
            try? await Task.sleep(for: .seconds(5))
            hasShortcuts = await TimerController.hasFocusShortcuts()
        }
    }

    private func plan(_ part: WritableKeyPath<PlanParts, Int>) -> Binding<Int> {
        Binding(
            get: { PlanParts(preferences.timerPlan)[keyPath: part] },
            set: { value in
                var parts = PlanParts(preferences.timerPlan)
                parts[keyPath: part] = value
                preferences.timerPlan = parts.plan
            }
        )
    }

    private func minutes(_ title: String, _ part: WritableKeyPath<PlanParts, Int>, _ values: [Int]) -> some View {
        menu(title, plan(part), values) { TimerController.length(TimeInterval($0 * 60)) }
    }

    private func menu<Value: Hashable>(
        _ title: String, _ selection: Binding<Value>, _ values: [Value], label: @escaping (Value) -> String
    ) -> some View {
        Picker(title, selection: selection) {
            ForEach(values, id: \.self) { Text(label($0)).tag($0) }
        }
        .labelsHidden()
        .pickerStyle(.menu)
        // Held wide enough for the longest choice: sized only to fit, it was cut to its first digit.
        .frame(minWidth: 110, alignment: .trailing)
        .fixedSize()
    }
}

/// The plan's parts, editable one at a time for the pickers.
private struct PlanParts {
    var focus: Int
    var shortBreak: Int
    var longBreak: Int
    var rounds: Int

    init(_ plan: FocusPlan) {
        focus = plan.focus
        shortBreak = plan.shortBreak
        longBreak = plan.longBreak
        rounds = plan.rounds
    }

    var plan: FocusPlan { FocusPlan(focus: focus, shortBreak: shortBreak, longBreak: longBreak, rounds: rounds) }
}

extension TimerMenuBarItem {
    var title: String {
        switch self {
        case .whileRunning: L("While a timer runs")
        case .always: L("Always")
        case .never: L("Never")
        }
    }
}
