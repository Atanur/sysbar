import AppKit
import SysbarCore
import SwiftUI

/// Which metrics the readouts show and in what order: the same in the menu bar, beside the notch and
/// in the panel.
struct ReadoutGroups: View {
    @ObservedObject var preferences: Preferences

    var body: some View {
        SettingsGroup(
            title: L("Readouts"),
            footer: L("At least one readout must stay selected. Drag a row to change the order.")
        ) {
            ArrangedRows(
                order: preferences.menuBarArrangement.order,
                move: preferences.movePin(_:to:), step: preferences.movePin(_:by:)
            ) { metric in
                RowToggle(isOn: Binding(
                    get: { preferences.isPinned(metric) },
                    set: { _ in preferences.togglePin(metric) }
                ))
                .disabled(preferences.isPinLocked(metric))
            }
        }
    }
}

/// How the readouts are drawn where Sysbar lives: bars, values or both, the load's colours, and when
/// the battery joins them. Beside the notch it also says how many readouts the ear shows. Rows for
/// Monitoring's page, which owns the readouts.
struct ReadoutStyleRows: View {
    @ObservedObject var preferences: Preferences
    /// Whether the rows also have the number of readouts beside the notch.
    var showsCount = false

    var body: some View {
        Group {
            SettingsRow(title: L("Style")) {
                Picker(L("Style"), selection: $preferences.menuBarStyle) {
                    ForEach(MenuBarStyle.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .fixedSize()
            }
            RowDivider()
            SettingsRow(title: L("Colored bars"),
                subtitle: L("Bars start neutral and turn amber, orange and red as load rises")
            ) {
                RowToggle(isOn: $preferences.coloredMenuBar)
            }
            if BatteryProbe.hasBattery {
                RowDivider()
                SettingsRow(title: L("Battery charge")) {
                    Picker(L("Battery charge"), selection: $preferences.batteryMenuBarThreshold) {
                        ForEach(BatteryMenuBar.thresholds, id: \.self) { Text(Self.thresholdTitle($0)).tag($0) }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .fixedSize()
                }
            }
            if showsCount {
                RowDivider()
                SettingsRow(title: L("Readouts shown"), subtitle: L("The rest are in the open panel")) {
                    Picker(L("Readouts shown"), selection: $preferences.notchLeftCount) {
                        ForEach(Preferences.earCountRange, id: \.self) {
                            Text($0 == 0 ? L("None") : "\($0)").tag($0)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .fixedSize()
                }
            }
        }
    }

    /// What the battery row does; only Macs with a battery have that row.
    static var batteryFooter: String? {
        BatteryProbe.hasBattery
            ? L("Shown only while running on battery. It stays neutral, then turns amber and red as the charge runs low.")
            : nil
    }

    private static func thresholdTitle(_ threshold: Int) -> String {
        switch threshold {
        case BatteryMenuBar.off: L("Off")
        case 100: L("Always on battery")
        default: L("At %@ or less", Format.percent(Double(threshold) / 100))
        }
    }
}

extension MenuBarStyle {
    var title: String {
        switch self {
        case .barsAndValues: L("Bars and values")
        case .barsOnly: L("Bars only")
        case .valuesOnly: L("Values only")
        }
    }
}

extension BatteryProbe {
    /// Only Macs with a battery offer the battery readout.
    static let hasBattery = BatteryProbe.read() != nil
}
