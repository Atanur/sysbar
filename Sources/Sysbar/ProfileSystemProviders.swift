import Foundation
import OSLog
import SysbarCore

/// Low Power Mode while a profile is on. macOS lets only an administrator change it, so it goes
/// through Sysbar's helper, the same one that runs the fans; without the helper set up, the action
/// does nothing and says so in the log. The setting lasts until changed, so what it was is also
/// written down while a profile has changed it, and put back at the next launch if Sysbar was closed first.
@MainActor
final class LowPowerProfileProvider: ProfileActionProvider {
    nonisolated private static let log = Logger(subsystem: "com.atanur.sysbar", category: "profiles")
    private static let pendingKey = "profileLowPowerBaseline"

    private let helper: HelperConnection
    private let defaults: UserDefaults

    init(helper: HelperConnection, defaults: UserDefaults = .standard) {
        self.helper = helper
        self.defaults = defaults
        if defaults.object(forKey: Self.pendingKey) != nil {
            send(defaults.bool(forKey: Self.pendingKey), clearingPending: true)
        }
    }

    var profileActionOptions: [ProfileActionOption] {
        let here = PowerManagementSetting.readLowPowerMode() != nil
        let note = helper.state == .ready ? "" : L("Needs Sysbar's helper, set up in the Keep awake or Fans tab")
        return [
            ProfileActionOption(
                id: "lowPower.on", action: .lowPowerMode(true), title: L("Low Power Mode on"), subtitle: note,
                symbol: "bolt.badge.minus", group: .mac, order: 1, isAvailable: here
            ),
            ProfileActionOption(
                id: "lowPower.off", action: .lowPowerMode(false), title: L("Low Power Mode off"), subtitle: note,
                symbol: "bolt", group: .mac, order: 2, isAvailable: here
            ),
        ]
    }

    func handles(_ action: ProfileAction) -> Bool {
        if case .lowPowerMode = action { return true }
        return false
    }

    func captureProfileBaseline(for action: ProfileAction) -> ProfileBaseline {
        let before = ProcessInfo.processInfo.isLowPowerModeEnabled
        defaults.set(before, forKey: Self.pendingKey)
        return ProfileBaseline { [weak self] in self?.send(before, clearingPending: true) }
    }

    func applyProfileAction(_ action: ProfileAction) {
        guard case .lowPowerMode(let on) = action, ProcessInfo.processInfo.isLowPowerModeEnabled != on else { return }
        send(on, clearingPending: false)
    }

    private func send(_ on: Bool, clearingPending: Bool) {
        Task { [helper, defaults] in
            let outcome = await helper.perform { remote, reply in remote.setLowPowerMode(enabled: on, reply: reply) }
            switch outcome {
            case .done:
                if clearingPending { defaults.removeObject(forKey: Self.pendingKey) }
            case .notReady:
                Self.log.notice("Low Power Mode was not changed: Sysbar's helper is not set up")
            case .failed(let reason):
                Self.log.error("Low Power Mode was not changed: \(reason, privacy: .public)")
            }
        }
    }
}

/// Which display is the main one and whether the others mirror it, while a profile is on.
/// Each goes back to how it was.
@MainActor
final class DisplayRoutingProfileProvider: ProfileActionProvider {
    var profileActionOptions: [ProfileActionOption] {
        let several = DisplayRouting.hasSeveral
        let mirror = [
            ProfileActionOption(
                id: "mirror.on", action: .mirrorDisplays(true), title: L("Mirror displays"),
                subtitle: L("The other displays show what the main display shows"),
                symbol: "rectangle.on.rectangle", group: .displays, order: 0, isAvailable: several
            ),
            ProfileActionOption(
                id: "mirror.off", action: .mirrorDisplays(false), title: L("Stop mirroring"),
                subtitle: "", symbol: "rectangle.2.swap", group: .displays, order: 1, isAvailable: several
            ),
        ]
        let mains = DisplayRouting.displays().enumerated().map { index, display in
            ProfileActionOption(
                id: "mainDisplay.\(display.key)", action: .mainDisplay(key: display.key, name: display.name),
                title: L("Main display: %@", display.name), subtitle: L("Where the menu bar and new windows go"),
                symbol: "display", group: .displays, order: 2 + index, isAvailable: several
            )
        }
        return mirror + mains
    }

    func handles(_ action: ProfileAction) -> Bool {
        switch action {
        case .mirrorDisplays, .mainDisplay: true
        default: false
        }
    }

    func captureProfileBaseline(for action: ProfileAction) -> ProfileBaseline {
        switch action {
        case .mirrorDisplays:
            let was = DisplayRouting.isMirroring
            return ProfileBaseline { DisplayRouting.setMirroring(was) }
        case .mainDisplay:
            guard let was = DisplayRouting.mainDisplayKey else { return .none }
            return ProfileBaseline { DisplayRouting.setMain(key: was) }
        default:
            return .none
        }
    }

    func applyProfileAction(_ action: ProfileAction) {
        switch action {
        case .mirrorDisplays(let on):
            if DisplayRouting.isMirroring != on { DisplayRouting.setMirroring(on) }
        case .mainDisplay(let key, _):
            // A display that is not connected now is left alone; the profile still turns on.
            DisplayRouting.setMain(key: key)
        default:
            break
        }
    }
}
