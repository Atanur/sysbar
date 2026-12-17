import SwiftUI
import SysbarCore

/// Monitoring, the one extension Sysbar comes with: what its panel shows and how it lays it out, which
/// readouts sit in the menu bar or beside the notch, and how often it all refreshes. How the readouts look is
/// set here too, for the place Sysbar lives in.
struct SystemSettingsPage: View {
    @ObservedObject var preferences: Preferences

    private var place: SysbarPlace { SysbarPlace.of(preferences.sysbarPlacement) }

    var body: some View {
        ExtensionPageScaffold(feature: .system, preferences: preferences, animating: AnyHashable(preferences.showsApps)) {
            PanelGroups(preferences: preferences)
            SettingsGroup(title: place.title, footer: ReadoutStyleRows.batteryFooter) {
                SubpageRow(
                    title: L("Readouts"),
                    value: L("%@ of %@", "\(preferences.menuBarMetrics.count)", "\(MenuBarMetric.allCases.count)"),
                    description: place == .menuBar
                        ? L("What the menu bar shows, in this order.")
                        : L("What the island shows, in this order.")
                ) {
                    ReadoutGroups(preferences: preferences)
                }
                RowDivider()
                ReadoutStyleRows(preferences: preferences, showsCount: place != .menuBar)
            }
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
