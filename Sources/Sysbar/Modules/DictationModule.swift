import AppKit
import SysbarCore

/// Dictation: hold a shortcut, speak, and the words are typed where you are. Its glyph shows by the
/// notch while it listens, or in a menu bar item when Sysbar is there.
@MainActor
final class DictationModule: SysbarModule {
    let feature = FeatureID.dictation
    private unowned let host: ModuleHost
    private var menuBarItem: NSStatusItem?

    private(set) lazy var controller = DictationController(
        preferences: host.preferences, models: .shared,
        onIndicator: { [weak self] in self?.show($0) },
        onNeedsSetup: { [weak self] in self?.host.openSettings(page: .dictation) }
    )

    init(host: ModuleHost) {
        self.host = host
    }

    func sync() { controller.sync() }
    func appWillTerminate() { controller.appWillTerminate() }

    /// The speech models, unless Meetings, which uses them too, is on.
    var dataFolders: [URL] { host.preferences.meetingsEnabled ? [] : [DictationModelStore.directory] }

    var shortcuts: [UInt32: KeyShortcut] {
        controller.hotKey.map { [ShelfHotKeys.dictation: $0] } ?? [:]
    }

    func shortcutPressed(_ id: UInt32) -> Bool {
        guard id == ShelfHotKeys.dictation else { return false }
        controller.pressed()
        return true
    }

    func shortcutReleased(_ id: UInt32) {
        if id == ShelfHotKeys.dictation { controller.released() }
    }

    var notchStatuses: [NotchStatusInfo] {
        guard let indicator = host.island.dictation else { return [] }
        let value = indicator == .transcribing ? L("Writing down what you said") : L("Listening")
        return [NotchStatusInfo(status: .dictation, title: L("Dictation"), value: value)]
    }

    /// Its glyph gives up on the recording.
    func statusClicked(_ status: NotchStatus) -> Bool {
        guard status == .dictation else { return false }
        controller.cancel()
        return true
    }

    /// Its state, in the island by the notch, or in the menu bar when Sysbar is there.
    private func show(_ indicator: DictationIndicator?) {
        let appeared = (host.island.dictation == nil) != (indicator == nil)
        host.island.dictation = indicator
        if appeared { host.moduleChanged() }
        guard !host.isInIsland else { return }
        guard let indicator else {
            menuBarItem.map(NSStatusBar.system.removeStatusItem)
            menuBarItem = nil
            return
        }
        let item = menuBarItem ?? NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        menuBarItem = item
        let symbol = indicator == .transcribing ? "waveform" : "mic.fill"
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: L("Dictation"))
        if item.button?.image?.name() != symbol {
            image?.setName(symbol)
            item.button?.image = image
            item.button?.contentTintColor = indicator == .transcribing ? nil : .systemRed
        }
    }
}
