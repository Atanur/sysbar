import AppKit
import SysbarCore
import SwiftUI

/// Owns the first-run welcome window. Closing it in any way ends the welcome; finishing it with its
/// last button also shows where Sysbar now lives.
@MainActor
final class WelcomeWindowController: NSObject, NSWindowDelegate {
    /// After the window has gone, so the panel opening is seen on its own.
    private static let finishDelay: Duration = .milliseconds(350)

    private let preferences: Preferences
    private let helper: HelperConnection
    private let keepAwake: KeepAwakeController
    /// Called when the welcome is finished with its last button.
    var onFinish: (() -> Void)?
    private var window: NSWindow?
    private var finished = false

    init(preferences: Preferences, helper: HelperConnection, keepAwake: KeepAwakeController) {
        self.preferences = preferences
        self.helper = helper
        self.keepAwake = keepAwake
    }

    func show() {
        NSApp.setActivationPolicy(.regular)
        if let window {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let controller = NSHostingController(rootView: WelcomeView(
            preferences: preferences, helper: helper, keepAwake: keepAwake,
            finish: { [weak self] in self?.finish() }
        ))
        let window = NSWindow(contentViewController: controller)
        window.title = L("Welcome to Sysbar")
        window.styleMask = [.titled, .closable, .fullSizeContentView]
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.standardWindowButton(.miniaturizeButton)?.isHidden = true
        window.standardWindowButton(.zoomButton)?.isHidden = true
        // The material blends with the desktop; see WelcomeView.
        window.isOpaque = false
        window.backgroundColor = .clear
        window.setContentSize(WelcomeView.size)
        window.center()
        window.delegate = self
        window.isReleasedWhenClosed = false
        finished = false
        self.window = window

        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func finish() {
        finished = true
        window?.close()
    }

    func windowWillClose(_ notification: Notification) {
        preferences.setupCompleted = true
        UserDefaults.standard.removeObject(forKey: "welcomeAfterExtensionsMove")
        window?.contentViewController = nil
        window = nil
        NSApp.setActivationPolicy(.accessory)
        guard finished, let onFinish else { return }
        Task {
            try? await Task.sleep(for: Self.finishDelay)
            onFinish()
        }
    }
}
