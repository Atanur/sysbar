import SwiftUI
import SysbarCore

/// This Mac and every machine Sysbar watches, each opening its own page, with the ways to add one.
struct DevicesPage: View {
    @ObservedObject var preferences: Preferences
    @ObservedObject var statuses: DeviceStatusStore
    /// Opens the editor for a new device.
    let onAdd: () -> Void
    @Environment(\.openSettingsPage) private var openPage

    var body: some View {
        SettingsPageScaffold(page: .devices) {
            SettingsGroup(footer: L("A machine you add is watched over SSH, with a key or the ssh-agent on this Mac. Its tab appears beside this Mac's in the panel.")) {
                row(title: preferences.thisMacTitle, subtitle: L("Read directly, with no connection"), page: .thisMac, status: nil)
                ForEach(preferences.devices) { device in
                    RowDivider()
                    row(
                        title: device.name, subtitle: device.user.isEmpty ? device.host : "\(device.user)@\(device.host)",
                        page: .device(device.id), status: statuses.status(of: device.id)
                    )
                }
            }
            HStack(spacing: 8) {
                Spacer()
                Button(L("Find on this network…")) { openPage(.findDevices) }
                Button(L("Add manually…"), action: onAdd)
            }
        }
    }

    private func row(title: String, subtitle: String, page: SettingsPage, status: DeviceStatus?) -> some View {
        Button { openPage(page) } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).lineLimit(1)
                    Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 12)
                if let status { StatusDot(status: status) }
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(L("Opens its page"))
    }
}
