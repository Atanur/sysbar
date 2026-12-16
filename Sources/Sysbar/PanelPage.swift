import SysbarCore
import SwiftUI

/// The panel's layout: how its cards are arranged, and the table of the busiest apps under them.
/// Which cards appear is chosen per device, on its page.
struct PanelGroups: View {
    @ObservedObject var preferences: Preferences

    var body: some View {
        SettingsGroup(
            title: L("In the panel"),
            footer: L("Each device's page, under Devices, sets which cards its tab shows and in what order.")
        ) {
            SettingsRow(title: L("Card layout"), subtitle: layoutDetail) {
                Picker(L("Card layout"), selection: $preferences.cardLayout) {
                    ForEach(CardLayoutMode.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .fixedSize()
            }
            RowDivider()
            SettingsRow(title: L("Show table")) {
                RowToggle(isOn: $preferences.showsApps)
            }
            if preferences.showsApps {
                RowDivider()
                SettingsRow(title: L("Row count")) {
                    Stepper(value: $preferences.appRows, in: Preferences.appRowRange) {
                        Text("\(preferences.appRows)").monospacedDigit().frame(minWidth: 20, alignment: .trailing)
                    }
                    .accessibilityLabel(L("Row count"))
                    .accessibilityValue("\(preferences.appRows)")
                }
                RowDivider()
                SubpageRow(
                    title: L("Table columns"),
                    value: L("%@ of %@", "\(preferences.appColumns.count)", "\(AppSortKey.allCases.count)"),
                    description: L("At least one column must stay visible.")
                ) {
                    TableColumnRows(preferences: preferences)
                }
            }
        }
    }

    private var layoutDetail: String {
        switch preferences.cardLayout {
        case .automatic: L("Two columns for an even number of cards, one for an odd number")
        case .oneColumn: L("Cards stack in a single list")
        case .twoColumns: L("Always side by side")
        }
    }
}

/// The apps table's columns, one switch each; the page for the "Table columns" row.
struct TableColumnRows: View {
    @ObservedObject var preferences: Preferences

    var body: some View {
        SettingsGroup {
            ForEach(Array(AppSortKey.allCases.enumerated()), id: \.element) { index, column in
                if index > 0 { RowDivider() }
                SettingsRow(title: column.columnTitle) {
                    RowToggle(isOn: Binding(
                        get: { preferences.isColumnVisible(column) },
                        set: { _ in preferences.toggleColumn(column) }
                    ))
                    .disabled(preferences.isColumnLocked(column))
                }
            }
        }
    }
}

extension CardLayoutMode {
    var title: String {
        switch self {
        case .automatic: L("Automatic")
        case .oneColumn: L("One column")
        case .twoColumns: L("Two columns")
        }
    }
}
