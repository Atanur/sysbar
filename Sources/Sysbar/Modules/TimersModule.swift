import AppKit
import SysbarCore

/// Timers: focus rounds, countdowns and a stopwatch, in their own tab, as rings on the island, and
/// from the Command Bar, where a typed duration starts a countdown. Their own menu bar item and the
/// island's preview belong to the app around it, which asks this module's controller.
@MainActor
final class TimersModule: SysbarModule {
    let feature = FeatureID.timers
    private unowned let host: ModuleHost
    let controller: TimerController

    private var isOn: Bool { host.preferences.timerEnabled }

    init(host: ModuleHost) {
        self.host = host
        controller = TimerController(preferences: host.preferences)
        controller.onAlert = { [weak host] _ in host?.showSection(.timer) }
    }

    func sync() { controller.sync() }
    func appWillTerminate() { controller.appWillTerminate() }

    func uninstall() { UserDefaults.standard.removeObject(forKey: "timerBoard") }

    func notchFeature(_ snapshot: Snapshot) -> NotchFeature? {
        guard isOn else { return nil }
        let rings = controller.rings
        return NotchFeature(
            section: .timer, kind: .timer(count: rings.count),
            value: rings.map { "\($0.title) \($0.time)" }.joined(separator: ", ")
        )
    }

    /// What a duration typed in the Command Bar does: a countdown, shown on the Timers tab.
    var startCountdown: ((TimeInterval) -> Void)? {
        guard isOn else { return nil }
        return { [weak self] seconds in
            self?.controller.addCountdown(seconds: seconds, name: "")
            self?.host.showSection(.timer)
        }
    }

    func commandItems() -> [CommandItem] {
        guard isOn else { return [] }
        let show: @MainActor () -> Void = { [weak self] in self?.host.showSection(.timer) }
        var items = [sysbarCommand("timers", L("Timers"), "timer", keywords: ["timer", "countdown"], perform: show)]
        items.append(controller.isFocusing
            ? sysbarCommand("focus.stop", L("Stop Focus"), "stop.circle", keywords: ["focus", "pomodoro"]) { [weak self] in
                self?.controller.stopFocus()
            }
            : sysbarCommand("focus.start", L("Start Focus"), "brain.head.profile", keywords: ["focus", "pomodoro"]) { [weak self] in
                self?.controller.startFocus(label: "")
                show()
            })
        let running = controller.board.stopwatch?.clock.isRunning == true
        items.append(sysbarCommand(
            "stopwatch", running ? L("Pause the Stopwatch") : L("Start the Stopwatch"), "stopwatch",
            keywords: ["stopwatch", L("Stopwatch")]
        ) { [weak self] in
            self?.controller.toggleStopwatch()
            show()
        })
        return items
    }
}

extension TimersModule: ProfileActionProvider {
    var profileActionProvider: ProfileActionProvider? { self }

    var profileActionOptions: [ProfileActionOption] {
        [
            ProfileActionOption(
                id: "timer.startFocus", action: .timer(.startFocus), title: L("Start Focus"),
                subtitle: "", symbol: "brain.head.profile", group: .timers, order: 0
            ),
            ProfileActionOption(
                id: "timer.stopFocus", action: .timer(.stopFocus), title: L("Stop Focus"),
                subtitle: "", symbol: "stop.circle", group: .timers, order: 1
            ),
        ]
    }

    func handles(_ action: ProfileAction) -> Bool {
        if case .timer = action { return true }
        return false
    }

    func captureProfileBaseline(for action: ProfileAction) -> ProfileBaseline {
        let wasFocusing = controller.isFocusing
        return ProfileBaseline { [weak self] in
            guard let self else { return }
            if wasFocusing {
                if !self.controller.isFocusing { self.controller.startFocus(label: "") }
            } else if self.controller.isFocusing {
                self.controller.stopFocus()
            }
        }
    }

    func applyProfileAction(_ action: ProfileAction) {
        guard case .timer(let choice) = action else { return }
        switch choice {
        case .startFocus:
            if !controller.isFocusing { controller.startFocus(label: "") }
        case .stopFocus:
            if controller.isFocusing { controller.stopFocus() }
        }
    }
}
