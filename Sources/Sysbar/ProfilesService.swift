import AppKit
import CoreGraphics
import SysbarCore

/// Profiles: a core part of Sysbar, not an extension. Watches the charger, battery, open apps,
/// displays, idle time and the clock, and lets `ProfilesController` apply the one profile that
/// should be on. Profiles can drive any of Sysbar's extensions and the Mac's own settings.
@MainActor
final class ProfilesService {
    let controller: ProfilesController

    /// How often the clock, idle time and battery are looked at when Monitoring is not sampling.
    private static let tickSeconds: TimeInterval = 5
    /// Any kind of input, as CoreGraphics counts idle time.
    private static let anyInput = CGEventType(rawValue: ~0)!

    private let preferences: Preferences
    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []
    /// Bundle identifiers of running apps, kept up to date by launch and quit notifications.
    private var runningApps: Set<String> = []
    /// The last battery reading from Monitoring, used instead of reading it again on each tick.
    private var latestBattery: BatteryInfo?
    /// The profiles as they were last evaluated, to spot edits that need the active one reapplied.
    private var lastProfiles: [Profile]?

    init(
        preferences: Preferences, keepAwake: KeepAwakeController, fans: FanController,
        timers: TimerController, keyboardLight: KeyboardLightController
    ) {
        self.preferences = preferences
        controller = ProfilesController(
            preferences: preferences, keepAwake: keepAwake, keyboardLight: keyboardLight,
            fans: fans, timers: timers
        )
        runningApps = Self.currentRunningApps()
        observe()
    }

    /// Whether any enabled profile watches something, so the timer and notifications have work.
    private var hasAutomaticProfiles: Bool {
        preferences.profiles.contains { $0.isEnabled && !$0.triggers.isEmpty }
    }

    /// Starts or stops the timer to match the profiles and evaluates them; called at launch and
    /// whenever the settings change.
    func sync() {
        if hasAutomaticProfiles { startTimer() } else { stopTimer() }
        evaluate()
    }

    func receive(_ snapshot: Snapshot) {
        latestBattery = snapshot.battery
        evaluate()
    }

    func appWillTerminate() {
        stopTimer()
        controller.reset()
    }

    func commandItems() -> [CommandItem] {
        preferences.profiles.filter(\.isEnabled).map { profile in
            let id = profile.id
            let words = ["profile", "profiles", "mode", profile.name, L("Profiles")]
            if controller.isManualOverride(id) {
                return sysbarCommand(
                    "profiles.off.\(id.uuidString)", L("Turn off %@", profile.name), "stop.circle",
                    keywords: words, subtitle: L("Profiles")
                ) { [weak self] in
                    guard let self else { return }
                    self.controller.setManual(nil, profiles: self.preferences.profiles, context: self.currentContext())
                }
            }
            return sysbarCommand(
                "profiles.on.\(id.uuidString)", L("Turn on %@", profile.name), "play.circle",
                keywords: words, subtitle: L("Profiles")
            ) { [weak self] in
                guard let self else { return }
                self.controller.setManual(id, profiles: self.preferences.profiles, context: self.currentContext())
            }
        }
    }

    /// A command bar item of Profiles', named as the modules' commands are.
    private func sysbarCommand(
        _ id: String, _ title: String, _ symbol: String, keywords: [String] = [], subtitle: String = "Sysbar",
        perform: @escaping @MainActor () -> Void
    ) -> CommandItem {
        CommandItem(
            id: "sysbar:\(id)", title: title, subtitle: subtitle, icon: .symbol(symbol),
            keywords: keywords + ["sysbar"], action: .perform(perform)
        )
    }

    // MARK: Watching

    private func observe() {
        let workspace = NSWorkspace.shared.notificationCenter
        let names = [
            NSWorkspace.didLaunchApplicationNotification,
            NSWorkspace.didTerminateApplicationNotification,
            NSWorkspace.didWakeNotification,
        ]
        for name in names {
            observers.append(workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.systemChanged() }
            })
        }
        observers.append(NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.systemChanged() }
        })
    }

    /// An app opened or quit, a display changed, or the Mac woke.
    private func systemChanged() {
        runningApps = Self.currentRunningApps()
        guard hasAutomaticProfiles else { return }
        evaluate()
    }

    private func startTimer() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: Self.tickSeconds, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.evaluate() }
        }
        timer.tolerance = Self.tickSeconds / 5
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    private func evaluate() {
        let profiles = preferences.profiles
        let context = currentContext()
        if profiles != lastProfiles {
            lastProfiles = profiles
            controller.update(profiles: profiles, context: context)
        } else {
            controller.evaluate(profiles: profiles, context: context)
        }
    }

    // MARK: Context

    private static func currentRunningApps() -> Set<String> {
        Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
    }

    private func currentContext() -> ProfileContext {
        let battery = (preferences.monitoringEnabled ? latestBattery : nil) ?? BatteryProbe.read()
        let percent = battery.map { min(100, max(0, Int(($0.fraction * 100).rounded()))) }
        let external = NSScreen.screens.contains { screen in
            guard let id = screen.displayID else { return false }
            return CGDisplayIsBuiltin(id) == 0
        }
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: Self.anyInput)
        return ProfileContext(
            isPluggedIn: battery?.isPluggedIn ?? true, batteryPercent: percent, runningApps: runningApps,
            hasExternalDisplay: external, idleSeconds: idle, now: Date()
        )
    }
}
