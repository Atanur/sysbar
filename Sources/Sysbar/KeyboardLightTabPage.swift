import SwiftUI
import SysbarCore

/// The mode, and the numbers the chosen mode uses. Shared by the tab and the Settings page.
struct KeyboardLightModeControls: View {
    @ObservedObject var preferences: Preferences
    @ObservedObject private var typing = TypingMonitor.shared

    private static let idleChoices = [10, 30, 60, 120, 300]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker(L("Mode"), selection: $preferences.keyboardLightMode) {
                Text(L("Manual")).tag(KeyboardLightMode.manual)
                Text(L("Off when idle")).tag(KeyboardLightMode.offWhenIdle)
                Text(L("Typing glow")).tag(KeyboardLightMode.typingGlow)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            switch preferences.keyboardLightMode {
            case .manual:
                EmptyView()
            case .offWhenIdle:
                Picker(L("Turn off after"), selection: $preferences.keyboardLightIdleSeconds) {
                    ForEach(Set(Self.idleChoices + [preferences.keyboardLightIdleSeconds]).sorted(), id: \.self) {
                        Text("\($0) \(L("seconds"))").tag($0)
                    }
                }
                note(L("Turns the light off when you stop using the keyboard and mouse, and back on when you start again."))
            case .typingGlow:
                percentSlider(L("Resting brightness"), value: glowBinding(\.resting), range: KeyboardLightSettings.restingRange)
                percentSlider(L("Typing brightness"), value: glowBinding(\.typing), range: KeyboardLightSettings.typingRange)
                note(L("The light rests dim and brightens while you type, then fades back."))
                if !typing.hasAccess {
                    HStack(alignment: .firstTextBaseline) {
                        Label(L("Without Accessibility, macOS hides the letters you type from Sysbar, so the light only follows keys such as the arrows and Delete."), systemImage: "exclamationmark.triangle")
                            .font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        Button(L("Allow…")) { typing.requestAccess() }
                    }
                }
            }
        }
    }

    /// One of the two glow levels. Both are stored as the pair the light really uses, so the typing
    /// level a slider shows is never below what the light does.
    private func glowBinding(_ part: WritableKeyPath<(resting: Int, typing: Int), Int>) -> Binding<Int> {
        Binding(
            get: { KeyboardLightSettings.glowRange(resting: preferences.keyboardLightResting, typing: preferences.keyboardLightTyping)[keyPath: part] },
            set: { value in
                var pair = (resting: preferences.keyboardLightResting, typing: preferences.keyboardLightTyping)
                pair[keyPath: part] = value
                let used = KeyboardLightSettings.glowRange(resting: pair.resting, typing: pair.typing)
                preferences.keyboardLightResting = used.resting
                preferences.keyboardLightTyping = used.typing
            }
        )
    }

    private func percentSlider(_ title: String, value: Binding<Int>, range: ClosedRange<Int>) -> some View {
        HStack {
            Text(title)
            Slider(value: Binding(get: { Double(value.wrappedValue) }, set: { value.wrappedValue = Int($0.rounded()) }),
                   in: Double(range.lowerBound)...Double(range.upperBound))
            Text("\(value.wrappedValue)%").monospacedDigit().foregroundStyle(.secondary).frame(width: 40, alignment: .trailing)
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}

/// Keyboard light's tab, on the island and in the menu bar's panel: the light, its brightness and its mode.
struct KeyboardLightTabPage: View {
    @ObservedObject var preferences: Preferences
    @ObservedObject private var light = KeyboardLightController.shared
    let isWide: Bool

    /// Typing glow sets the brightness itself.
    private var isManualControl: Bool { preferences.keyboardLightMode != .typingGlow }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            hero
            brightness
            KeyboardLightModeControls(preferences: preferences).tabCard()
            if !isManualControl { note(L("Typing glow sets the brightness itself; choose Manual to set it by hand.")) }
            if !light.canSwitch { note(L("macOS holds the backlight off while the lid is closed or the display is asleep.")) }
        }
        .onAppear { light.refresh() }
    }

    private var hero: some View {
        HStack(spacing: 12) {
            Image(systemName: light.isOn ? "light.max" : "light.min")
                .font(.system(size: 26))
                .foregroundStyle(light.isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                .frame(width: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(L("Keyboard light")).font(.headline)
                Text(isManualControl ? (light.isOn ? L("On") : L("Off")) : L("Typing glow")).foregroundStyle(.secondary)
            }
            Spacer()
            Toggle("", isOn: Binding(get: { light.isOn }, set: { light.setOn($0) }))
                .labelsHidden().toggleStyle(.switch)
                .disabled(!light.canSwitch || !isManualControl)
        }
        .tabCard()
    }

    private var brightness: some View {
        HStack {
            Text(L("Brightness"))
            Slider(value: Binding(get: { Double(light.level) }, set: { light.setLevel(Float($0)) }), in: 0...1)
            Text("\(Int((light.level * 100).rounded()))%").monospacedDigit().foregroundStyle(.secondary)
                .frame(width: 40, alignment: .trailing)
        }
        .disabled(!light.canSwitch || !isManualControl)
        .tabCard()
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}
