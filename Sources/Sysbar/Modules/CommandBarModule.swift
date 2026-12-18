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

    static let ownsSpotlightKey = "commandBarOwnsSpotlight"

    func sync() {
        if !isOn, isMade { bar.close() }
        // ⌘Space is Spotlight's until the Command Bar takes it, and goes back as soon as it lets go.
        let wants = isOn && host.preferences.commandBarShortcut?.usesCommandSpace == true
        let owns = UserDefaults.standard.bool(forKey: Self.ownsSpotlightKey)
        if wants != owns || wants { setOwnsSpotlight(wants) }
    }

    func appWillTerminate() {
        if UserDefaults.standard.bool(forKey: Self.ownsSpotlightKey) { setOwnsSpotlight(false) }
    }

    func uninstall() {
        appWillTerminate()
        forgetData()
    }

    private func setOwnsSpotlight(_ owns: Bool) {
        WindowServer.setSpotlightShortcutEnabled(!owns)
        UserDefaults.standard.set(owns, forKey: Self.ownsSpotlightKey)
        CommandTabRestorer.holdsSpotlight = owns
        if owns { CommandTabRestorer.install() }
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

    private func forgetData() {
        for key in ["commandBarUsage", "commandBarCurrencyRates", "commandBarCurrencyFetched", "commandBarFileSearch", "commandBarPinnedFolders"] {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }
}
