import AppKit
import SysbarCore

/// Arrange: shortcuts and a menu that move and size the front window, and layouts put back when the
/// displays change.
@MainActor
final class ArrangeModule: SysbarModule {
    let feature = FeatureID.arrange
    private unowned let host: ModuleHost
    private let arranger = WindowArranger()
    private lazy var menu = ArrangeMenu { [weak self] placement in self?.perform(placement) }
    private var screensObserver: NSObjectProtocol?
    /// Waits for displays to settle after one is connected before a saved layout is put back.
    private var layoutRestore: DispatchWorkItem?

    /// How long after the displays change a saved layout waits, for the windows macOS moves to settle.
    private static let layoutRestoreDelay: TimeInterval = 1.5

    private var preferences: Preferences { host.preferences }
    private var isOn: Bool { preferences.arrangeEnabled }

    init(host: ModuleHost) {
        self.host = host
        screensObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.screensChanged() }
        }
    }

    private func perform(_ placement: ArrangePlacement) {
        arranger.perform(placement, gap: CGFloat(preferences.arrangeGap))
    }

    func appWillTerminate() { arranger.appWillTerminate() }

    func uninstall() { UserDefaults.standard.removeObject(forKey: "arrangeLayouts") }

    var shortcuts: [UInt32: KeyShortcut] {
        guard isOn else { return [:] }
        var shortcuts: [UInt32: KeyShortcut] = [:]
        for placement in ArrangePlacement.allCases where preferences.isArrangeGroupOn(placement.group) {
            shortcuts[ShelfHotKeys.arrange(placement)] = preferences.arrangeShortcut(placement)
        }
        return shortcuts
    }

    func shortcutPressed(_ id: UInt32) -> Bool {
        guard let placement = ShelfHotKeys.placement(for: id) else { return false }
        perform(placement)
        return true
    }

    var notchStatuses: [NotchStatusInfo] {
        isOn ? [NotchStatusInfo(status: .arrange, title: L("Arrange"), value: L("Arranges the front window"))] : []
    }

    func statusClicked(_ status: NotchStatus) -> Bool {
        guard status == .arrange else { return false }
        host.closeIsland()
        menu.show()
        return true
    }

    func commandItems() -> [CommandItem] {
        guard isOn else { return [] }
        return ArrangePlacement.allCases.filter { preferences.isArrangeGroupOn($0.group) }.map { placement in
            CommandItem(
                id: "sysbar:arrange.\(placement.rawValue)", title: placement.title, subtitle: L("Arrange"),
                icon: .symbol(placement.group.commandSymbol), keywords: ["window", "arrange", L("Arrange")],
                action: .perform { [weak self] in self?.perform(placement) }
            )
        }
    }

    /// Displays came or went: the layout saved for the ones there now is put back, once windows have
    /// moved to them, when Settings asks for it.
    private func screensChanged() {
        layoutRestore?.cancel()
        guard isOn, preferences.arrangeRestoresLayouts else { return }
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.arranger.restoreLayout(automatic: true) }
        }
        layoutRestore = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.layoutRestoreDelay, execute: work)
    }
}
