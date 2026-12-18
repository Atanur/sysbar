import AppKit
import SysbarCore

/// Color picker: macOS's eyedropper from a shortcut, the Command Bar or a menu bar button, with a
/// short history and conversion of colors typed into the Command Bar.
@MainActor
final class ColorPickerModule: NSObject, SysbarModule {
    let feature = FeatureID.colorPicker
    private unowned let host: ModuleHost
    let controller: ColorPickerController
    private var menuBarItem: NSStatusItem?

    private var preferences: Preferences { host.preferences }
    private var isOn: Bool { preferences.colorPickerEnabled }

    init(host: ModuleHost) {
        self.host = host
        controller = ColorPickerController(preferences: host.preferences)
        super.init()
    }

    func sync() {
        guard isOn else {
            controller.stop()
            removeMenuBarItem()
            return
        }
        if preferences.colorPickerMenuBar {
            showMenuBarItem()
        } else {
            removeMenuBarItem()
        }
    }

    func appWillTerminate() {
        controller.stop()
        removeMenuBarItem()
    }

    func uninstall() {
        controller.stop()
        removeMenuBarItem()
        host.preferences.colorPickerHistory = ColorHistory()
        UserDefaults.standard.removeObject(forKey: "colorPickerHistory")
    }

    var shortcuts: [UInt32: KeyShortcut] {
        guard isOn, let shortcut = preferences.colorPickerShortcut else { return [:] }
        return [ShelfHotKeys.colorPicker: shortcut]
    }

    func shortcutPressed(_ id: UInt32) -> Bool {
        guard id == ShelfHotKeys.colorPicker else { return false }
        host.closeIsland()
        controller.pick()
        return true
    }

    func commandItems() -> [CommandItem] {
        guard isOn else { return [] }
        let words = ["color", "colour", "picker", "eyedropper", "hex", "rgb", "hsl", "oklch", "palette", L("Color picker")]
        let preferences = preferences
        let controller = controller
        return [
            sysbarCommand("colorPicker.pick", L("Pick a Color"), "eyedropper", keywords: words) { [weak self] in
                self?.host.closeIsland()
                self?.controller.pick()
            },
            CommandItem(
                id: "sysbar:colorPicker.open", title: L("Color picker"), subtitle: L("History and conversion"),
                icon: .symbol("paintpalette"), keywords: words,
                action: .mode { ColorPickerMode(preferences: preferences, controller: controller) }
            ),
        ]
    }

    // MARK: Menu bar button

    private func showMenuBarItem() {
        guard menuBarItem == nil else { return }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let image = NSImage(systemSymbolName: "eyedropper", accessibilityDescription: L("Pick a Color"))
        image?.isTemplate = true
        item.button?.image = image
        item.button?.target = self
        item.button?.action = #selector(menuBarItemClicked)
        item.button?.toolTip = L("Pick a Color")
        item.button?.setAccessibilityLabel(L("Pick a Color"))
        menuBarItem = item
    }

    private func removeMenuBarItem() {
        menuBarItem.map(NSStatusBar.system.removeStatusItem)
        menuBarItem = nil
    }

    @objc private func menuBarItemClicked() {
        controller.pick()
    }
}
