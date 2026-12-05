import SwiftUI
import SysbarCore

/// System, the one extension Sysbar comes with: what its readouts show and how they look, in the menu
/// bar, beside the notch and in the panel, how the panel lays out its cards and apps, and how often it
/// all refreshes.
struct SystemSettingsPage: View {
    @ObservedObject var preferences: Preferences
    /// Opens this Mac's page, where its cards are chosen.
    let showThisMac: () -> Void

    var body: some View {
        SettingsPageScaffold(page: .system, animating: AnyHashable(preferences.showsApps)) {
            ReadoutGroups(preferences: preferences)
            ReadoutStyleGroup(preferences: preferences)
            PanelGroups(preferences: preferences, showThisMac: showThisMac)
            SettingsGroup(
                title: L("Sampling"),
                footer: L("Faster refreshes use more CPU. Each graph holds 150 samples, so its time span follows the refresh rate. The apps table refreshes at most once a second.")
            ) {
                SettingsRow(
                    symbol: "timer", title: L("Refresh rate"),
                    subtitle: L("Graphs show %@", SamplingInterval.windowText(for: preferences.samplingInterval))
                ) {
                    IntervalSlider(
                        value: $preferences.samplingInterval,
                        range: SamplingInterval.localRange,
                        step: SamplingInterval.localStep,
                        normalize: SamplingInterval.normalized,
                        debounce: .milliseconds(500)
                    )
                }
            }
        }
    }
}
