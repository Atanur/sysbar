import SysbarCore
import SwiftUI

/// This Mac's panel: which cards it shows and in what order, how they are arranged, and the table of
/// the busiest apps under them. Other machines choose their cards on their own page under Devices.
struct PanelGroups: View {
    @ObservedObject var preferences: Preferences

    var body: some View {
        SettingsGroup(title: L("In the panel")) {
            SubpageRow(
                title: L("Cards"), value: "\(preferences.cardArrangement.selected.count)",
                description: L("Drag a row to change the order. Clicking a card opens Activity Monitor, or Battery settings for power.")
            ) {
                PanelCardRows(preferences: preferences)
            }
            RowDivider()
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

/// The cards of the panel, each with a switch, in the order they show. A page of its own, so it
/// follows the preferences as the rows are switched and dragged.
struct PanelCardRows: View {
    @ObservedObject var preferences: Preferences

    var body: some View {
        SettingsGroup {
            ArrangedRows(
                order: preferences.cardArrangement.order,
                move: preferences.moveCard(_:to:), step: preferences.moveCard(_:by:)
            ) { metric in
                RowToggle(isOn: Binding(
                    get: { preferences.isCardVisible(metric) },
                    set: { _ in preferences.toggleCard(metric) }
                ))
            }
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
