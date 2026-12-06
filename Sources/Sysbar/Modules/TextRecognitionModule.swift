import AppKit
import SysbarCore

/// Text from screen: a shortcut, a rectangle drawn on the screen, and the text in it in a panel to
/// correct. It also has a command in the Command Bar.
@MainActor
final class TextRecognitionModule: SysbarModule {
    let feature = FeatureID.textRecognition
    private unowned let host: ModuleHost
    private let controller: TextRecognitionController

    private var preferences: Preferences { host.preferences }
    private var isOn: Bool { preferences.ocrEnabled }

    init(host: ModuleHost) {
        self.host = host
        controller = TextRecognitionController(preferences: host.preferences)
    }

    func sync() { controller.sync() }

    func uninstall() {
        UserDefaults.standard.removeObject(forKey: "ocrAskedForScreenAccess")
    }

    var shortcuts: [UInt32: KeyShortcut] {
        guard isOn, let shortcut = preferences.ocrShortcut else { return [:] }
        return [ShelfHotKeys.textRecognition: shortcut]
    }

    func shortcutPressed(_ id: UInt32) -> Bool {
        guard id == ShelfHotKeys.textRecognition else { return false }
        controller.start()
        return true
    }

    func commandItems() -> [CommandItem] {
        guard isOn else { return [] }
        return [sysbarCommand("textFromScreen", L("Text from screen"), "text.viewfinder", keywords: ["ocr", "text", "screenshot"]) {
            [weak self] in
            self?.host.closeIsland()
            self?.controller.start()
        }]
    }
}
