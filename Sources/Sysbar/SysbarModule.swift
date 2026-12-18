import AppKit
import SysbarCore

/// What a module may ask of the app around it: to show the panel on a tab, open Settings, close the
/// island, or redraw what the island shows.
@MainActor
protocol ModuleHost: AnyObject {
    var preferences: Preferences { get }
    func showSection(_ section: PopoverSection)
    func openSettings(page: SettingsPage?)
    func closeIsland()
    /// Something the island shows for the module changed between two samples.
    func moduleChanged()
    /// Every command Sysbar and its modules offer now, for the Command Bar.
    func allCommandItems() -> [CommandItem]
    /// The heat warning while there is one: its level, and what it says.
    var heatWarning: (level: LoadLevel, text: String)? { get }
    /// What the island's items draw from, for a module's live state there.
    var island: NotchFeatureModel { get }
    /// Whether Sysbar is in the island now; when it is in the menu bar, a module's state that comes
    /// and goes shows in a menu bar item of its own.
    var isInIsland: Bool { get }
}

/// Removes one of Sysbar's own modules: set by the app, called from the Extensions page.
@MainActor
enum ModuleRemoval {
    static var remove: ((FeatureID) -> Void)?
}

/// One of Sysbar's own features, built in the way an extension is: everything it adds to Sysbar comes
/// from here — its global shortcuts, its icon or glyph on the island, its Command Bar commands — and
/// the app holds no code of its own for it. Each part has a default, so a module gives only what it has.
@MainActor
protocol SysbarModule: AnyObject {
    var feature: FeatureID { get }

    /// Starts or stops what it runs to match its settings; called at launch and whenever they change.
    func sync()
    func appWillTerminate()
    /// Each new sample of this Mac.
    func receive(_ snapshot: Snapshot)
    /// The panel is about to open: a moment to read again what may have changed outside Sysbar.
    func panelWillOpen()
    /// Undoes what it left on the Mac and forgets its settings' state, as it is removed.
    func uninstall()
    /// The folders of what it keeps, which go to the Trash as it is removed.
    var dataFolders: [URL] { get }

    /// Its global shortcuts while it is on, by the id `shortcutPressed` gets.
    var shortcuts: [UInt32: KeyShortcut] { get }
    /// Whether it handled the shortcut.
    func shortcutPressed(_ id: UInt32) -> Bool
    func shortcutReleased(_ id: UInt32)
    /// Told after registering which of its shortcuts another app holds.
    func shortcutsRegistered(failed: Set<UInt32>)

    /// Its tab's icon on the island, while it is on.
    func notchFeature(_ snapshot: Snapshot) -> NotchFeature?
    /// Its glyphs on the island: a recording's, or its launcher.
    var notchStatuses: [NotchStatusInfo] { get }
    /// Whether it handled a click on one of the island's glyphs.
    func statusClicked(_ status: NotchStatus) -> Bool

    /// Its commands in the Command Bar, while it is on.
    func commandItems() -> [CommandItem]
    /// Actions this extension offers to Profiles, if any. A module that offers some returns itself
    /// as a `ProfileActionProvider`, so the picker and the runner discover its actions without a
    /// central list.
    var profileActionProvider: ProfileActionProvider? { get }
}

extension SysbarModule {
    func sync() {}
    func appWillTerminate() {}
    func receive(_ snapshot: Snapshot) {}
    func panelWillOpen() {}
    func uninstall() {}
    var dataFolders: [URL] { [] }
    var shortcuts: [UInt32: KeyShortcut] { [:] }
    func shortcutPressed(_ id: UInt32) -> Bool { false }
    func shortcutReleased(_ id: UInt32) {}
    func shortcutsRegistered(failed: Set<UInt32>) {}
    func notchFeature(_ snapshot: Snapshot) -> NotchFeature? { nil }
    var notchStatuses: [NotchStatusInfo] { [] }
    func statusClicked(_ status: NotchStatus) -> Bool { false }
    func commandItems() -> [CommandItem] { [] }
    var profileActionProvider: ProfileActionProvider? { nil }

    /// A command of Sysbar's own, named as the others are.
    func sysbarCommand(
        _ id: String, _ title: String, _ symbol: String, keywords: [String] = [], subtitle: String = "Sysbar",
        perform: @escaping @MainActor () -> Void
    ) -> CommandItem {
        CommandItem(
            id: "sysbar:\(id)", title: title, subtitle: subtitle, icon: .symbol(symbol), keywords: keywords + ["sysbar"],
            action: .perform(perform)
        )
    }
}
