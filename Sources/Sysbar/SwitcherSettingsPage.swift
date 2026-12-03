import ApplicationServices
import SwiftUI
import SysbarCore

/// The window switcher: whether it is on, its shortcut, and the permission it needs to see windows.
struct SwitcherSettingsPage: View {
    @ObservedObject var preferences: Preferences
    @State private var editingHidden = false
    @State private var canCapture = WindowPreviews.isAllowed

    var body: some View {
        SettingsPageScaffold(page: .switcher) {
            SettingsGroup(
                footer: L("Hold the shortcut's modifier and press its key to go down the list; let go to switch. ⇧ goes back up. 1 to 9 and 0 switch to that window; Q, W, M and H quit, close, minimize and hide; other letters search; Escape cancels.")
            ) {
                SettingsRow(
                    symbol: "rectangle.stack", title: L("Switcher"),
                    subtitle: L("Every open window, on every desktop, in a list under the notch.")
                ) {
                    RowToggle(isOn: $preferences.switcherEnabled)
                }
            }

            Group {
                SettingsGroup(
                    title: L("Shortcut"),
                    footer: L("With ⌘⇥, the Switcher takes the place of the app switcher macOS has, and gives it back when it is turned off or Sysbar quits.")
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
                }

                SettingsGroup(
                    title: L("Windows"),
                    footer: L("Pictures of the windows need the Screen Recording permission; they are taken when the Switcher opens and never leave this Mac.")
                ) {
                    SettingsRow(
                        symbol: "photo", title: L("Window previews"),
                        subtitle: L("Show a picture of each window instead of only its app's icon.")
                    ) {
                        RowToggle(isOn: $preferences.switcherPreviews)
                    }
                    if preferences.switcherPreviews {
                        RowDivider(inset: 12)
                        SettingsRow(symbol: "rectangle.dashed.badge.record", title: L("Screen Recording")) {
                            if canCapture {
                                Label(L("Allowed"), systemImage: "checkmark.circle.fill")
                                    .foregroundStyle(.secondary)
                            } else {
                                Button(L("Allow…")) { WindowPreviews.askForAccess() }
                            }
                        }
                    }
                    RowDivider(inset: 12)
                    SettingsRow(
                        symbol: "nosign", title: L("Hidden apps"),
                        subtitle: preferences.switcherHiddenApps.isEmpty ? nil : hiddenSummary
                    ) {
                        Button(L("Edit…")) { editingHidden = true }
                    }
                }

                AccessibilityPermissionGroup(footer: L("Without it, the Switcher lists apps only, as ⌘⇥ does."))
            }
            .disabled(!preferences.switcherEnabled)
        }
        .sheet(isPresented: $editingHidden) {
            IgnoredAppsSheet(
                apps: $preferences.switcherHiddenApps,
                message: L("These apps and their windows are left out of the Switcher.")
            ) { editingHidden = false }
        }
        .task {
            while !Task.isCancelled {
                canCapture = WindowPreviews.isAllowed
                try? await Task.sleep(for: .seconds(1))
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

/// Whether Sysbar may read and move other apps' windows, with a button to allow it; the Switcher and
/// Arrange both need it. Checked again every second while the page is open.
struct AccessibilityPermissionGroup: View {
    var title: String? = L("Permission")
    let footer: String
    @State private var isTrusted = AXIsProcessTrusted()

    var body: some View {
        SettingsGroup(title: title, footer: footer) {
            SettingsRow(
                symbol: "lock", title: L("Accessibility"),
                subtitle: L("Lets Sysbar see other apps' windows and move them.")
            ) {
                if isTrusted {
                    Label(L("Allowed"), systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.secondary)
                } else {
                    Button(L("Allow…"), action: askForAccess)
                }
            }
        }
        .task {
            while !Task.isCancelled {
                isTrusted = AXIsProcessTrusted()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private func askForAccess() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        if !AXIsProcessTrustedWithOptions(options),
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }
}
