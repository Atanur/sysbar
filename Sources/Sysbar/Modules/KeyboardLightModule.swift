import AppKit
import Combine
import SysbarCore

/// Keyboard light: turns the MacBook's keyboard backlight on and off, runs its modes, and lets Sysbar's
/// other features say something with it: a timer ending, the Mac running hot, a recording going on.
@MainActor
final class KeyboardLightModule: SysbarModule {
    /// How many times the light blinks when a timer ends.
    private static let timerBlinks = 3

    let feature = FeatureID.keyboardLight
    private unowned let host: ModuleHost
    private let controller = KeyboardLightController.shared
    private var subscriptions = Set<AnyCancellable>()
    private var watchesTimers = false

    private var preferences: Preferences { host.preferences }
    private var isOn: Bool { preferences.keyboardLightEnabled && KeyboardLightController.isAvailableHere }

    init(host: ModuleHost) {
        self.host = host
        // What is recorded is shown by the island; the light follows the same state.
        host.island.$dictation.map { _ in () }.merge(with: host.island.$meeting.map { _ in () })
            .receive(on: RunLoop.main)
            .sink { [weak self] in self?.updateRecordingSignal() }
            .store(in: &subscriptions)
    }

    func panelWillOpen() { controller.refresh() }

    /// Runs the chosen mode while the extension is on, and ends it, putting the light back, when it is off.
    func sync() {
        guard isOn else { return controller.stopMode() }
        watchTimers()
        controller.configureMode(preferences.keyboardLightMode, settings: KeyboardLightModeSettings(
            idleSeconds: preferences.keyboardLightIdleSeconds,
            restingPercent: preferences.keyboardLightResting, typingPercent: preferences.keyboardLightTyping,
            breathLowPercent: preferences.keyboardLightBreathLow, breathHighPercent: preferences.keyboardLightBreathHigh,
            breathSeconds: preferences.keyboardLightBreathSeconds
        ))
        updateRecordingSignal()
        updateHeatSignal()
    }

    func appWillTerminate() { controller.stopMode() }

    func receive(_ snapshot: Snapshot) { updateHeatSignal() }

    func uninstall() {
        controller.stopMode()
        controller.forgetSavedLevel()
    }

    // MARK: Signals

    /// The timers exist only once their module is made, so they are looked for when settings sync.
    private func watchTimers() {
        guard !watchesTimers, let timers = host.island.timers else { return }
        watchesTimers = true
        timers.$alert
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] alert in self?.timerAlertChanged(alert) }
            .store(in: &subscriptions)
    }

    private func timerAlertChanged(_ alert: TimerAlert?) {
        guard isOn, preferences.keyboardLightFlashesForTimers, let alert else { return }
        // Coming back to the Mac is not something ending.
        if case .returned = alert { return }
        controller.flash(count: Self.timerBlinks)
    }

    private func updateHeatSignal() {
        let hot = isOn && preferences.keyboardLightPulsesForHeat && host.heatWarning != nil
        controller.setSignal(.heat, active: hot)
    }

    private func updateRecordingSignal() {
        var recording = false
        if case .recording = host.island.dictation { recording = true }
        if case .recording = host.island.meeting { recording = true }
        controller.setSignal(.recording, active: isOn && preferences.keyboardLightDimsForRecording && recording)
    }

    // MARK: Island and commands

    func notchFeature(_ snapshot: Snapshot) -> NotchFeature? {
        guard isOn else { return nil }
        // A mode that sets the brightness itself changes it all the time: the icon shows the mode instead.
        let mode = preferences.keyboardLightMode
        let value = mode.setsBrightnessItself ? mode.title : controller.isOn ? L("On") : L("Off")
        return NotchFeature(section: .keyboardLight, kind: .keyboardLight(isOn: mode.setsBrightnessItself || controller.isOn), value: value)
    }

    func commandItems() -> [CommandItem] {
        // A mode that sets the brightness itself leaves nothing to switch by hand.
        guard isOn, !preferences.keyboardLightMode.setsBrightnessItself else { return [] }
        controller.refresh()
        let words = ["keyboard", "backlight", "light", "keyboard light", L("Keyboard light")]
        let titleOn = L("Turn Keyboard Light On"), titleOff = L("Turn Keyboard Light Off")
        return [
            sysbarCommand("keyboardLight.toggle", controller.isOn ? titleOff : titleOn, "light.max", keywords: words) { [weak self] in
                self?.controller.toggle()
            },
        ]
    }
}

extension KeyboardLightModule: ProfileActionProvider {
    var profileActionProvider: ProfileActionProvider? { self }

    var profileActionOptions: [ProfileActionOption] {
        let here = KeyboardLightController.isAvailableHere
        let modes = KeyboardLightMode.allCases.enumerated().map { index, mode in
            ProfileActionOption(
                id: "keyboardLight.mode.\(mode.rawValue)", action: .keyboardLightMode(mode), title: mode.title,
                subtitle: L("Mode"), symbol: mode.symbol, group: .keyboardLight, order: 2 + index, isAvailable: here
            )
        }
        return [
            ProfileActionOption(
                id: "keyboardLight.on", action: .keyboardLight(.on(percent: 50)), title: L("On"),
                subtitle: L("At a brightness you choose"), symbol: "light.max", group: .keyboardLight,
                order: 0, isAvailable: here
            ),
            ProfileActionOption(
                id: "keyboardLight.off", action: .keyboardLight(.off), title: L("Off"),
                subtitle: "", symbol: "light.min", group: .keyboardLight, order: 1, isAvailable: here
            ),
        ] + modes
    }

    func handles(_ action: ProfileAction) -> Bool {
        switch action {
        case .keyboardLight, .keyboardLightMode: true
        default: false
        }
    }

    func captureProfileBaseline(for action: ProfileAction) -> ProfileBaseline {
        if case .keyboardLightMode = action {
            let previous = preferences.keyboardLightMode
            return ProfileBaseline { [weak self] in self?.preferences.keyboardLightMode = previous }
        }
        controller.refresh()
        let wasOn = controller.isOn
        let level = controller.level
        return ProfileBaseline { [weak self] in
            guard let self else { return }
            if wasOn {
                _ = self.controller.setLevel(level)
            } else {
                _ = self.controller.setOn(false)
            }
        }
    }

    func applyProfileAction(_ action: ProfileAction) {
        if case .keyboardLightMode(let mode) = action {
            preferences.keyboardLightMode = mode
            return
        }
        guard case .keyboardLight(let light) = action else { return }
        switch light {
        case .off:
            _ = controller.setOn(false)
        case .on(let percent):
            _ = controller.setLevel(Float(min(max(percent, 1), 100)) / 100)
        }
    }
}

extension KeyboardLightMode {
    @MainActor var title: String {
        switch self {
        case .manual: L("Manual")
        case .offWhenIdle: L("Off when idle")
        case .typingGlow: L("Typing glow")
        case .breathing: L("Breathing")
        case .typingSpeed: L("Typing speed")
        }
    }

    var symbol: String {
        switch self {
        case .manual: "hand.point.up.left"
        case .offWhenIdle: "moon.zzz"
        case .typingGlow: "keyboard"
        case .breathing: "wind"
        case .typingSpeed: "speedometer"
        }
    }
}
