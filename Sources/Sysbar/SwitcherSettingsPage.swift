import ApplicationServices
import SwiftUI
import SysbarCore

/// The window switcher: its shortcut, whether it shows pictures of windows, and the apps it leaves out.
/// A missing permission shows as one notice at the top.
struct SwitcherSettingsPage: View {
    @ObservedObject var preferences: Preferences
    @State private var canCapture = WindowPreviews.isAllowed
    @State private var isTrusted = AccessibilityAccess.isGranted

    var body: some View {
        ExtensionPageScaffold(
            feature: .switcher, preferences: preferences,
            animating: PageState(previews: preferences.switcherPreviews, canCapture: canCapture, isTrusted: isTrusted)
        ) {
            notice
        } content: {
            SettingsGroup(
                footer: L("With ⌘⇥, the Switcher takes the place of the app switcher macOS has, and gives it back when it is turned off or Sysbar quits. While it is open, 1 to 9 and 0 pick a window; Q, W, M and H quit, close, minimize and hide.")
            ) {
                SettingsRow(title: L("Open the Switcher")) {
                    HStack(spacing: 8) {
                        if preferences.switcherShortcut != .commandTab {
                            Button(L("Use ⌘⇥")) { preferences.switcherShortcut = .commandTab }
                        }
                        ShortcutRecorder(shortcut: $preferences.switcherShortcut, needsModifier: true)
                    }
                    .environment(\.settingsRowTitle, L("Open the Switcher"))
                }
                RowDivider()
                SettingsRow(title: L("Window previews"),
                    subtitle: L("Show a picture of each window instead of only its app's icon.")
                ) {
                    RowToggle(isOn: $preferences.switcherPreviews)
                }
                RowDivider()
                SubpageRow(
                    title: L("Hidden apps"),
                    subtitle: preferences.switcherHiddenApps.isEmpty ? nil : hiddenSummary,
                    value: preferences.switcherHiddenApps.isEmpty ? L("None") : "\(preferences.switcherHiddenApps.count)",
                    description: L("These apps and their windows are left out of the Switcher.")
                ) {
                    IgnoredAppsList(apps: $preferences.switcherHiddenApps)
                }
            }
        }
        .task {
            while !Task.isCancelled {
                canCapture = WindowPreviews.isAllowed
                isTrusted = AccessibilityAccess.isGranted
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private struct PageState: Hashable {
        let previews: Bool
        let canCapture: Bool
        let isTrusted: Bool
    }

    /// Accessibility first; Screen Recording only while pictures of windows are on.
    @ViewBuilder
    private var notice: some View {
        if !isTrusted {
            SettingsNotice(message: L("Without Accessibility, the Switcher lists apps only, as ⌘⇥ does.")) {
                Button(L("Allow…")) { AccessibilityAccess.ask() }
            }
        } else if preferences.switcherPreviews && !canCapture {
            SettingsNotice(message: L("Window previews need Screen Recording. The pictures never leave this Mac.")) {
                Button(L("Allow…")) { WindowPreviews.askForAccess() }
            }
        }
    }

    /// The hidden apps' names, as far as they can be found.
    private var hiddenSummary: String {
        preferences.switcherHiddenApps.map { identifier in
            NSWorkspace.shared.urlForApplication(withBundleIdentifier: identifier)
                .map { FileManager.default.displayName(atPath: $0.path) } ?? identifier
        }
        .map { $0.hasSuffix(".app") ? String($0.dropLast(4)) : $0 }
        .joined(separator: ", ")
    }
}

/// Whether Sysbar may read and move other apps' windows, and the request for it. Switcher and Arrange
/// show a notice built from it while it is missing.
enum AccessibilityAccess {
    static var isGranted: Bool { AXIsProcessTrusted() }

    static func ask() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        if !AXIsProcessTrustedWithOptions(options),
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }
}
