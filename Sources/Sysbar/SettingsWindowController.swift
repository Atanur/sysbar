import AppKit
import SysbarCore
import SwiftUI

/// Owns the settings window. The window and its SwiftUI content exist only while it is open, and
/// the app shows in the Dock and app switcher meanwhile so the window behaves like a normal one.
@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    private static let contentSize = NSSize(width: 820, height: 580)

    private let preferences: Preferences
    private let updater: UpdateChecker
    private let helper: HelperConnection
    private let keepAwake: KeepAwakeController
    private let shelf: ShelfController
    private let clipboard: ClipboardController
    private let profiles: ProfilesController
    private let navigation = SettingsNavigation()
    private var window: NSWindow?

    init(
        preferences: Preferences, updater: UpdateChecker, helper: HelperConnection,
        keepAwake: KeepAwakeController, shelf: ShelfController, clipboard: ClipboardController,
        profiles: ProfilesController
    ) {
        self.preferences = preferences
        self.updater = updater
        self.helper = helper
        self.keepAwake = keepAwake
        self.shelf = shelf
        self.clipboard = clipboard
        self.profiles = profiles
    }

    /// Opens the island or the menu bar's panel on a tab, for a page's "Open tab" button.
    var openTab: (PopoverSection) -> Void {
        get { navigation.openTab }
        set { navigation.openTab = newValue }
    }

    /// Shows the window, on `page` if one is given and otherwise on the page shown last.
    /// For measuring memory: closes the window as the close button would.
    func closeForTesting() {
        window?.performClose(nil)
    }

    func show(page: SettingsPage? = nil) {
        if let page { navigation.selection = page }
        NSApp.setActivationPolicy(.regular)
        if let window {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let controller = NSHostingController(rootView: SettingsView(
            preferences: preferences, updater: updater, helper: helper, keepAwake: keepAwake, shelf: shelf, clipboard: clipboard,
            profiles: profiles, navigation: navigation
        ))
        let window = NSWindow(contentViewController: controller)
        window.title = "Sysbar"
        // Full-height sidebar with the traffic lights over it, like System Settings.
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.toolbarStyle = .unified
        // The sidebar's material blends with the desktop, as in System Settings; the detail page
        // paints its own opaque background over this.
        window.isOpaque = false
        window.backgroundColor = .clear
        window.setContentSize(Self.contentSize)
        window.center()
        window.delegate = self
        window.isReleasedWhenClosed = false
        self.window = window

        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Closing the window returns the app to menu bar only.
    func windowWillClose(_ notification: Notification) {
        window?.contentViewController = nil
        window = nil
        NSApp.setActivationPolicy(.accessory)
    }
}
