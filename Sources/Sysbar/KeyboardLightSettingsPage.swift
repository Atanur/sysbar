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
            }
            .disabled(!preferences.keyboardLightEnabled || !light.canSwitch)
        }
        .onAppear { light.refresh() }
    }
}
