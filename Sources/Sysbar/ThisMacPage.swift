import AppKit
import SysbarCore
import SwiftUI

/// This Mac's page, opened from the Devices list: which cards its tab shows, then what the Mac is.
/// It can be renamed but not removed.
struct ThisMacPage: View {
    @ObservedObject var preferences: Preferences
    @StateObject private var details = ThisMacDetails()
    @State private var copied = false
    @State private var renaming = false

    private var info: SystemInfo { details.info }
    private var battery: BatteryInfo? { details.battery }
    private var model: String { info.modelName ?? info.modelIdentifier }

    var body: some View {
        SettingsPageScaffold(
            symbol: SettingsPage.thisMac.symbol, title: preferences.thisMacTitle, subtitle: subtitle,
            back: .devices
        ) {
            Button { renaming = true } label: {
                Label(L("Rename"), systemImage: "pencil")
            }
            .help(L("Its name is shown on its tab in the popover."))
        } content: {
            cardsGroup
            aboutGroups
        }
        .sheet(isPresented: $renaming) {
            ThisMacNameEditor(
                name: preferences.thisMacName,
                onSave: { name in
                    preferences.thisMacName = name
                    renaming = false
                },
                onCancel: { renaming = false }
            )
        }
    }

    /// The model, with "This Mac" in front once the Mac has a name of its own.
    private var subtitle: String {
        preferences.thisMacTitle == L("This Mac") ? model : "\(L("This Mac")) · \(model)"
    }

    @ViewBuilder
    private var aboutGroups: some View {
        SettingsGroup(title: L("About this Mac")) {
            infoRow(L("Chip"), info.chip)
            RowDivider()
            infoRow(L("Model"), model)
                .help(info.modelIdentifier)
            RowDivider()
            infoRow(L("System"), info.osVersion)
            RowDivider()
            infoRow(L("Memory"), Format.gigabytes(info.memoryBytes))
            RowDivider()
            infoRow(L("Cores"), coresText)
            if let total = info.diskTotalBytes, let free = info.diskFreeBytes {
                RowDivider()
                infoRow(L("Disk"), L("%1$@ free / %2$@", Format.gigabytes(free), Format.gigabytes(total)))
            }
            RowDivider()
            infoRow(L("Uptime"), Format.uptime(info.uptime))
            RowDivider()
            SettingsRow(title: L("Copy as text"), subtitle: L("The details of this Mac")) {
                Button(copied ? L("Copied") : L("Copy"), action: copySummary)
            }
        }

        if let battery {
            SettingsGroup(title: L("Battery")) {
                infoRow(L("Charge"), PowerSummary.headline(battery: battery) ?? Format.percent(battery.fraction))
                if let health = battery.health {
                    RowDivider()
                    infoRow(L("Health"), Format.percent(health))
                }
                if let cycles = battery.cycleCount {
                    RowDivider()
                    infoRow(L("Cycle count"), "\(cycles)")
                }
            }
        }
    }

    private var cardsGroup: some View {
        SettingsGroup {
            SubpageRow(
                title: L("Cards"), value: "\(preferences.cardArrangement.selected.count)",
                description: L("Drag a row to change the order. Clicking a card opens Activity Monitor, or Battery settings for power.")
            ) {
                ThisMacCardsList(preferences: preferences)
            }
        }
    }

    private func copySummary() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(summary, forType: .string)
        copied = true
        announce(L("Copied"))
        Task {
            try? await Task.sleep(for: .seconds(2))
            copied = false
        }
    }

    private var summary: String {
        var lines = [
            "\(L("Chip")): \(info.chip)",
            "\(L("Model")): \(model) (\(info.modelIdentifier))",
            "\(L("System")): \(info.osVersion)",
            "\(L("Memory")): \(Format.gigabytes(info.memoryBytes))",
            "\(L("Cores")): \(coresText)",
        ]
        if let total = info.diskTotalBytes, let free = info.diskFreeBytes {
            lines.append("\(L("Disk")): \(L("%1$@ free / %2$@", Format.gigabytes(free), Format.gigabytes(total)))")
        }
        lines.append("\(L("Uptime")): \(Format.uptime(info.uptime))")
        if let battery {
            lines.append("\(L("Battery")): \(PowerSummary.headline(battery: battery) ?? Format.percent(battery.fraction))")
            if let health = battery.health { lines.append("\(L("Health")): \(Format.percent(health))") }
            if let cycles = battery.cycleCount { lines.append("\(L("Cycle count")): \(cycles)") }
        }
        return lines.joined(separator: "\n")
    }

    /// "8 · 6 performance + 2 efficiency" on Apple silicon, the plain count elsewhere.
    private var coresText: String {
        let total = max(info.performanceCores + info.efficiencyCores, info.logicalCores)
        guard info.performanceCores > 0 else { return "\(total)" }
        return L("%1$@ · %2$@ performance + %3$@ efficiency", "\(total)", "\(info.performanceCores)", "\(info.efficiencyCores)")
    }

    private func infoRow(_ title: String, _ value: String) -> some View {
        SettingsRow(title: title) {
            Text(value)
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .multilineTextAlignment(.trailing)
                .textSelection(.enabled)
        }
    }

}

/// What the page shows about this Mac, read once when the page opens rather than each time a
/// setting on it changes.
@MainActor
private final class ThisMacDetails: ObservableObject {
    let info = SystemInfoProbe.read()
    let battery = BatteryProbe.read()
}

/// The cards of this Mac's tab, each with a switch, in the order they show. A page of its own, so
/// it follows the preferences as the rows are switched and dragged.
private struct ThisMacCardsList: View {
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
