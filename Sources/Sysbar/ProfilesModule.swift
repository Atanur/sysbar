import AppKit
import CoreGraphics
import SysbarCore

/// Profiles: watches the charger, battery, open apps, displays, idle time and the clock while it is
/// on, and lets `ProfilesController` apply the one profile that should be on. Also reacts at once
/// to apps opening or closing, an external display changing and the Mac waking.
@MainActor
final class ProfilesModule: SysbarModule {
    let feature = FeatureID.profiles
    private unowned let host: ModuleHost
    let controller: ProfilesController

    /// How often the clock, idle time and battery are looked at when Monitoring is not sampling.
    private static let tickSeconds: TimeInterval = 5
    /// Any kind of input, as CoreGraphics counts idle time.
    private static let anyInput = CGEventType(rawValue: ~0)!

    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []
    /// Bundle identifiers of running apps, kept up to date by launch and quit notifications.
    private var runningApps: Set<String> = []
    /// The last battery reading from Monitoring, used instead of reading it again on each tick.
    private var latestBattery: BatteryInfo?
    /// The profiles as they were last evaluated, to spot edits that need the active one reapplied.
    private var lastProfiles: [Profile]?

    private var preferences: Preferences { host.preferences }
    private var isOn: Bool { preferences.profilesEnabled }

    init(host: ModuleHost, keepAwake: KeepAwakeController) {
        self.host = host
        controller = ProfilesController(keepAwake: keepAwake, keyboardLight: .shared)
        runningApps = Self.currentRunningApps()
        observe()
    }

    /// Starts or stops what it runs to match its settings; called at launch and whenever they change.
    func sync() {
        guard isOn else {
            stopWatching()
            if controller.activeProfileID != nil || controller.manualProfileID != nil {
                controller.reset()
            }
            lastProfiles = nil
            return
        }
        startTimer()
        evaluate()
    }

    func receive(_ snapshot: Snapshot) {
        latestBattery = snapshot.battery
        guard isOn else { return }
        evaluate()
    }

    func appWillTerminate() {
        stopWatching()
        controller.reset()
    }

    func uninstall() {
        stopWatching()
        controller.reset()
    }

    func commandItems() -> [CommandItem] {
        guard isOn else { return [] }
        return preferences.profiles.filter(\.isEnabled).map { profile in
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
        guard isOn else { return }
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

    private func stopWatching() {
        timer?.invalidate()
        timer = nil
    }

    private func evaluate() {
        guard isOn else { return }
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
