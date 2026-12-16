import SwiftUI
import SysbarCore

/// System, the one extension Sysbar comes with: which readouts it has and in what order, how the
/// panel lays out its cards and apps, and how often it all refreshes. How the readouts look is set
/// on the page of the place Sysbar lives in.
struct SystemSettingsPage: View {
    @ObservedObject var preferences: Preferences

    var body: some View {
        ExtensionPageScaffold(feature: .system, preferences: preferences, animating: AnyHashable(preferences.showsApps)) {
            SettingsGroup {
                SubpageRow(
                    title: L("Readouts"),
                    value: L("%@ of %@", "\(preferences.menuBarMetrics.count)", "\(MenuBarMetric.allCases.count)"),
                    description: L("What the menu bar or the notch shows, in this order.")
                ) {
                    ReadoutGroups(preferences: preferences)
                }
            }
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
