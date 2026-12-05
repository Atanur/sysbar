import AppKit
import SysbarCore

/// The Command Bar: apps, files, tools and every module's commands from one shortcut or the
/// island's button. It is made the first time it is used.
@MainActor
final class CommandBarModule: SysbarModule {
    let feature = FeatureID.commandBar
    private unowned let host: ModuleHost
    /// Whether the bar has been made, so turning it off closes it without making it first.
    private(set) var isMade = false

    private(set) lazy var bar: CommandBarController = {
        isMade = true
        let bar = CommandBarController(preferences: host.preferences) { [weak self] in self?.host.allCommandItems() ?? [] }
        bar.openSettings = { [weak self] in self?.host.openSettings(page: $0) }
        return bar
    }()

    init(host: ModuleHost) {
        self.host = host
    }

    private var isOn: Bool { host.preferences.commandBarEnabled }

    func sync() {
        if !isOn, isMade { bar.close() }
    }

    var shortcuts: [UInt32: KeyShortcut] {
        guard isOn, let shortcut = host.preferences.commandBarShortcut else { return [:] }
        return [ShelfHotKeys.commandBar: shortcut]
    }

    func shortcutPressed(_ id: UInt32) -> Bool {
        guard id == ShelfHotKeys.commandBar else { return false }
        bar.toggle()
        return true
    }

    var notchStatuses: [NotchStatusInfo] {
        isOn ? [NotchStatusInfo(status: .commandBar, title: L("Command Bar"), value: L("Opens the Command Bar"))] : []
    }

    func statusClicked(_ status: NotchStatus) -> Bool {
        guard status == .commandBar else { return false }
        bar.open()
        return true
    }

    func uninstall() {
        for key in ["commandBarUsage", "commandBarCurrencyRates", "commandBarCurrencyFetched"] {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }
}
