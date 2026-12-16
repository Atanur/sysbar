import SwiftUI
import SysbarCore

/// Keyboard light in Settings: where the mode is chosen, and what the light says for other features.
/// The mode and the brightness are used while you work, so they live in the tab.
struct KeyboardLightSettingsPage: View {
    @ObservedObject var preferences: Preferences
    @ObservedObject private var typing = TypingMonitor.shared
    @Environment(\.openPanelTab) private var openPanelTab

    private var mode: KeyboardLightMode { preferences.keyboardLightMode }

    /// Typing glow and Typing speed read keys, which macOS only shows Sysbar with Accessibility.
    private var needsAccess: Bool {
        (mode == .typingGlow || mode == .typingSpeed) && !typing.hasAccess
    }

    var body: some View {
        ExtensionPageScaffold(feature: .keyboardLight, preferences: preferences, animating: AnyHashable(needsAccess)) {
            if needsAccess {
                SettingsNotice(message: L("Without Accessibility, macOS hides the letters you type from Sysbar, so the light only follows keys such as the arrows and Delete.")) {
                    Button(L("Allow…")) { typing.requestAccess() }
                }
            }
        } content: {
            SettingsGroup {
                SettingsRow(title: L("Mode"), subtitle: L("Chosen in the %@ tab", PopoverSection.keyboardLight.title)) {
                    HStack(spacing: 10) {
                        Text(mode.title).foregroundStyle(.secondary)
                        Button(L("Open tab")) { openPanelTab(.keyboardLight) }
                    }
                }
            }
            SettingsGroup(
                title: L("Signals"),
                footer: L("What the light says for Sysbar's other features, in any mode. A keyboard you turned off only flashes for a timer.")
            ) {
                SettingsRow(title: L("Flash when a timer ends")) {
                    RowToggle(isOn: $preferences.keyboardLightFlashesForTimers)
                }
                RowDivider()
                SettingsRow(title: L("Pulse when the Mac gets hot")) {
                    RowToggle(isOn: $preferences.keyboardLightPulsesForHeat)
                }
                RowDivider()
                SettingsRow(title: L("Dim while recording"), subtitle: L("Dictation and calls")) {
                    RowToggle(isOn: $preferences.keyboardLightDimsForRecording)
                }
            }
        }
    }
}
