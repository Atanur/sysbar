import SwiftUI
import SysbarCore

/// System, the one extension Sysbar comes with: which readouts it has and in what order, how the
/// panel lays out its cards and apps, and how often it all refreshes. How the readouts look is set
/// on the page of the place Sysbar lives in.
struct SystemSettingsPage: View {
    @ObservedObject var preferences: Preferences
    /// Opens this Mac's page. The cards are chosen there, per device, and no longer linked from here.
    let showThisMac: () -> Void

    var body: some View {
        ExtensionPageScaffold(feature: .system, preferences: preferences, animating: AnyHashable(preferences.showsApps)) {
            ReadoutGroups(preferences: preferences)
            PanelGroups(preferences: preferences)
            SettingsGroup(
                title: L("Speed"),
                footer: L("Faster refreshes use more CPU. The apps table refreshes at most once a second.")
            ) {
                SettingsRow(title: L("Refresh rate"),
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
