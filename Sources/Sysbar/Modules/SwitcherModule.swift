import AppKit
import SysbarCore

/// The Switcher: every open window under the notch, from a shortcut (it can take ⌘⇥ from macOS) or
/// the island's button.
@MainActor
final class SwitcherModule: SysbarModule {
    let feature = FeatureID.switcher
    private unowned let host: ModuleHost
    let switcher: SwitcherController

    init(host: ModuleHost) {
        self.host = host
        switcher = SwitcherController(preferences: host.preferences)
    }

    func appWillTerminate() { switcher.appWillTerminate() }

    var shortcuts: [UInt32: KeyShortcut] {
        guard let switching = switcher.shortcuts else { return [:] }
        var shortcuts = [ShelfHotKeys.switcher: switching.forward]
        shortcuts[ShelfHotKeys.switcherBackward] = switching.backward
        return shortcuts
    }

    /// After registering: a shortcut another app holds leaves the system's ⌘⇥ where it was.
    func shortcutsRegistered(failed: Set<UInt32>) {
        switcher.sync(registered: !failed.contains(ShelfHotKeys.switcher))
    }

    func shortcutPressed(_ id: UInt32) -> Bool {
        switch id {
        case ShelfHotKeys.switcher: switcher.pressed(backward: false)
        case ShelfHotKeys.switcherBackward: switcher.pressed(backward: true)
        default: return false
        }
        return true
    }

    var notchStatuses: [NotchStatusInfo] {
        guard host.preferences.switcherEnabled else { return [] }
        return [NotchStatusInfo(status: .switcher, title: L("Switcher"), value: L("Opens the switcher"))]
    }

    func statusClicked(_ status: NotchStatus) -> Bool {
        guard status == .switcher else { return false }
        switcher.openFromClick()
        return true
    }

    func uninstall() {
        UserDefaults.standard.removeObject(forKey: "switcherOwnsCommandTab")
    }
}
