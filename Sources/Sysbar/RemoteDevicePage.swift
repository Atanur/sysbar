import SysbarCore
import SwiftUI

/// One remote device's page: whether it answers right now, how it is reached, which cards its tab
/// shows, how it is sampled, and removing it. The device is checked each time the page opens.
struct RemoteDevicePage: View {
    let device: RemoteDevice
    @ObservedObject var preferences: Preferences
    @ObservedObject var statuses: DeviceStatusStore
    @State private var editing = false
    @State private var confirmsRemoval = false

    var body: some View {
        SettingsPageScaffold(
            symbol: device.icon.symbol, title: device.name, subtitle: device.address,
            back: .devices, animating: AnyHashable(statuses.status(of: device.id))
        ) {
            Button { editing = true } label: {
                Label(L("Edit"), systemImage: "pencil")
            }
            .help(L("Change its name and how it is reached"))
        } content: {
            if !device.problems.isEmpty { problemsNotice }
            statusGroup
            connectionGroup
            monitoringGroup
            removeGroup
        }
        .onAppear { statuses.check(device) }
        .onChange(of: statuses.status(of: device.id)) { _, status in
            if let message = status?.message { announce(message) }
        }
        .sheet(isPresented: $editing) {
            DeviceEditor(
                device: device,
                onSave: { saved in
                    let previous = device
                    preferences.saveDevice(saved)
                    editing = false
                    guard saved.connectsDifferently(from: previous) else { return }
                    // A kept-warm connection belongs to the old settings; end it first, so the check
                    // connects with the new ones.
                    Task {
                        await SSHRunner().closeConnection(previous)
                        statuses.check(saved)
                    }
                },
                onCancel: { editing = false }
            )
        }
    }

    // MARK: Groups

    /// Stored settings that no longer pass validation cannot be saved, so changes here would not
    /// stick until the connection is fixed in the editor.
    private var problemsNotice: some View {
        SettingsNotice(
            message: (device.problems.map { DeviceEditor.message(for: $0) }
                + [L("Fix this with Edit; until then changes on this page are not saved.")]).joined(separator: " ")
        ) {
            Button(L("Edit")) { editing = true }
        }
    }

    private var statusGroup: some View {
        SettingsGroup {
            switch statuses.status(of: device.id) ?? .checking {
            case .checking:
                SettingsRow(title: L("Checking…")) {
                    ProgressView().controlSize(.small)
                }
            case .connected(let text):
                statusRow(text: text, color: Color(nsColor: .systemGreen))
            case .failed(let text):
                statusRow(text: text, color: Color(nsColor: .systemRed))
            }
        }
    }

    private func statusRow(text: String, color: Color) -> some View {
        SettingsRow(title: text) {
            Button(L("Check again")) { statuses.check(device) }
        }
        .foregroundStyle(color)
        .textSelection(.enabled)
    }

    private var connectionGroup: some View {
        SettingsGroup(
            title: L("Connection"),
            footer: L("It uses an ssh key or ssh-agent, never a password. Connect once from Terminal first.")
        ) {
            infoRow(L("Server"), device.host)
            RowDivider()
            infoRow(L("User"), device.user.isEmpty ? L("Same as on this Mac") : device.user)
            RowDivider()
            infoRow(L("Port"), device.port.map(String.init) ?? "22")
            RowDivider()
            infoRow(L("Key file"), device.identityFile.isEmpty ? L("ssh-agent or the default key") : device.identityFile)
        }
    }

    private var monitoringGroup: some View {
        SettingsGroup(
            title: L("Monitoring"),
            footer: L("Sampled while its tab is shown, and for the keep-monitoring time after the panel closes.")
        ) {
            SubpageRow(
                title: L("Cards"), value: "\(device.cardArrangement.selected.count)",
                description: L("Drag a row to change the order. Disk and GPU cards appear only if the server reports that data. The process table is always shown.")
            ) {
                RemoteCardsList(deviceID: device.id, preferences: preferences)
            }
            RowDivider()
            SettingsRow(title: L("Card layout")) {
                Picker(L("Card layout"), selection: Binding(
                    get: { device.cardLayout ?? preferences.cardLayout },
                    set: { save(cardLayout: $0) }
                )) {
                    ForEach(CardLayoutMode.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .fixedSize()
            }
            RowDivider()
            SettingsRow(title: L("Refresh rate")) {
                IntervalSlider(
                    value: Binding(get: { device.interval }, set: { save(interval: $0) }),
                    range: SamplingInterval.remoteRange,
                    step: 1,
                    normalize: SamplingInterval.normalizedRemote,
                    debounce: .milliseconds(500)
                )
            }
            RowDivider()
            SettingsRow(title: L("Keep monitoring after closing")) {
                Picker(L("Keep monitoring after closing"), selection: Binding(get: { device.keepMonitoring }, set: { save(keepMonitoring: $0) })) {
                    ForEach(KeepMonitoring.choices, id: \.self) { Text(Self.title(of: $0)).tag($0) }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .fixedSize()
            }
        }
    }

    private var removeGroup: some View {
        SettingsGroup {
            SettingsRow(title: L("Remove device"),
                subtitle: L("Only Sysbar forgets it; nothing changes on the device")
            ) {
                Button(L("Remove…"), role: .destructive) { confirmsRemoval = true }
            }
        }
        .confirmationDialog(L("Remove %@?", device.name), isPresented: $confirmsRemoval) {
            Button(L("Remove"), role: .destructive) {
                let removed = device
                statuses.forget(removed.id)
                preferences.deleteDevice(id: removed.id)
                Task { await SSHRunner().closeConnection(removed) }
            }
            Button(L("Cancel"), role: .cancel) {}
        }
    }

    private func infoRow(_ title: String, _ value: String) -> some View {
        SettingsRow(title: title) {
            Text(value)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .textSelection(.enabled)
        }
    }

    // MARK: Changes

    /// Cards and sampling take effect as they are changed; only the connection needs the editor.
    /// Starts from the stored device, not the one this view was drawn with, so a late write (the
    /// slider's, after its pause) does not undo a change made in the meantime.
    private func save(
        interval: TimeInterval? = nil, keepMonitoring: KeepMonitoring? = nil, cardLayout: CardLayoutMode? = nil
    ) {
        guard let current = preferences.device(id: device.id) else { return }
        let arrangement = current.cardArrangement
        preferences.saveDevice(RemoteDevice(
            id: current.id, name: current.name, host: current.host, user: current.user, port: current.port,
            identityFile: current.identityFile, cards: arrangement.selected, cardOrder: arrangement.order,
            interval: interval ?? current.interval, keepMonitoring: keepMonitoring ?? current.keepMonitoring,
            icon: current.icon, cardLayout: cardLayout ?? current.cardLayout
        ))
    }

    private static func title(of choice: KeepMonitoring) -> String {
        switch choice {
        case .off: L("Off")
        case .always: L("Always")
        case .minutes(let minutes) where minutes >= 60: L("%@h", "\(minutes / 60)")
        case .minutes(let minutes): L("%@m", "\(minutes)")
        }
    }
}

extension RemoteCard {
    /// Name used on the device's page.
    var displayName: String {
        switch self {
        case .cpu: L("Processor (CPU)")
        case .memory: L("Memory (RAM)")
        case .load: L("Load average")
        case .network: L("Network")
        case .disk: L("Disk")
        case .gpu: L("Graphics (GPU)")
        case .power: L("Power")
        }
    }

    var symbol: String {
        switch self {
        case .cpu: "cpu"
        case .memory: "memorychip"
        case .load: "gauge.with.dots.needle.33percent"
        case .network: "arrow.up.arrow.down"
        case .disk: "internaldrive"
        case .gpu: "display"
        case .power: "bolt"
        }
    }
}

/// A remote device's cards, each with a switch, in the order its tab shows them. A page of its own
/// that reads the stored device, so a quick second change builds on the first.
private struct RemoteCardsList: View {
    let deviceID: UUID
    @ObservedObject var preferences: Preferences

    private var arrangement: Arrangement<RemoteCard> {
        preferences.device(id: deviceID)?.cardArrangement ?? Arrangement<RemoteCard>(order: [], selected: [])
    }

    var body: some View {
        SettingsGroup {
            ArrangedRows(
                order: arrangement.order,
                move: { save(arrangement.moving($0, to: $1)) },
                step: { save(arrangement.moving($0, by: $1)) }
            ) { card in
                RowToggle(isOn: Binding(
                    get: { arrangement.contains(card) },
                    set: { _ in save(arrangement.toggling(card, minimum: 0)) }
                ))
            }
        }
    }

    private func save(_ cards: Arrangement<RemoteCard>) {
        guard let current = preferences.device(id: deviceID) else { return }
        preferences.saveDevice(RemoteDevice(
            id: current.id, name: current.name, host: current.host, user: current.user, port: current.port,
            identityFile: current.identityFile, cards: cards.selected, cardOrder: cards.order,
            interval: current.interval, keepMonitoring: current.keepMonitoring, icon: current.icon,
            cardLayout: current.cardLayout
        ))
    }
}
