import ApplicationServices
import SwiftUI
import SysbarCore

/// The window switcher: whether it is on, its shortcut, and the permission it needs to see windows.
struct SwitcherSettingsPage: View {
    @ObservedObject var preferences: Preferences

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

                AccessibilityPermissionGroup(footer: L("Without it, the Switcher lists apps only, as ⌘⇥ does."))
            }
            .disabled(!preferences.switcherEnabled)
        }
    }
}

/// Whether Sysbar may read and move other apps' windows, with a button to allow it; the Switcher and
/// Arrange both need it. Checked again every second while the page is open.
struct AccessibilityPermissionGroup: View {
    let footer: String
    @State private var isTrusted = AXIsProcessTrusted()

    var body: some View {
        SettingsGroup(title: L("Permission"), footer: footer) {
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
