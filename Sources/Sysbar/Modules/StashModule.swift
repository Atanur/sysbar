import AppKit
import SysbarCore

/// Stash: shelves of files and copies, filled by dropping on the island or with a shortcut. The
/// island's drop target and picker belong to the island itself, which asks this module for them.
@MainActor
final class StashModule: SysbarModule {
    let feature = FeatureID.stash
    private unowned let host: ModuleHost
    let controller: ShelfController

    private var preferences: Preferences { host.preferences }
    private var isOn: Bool { preferences.shelfEnabled }

    init(host: ModuleHost) {
        self.host = host
        controller = ShelfController(preferences: host.preferences)
    }

    func sync() { controller.sync() }

    var dataFolders: [URL] { [ShelfStashStore.directory(parentStored: preferences.shelfLocation)] }
    func appWillTerminate() { controller.appWillTerminate() }

    var shortcuts: [UInt32: KeyShortcut] {
        guard isOn else { return [:] }
        var shortcuts: [UInt32: KeyShortcut] = [:]
        shortcuts[ShelfHotKeys.newShelf] = preferences.shelfShortcuts["new"]
        shortcuts[ShelfHotKeys.newShelfFromClipboard] = preferences.shelfShortcuts["clipboard"]
        return shortcuts
    }

    func shortcutPressed(_ id: UInt32) -> Bool {
        switch id {
        case ShelfHotKeys.newShelf: controller.createStash(startRenaming: true, reveal: true)
        case ShelfHotKeys.newShelfFromClipboard: controller.addClipboard()
        default: return false
        }
        return true
    }

    func notchFeature(_ snapshot: Snapshot) -> NotchFeature? {
        guard isOn else { return nil }
        let items = controller.totalItemCount
        return NotchFeature(section: .stash, kind: .stash(items: items), value: items > 0 ? L("%@ items", "\(items)") : "")
    }

    func commandItems() -> [CommandItem] {
        guard isOn else { return [] }
        return [
            sysbarCommand("stash.new", L("New Stash"), Stash.symbol, keywords: ["stash"]) { [weak self] in
                self?.controller.createStash(startRenaming: true, reveal: true)
            },
            sysbarCommand("stash.clipboard", L("Add Clipboard to Stash"), Stash.symbol, keywords: ["stash", "clipboard"]) { [weak self] in
                self?.controller.addClipboard()
            },
        ]
    }
}
