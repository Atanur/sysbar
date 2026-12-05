import AppKit
import SysbarCore

/// Clipboard history: what you copy, kept on this Mac, with a panel of its own and a tab. A copy can
/// go into a stash while Stash is on.
@MainActor
final class ClipboardModule: SysbarModule {
    let feature = FeatureID.clipboard
    private unowned let host: ModuleHost
    let controller: ClipboardController

    private var preferences: Preferences { host.preferences }
    private var isOn: Bool { preferences.clipboardHistoryEnabled }

    init(host: ModuleHost, stash: StashModule) {
        self.host = host
        controller = ClipboardController(preferences: host.preferences)
        controller.onAddToShelf = { [weak stash] items, id in stash?.controller.add(items, to: id) }
        // The stash may be off, and then a copy has nowhere to go.
        controller.stashChoices = { [weak stash, weak host] in
            guard let stash, host?.preferences.shelfEnabled == true else { return [] }
            return stash.controller.stashes
        }
    }

    func sync() { controller.sync() }

    var dataFolders: [URL] { [ClipboardStore.directory(parentStored: preferences.clipboardLocation)] }
    func appWillTerminate() { controller.stop() }

    var shortcuts: [UInt32: KeyShortcut] {
        guard isOn, let shortcut = preferences.clipboardShortcut else { return [:] }
        return [ShelfHotKeys.clipboardHistory: shortcut]
    }

    func shortcutPressed(_ id: UInt32) -> Bool {
        guard id == ShelfHotKeys.clipboardHistory else { return false }
        controller.showPanel()
        return true
    }

    func notchFeature(_ snapshot: Snapshot) -> NotchFeature? {
        isOn ? NotchFeature(section: .clipboard, kind: .clipboard, value: "") : nil
    }

    func commandItems() -> [CommandItem] {
        guard isOn else { return [] }
        return [sysbarCommand("clipboard", L("Show Clipboard History"), "doc.on.clipboard", keywords: ["clipboard", "paste"]) {
            [weak self] in self?.controller.showPanel()
        }]
    }
}
