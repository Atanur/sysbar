import SwiftUI
import SysbarCore

/// Keyboard light: whether it is on, and the light itself.
struct KeyboardLightSettingsPage: View {
    @ObservedObject var preferences: Preferences
    @ObservedObject private var light = KeyboardLightController.shared

    var body: some View {
        SettingsPageScaffold(page: .keyboardLight) {
            SettingsGroup(footer: L("Turns the keyboard backlight on and off from the Command Bar. It remembers the brightness it had, and comes back to it.")) {
                SettingsRow(symbol: "light.max", title: L("Keyboard light"), subtitle: L("Switch the backlight from the Command Bar")) {
                    RowToggle(isOn: $preferences.keyboardLightEnabled)
                }
            }
            // A mode that sets the brightness itself leaves nothing to switch by hand.
            if !preferences.keyboardLightMode.setsBrightnessItself {
                SettingsGroup(footer: light.canSwitch ? "" : L("macOS holds the backlight off while the lid is closed or the display is asleep.")) {
                    SettingsRow(symbol: "keyboard", title: L("Backlight")) {
                        RowToggle(isOn: Binding(get: { light.isOn }, set: { light.setOn($0) }))
                    }
                }
                .disabled(!preferences.keyboardLightEnabled || !light.canSwitch)
            }
            SettingsGroup(footer: "") {
                KeyboardLightModeControls(preferences: preferences).padding(.vertical, 6)
            }
            .disabled(!preferences.keyboardLightEnabled)
            SettingsGroup(
                title: L("Signals"),
                footer: L("What the light says for Sysbar's other features, in any mode. It goes back to what it was doing afterwards. A keyboard you turned off only flashes for a timer.")
            ) {
                SettingsRow(symbol: "timer", title: L("Flash when a timer ends")) {
                    RowToggle(isOn: $preferences.keyboardLightFlashesForTimers)
                }
                RowDivider()
                SettingsRow(symbol: "thermometer.high", title: L("Pulse when the Mac gets hot")) {
                    RowToggle(isOn: $preferences.keyboardLightPulsesForHeat)
                }
                RowDivider()
                SettingsRow(symbol: "mic", title: L("Dim while recording"), subtitle: L("Dictation and calls")) {
                    RowToggle(isOn: $preferences.keyboardLightDimsForRecording)
                }
            }
            .disabled(!preferences.keyboardLightEnabled)
        }
        .onAppear { light.refresh() }
    }
}
