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
            SettingsGroup(footer: light.canSwitch ? "" : L("macOS holds the backlight off while the lid is closed or the display is asleep.")) {
                SettingsRow(symbol: "keyboard", title: L("Backlight")) {
                    RowToggle(isOn: Binding(get: { light.isOn }, set: { light.setOn($0) }))
                }
                RowDivider()
                SettingsRow(symbol: "sun.max", title: L("Brightness")) {
                    HStack(spacing: 10) {
                        Slider(value: Binding(get: { Double(light.level) }, set: { light.setLevel(Float($0)) }), in: 0...1)
                            .frame(width: 160)
                        Text("\(Int((light.level * 100).rounded()))%")
                            .monospacedDigit().foregroundStyle(.secondary).frame(width: 40, alignment: .trailing)
                    }
                }
            }
            .disabled(!preferences.keyboardLightEnabled || !light.canSwitch || preferences.keyboardLightMode.setsBrightnessItself)
            SettingsGroup(footer: L("Some modes set the brightness themselves; choose Manual to set it by hand.")) {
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
