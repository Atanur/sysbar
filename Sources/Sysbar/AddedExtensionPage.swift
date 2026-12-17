import SwiftUI
import SysbarCore

/// An added extension's own settings page: its switch, what it asks for and why, what it adds to
/// Sysbar, where it comes from, and its log, reload and remove.
struct AddedExtensionPage: View {
    @ObservedObject var extensions: ExtensionManager
    @ObservedObject var preferences: Preferences
    let id: String
    /// After it is removed, the page goes back to the list of them all.
    let onRemoved: () -> Void
    @State private var showsLog = false
    @Environment(\.openSettingsPage) private var openPage

    private var entry: ExtensionManager.Entry? { extensions.entries.first { $0.id == id } }

    var body: some View {
        if let entry, let manifest = entry.manifest {
            page(entry, manifest)
        }
    }

    private func page(_ entry: ExtensionManager.Entry, _ manifest: ExtensionManifest) -> some View {
        let isOn = extensions.isOn(entry)
        return SettingsPageScaffold(
            symbol: manifest.symbol ?? "puzzlepiece.extension", title: manifest.name, subtitle: manifest.description,
            back: .extensions, animating: AnyHashable(isOn),
            accessory: {
                RowToggle(isOn: Binding(get: { isOn }, set: { extensions.setOn($0, for: entry) }))
                    .environment(\.settingsRowTitle, manifest.name)
            }
        ) {
            notice(entry)
            permissionsGroup(manifest, isOn: isOn)
            addsGroup(manifest)
            aboutGroup(entry, manifest)
        }
        .sheet(isPresented: $showsLog) {
            ExtensionLogView(extensions: extensions, id: id)
        }
    }

    /// Only while it has a problem, or asks for more than it was allowed.
    @ViewBuilder
    private func notice(_ entry: ExtensionManager.Entry) -> some View {
        if let problem = entry.problem {
            SettingsNotice(message: problem) {
                Button(L("Show Log")) { showsLog = true }
            }
        } else if extensions.needsApproval(entry) {
            SettingsNotice(message: L("It asks for more than you allowed.")) {
                Button(L("Allow…")) { extensions.setOn(true, for: entry) }
            }
        }
    }

    private func permissionsGroup(_ manifest: ExtensionManifest, isOn: Bool) -> some View {
        SettingsGroup(title: L("What it asks for")) {
            let asked = manifest.askedPermissions
            if asked.isEmpty {
                SettingsRow(title: L("Needs no special access")) { EmptyView() }
            }
            ForEach(Array(asked.enumerated()), id: \.element) { index, permission in
                if index > 0 { RowDivider() }
                SettingsRow(title: permission.title, subtitle: reason(permission, manifest)) {
                    if isOn { Text(L("Allowed")).font(.caption).foregroundStyle(.secondary) }
                }
            }
        }
    }

    private func addsGroup(_ manifest: ExtensionManifest) -> some View {
        SettingsGroup(title: L("What it adds")) {
            let commands = extensions.commands[id] ?? []
            SettingsRow(
                title: L("Command Bar"),
                subtitle: commands.isEmpty ? L("No commands") : commands.map(\.title).joined(separator: ", ")
            ) {
                if !commands.isEmpty, !preferences.commandBarEnabled {
                    Button(L("Turn on the Command Bar")) { openPage(.commandBar) }
                }
            }
            if preferences.sysbarPlacement == .notch {
                RowDivider()
                SettingsRow(
                    title: L("Beside the notch"),
                    subtitle: extensions.islands[id].map { [$0.text].filter { !$0.isEmpty }.joined() } ?? L("Nothing now")
                ) {
                    Picker(L("Beside the notch"), selection: Binding(
                        get: { extensions.islandVisibility(for: id) },
                        set: { extensions.setIslandVisibility($0, for: id) }
                    )) {
                        ForEach(ExtensionManager.islandChoices, id: \.self) { Text($0.extensionTitle).tag($0) }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
            }
            RowDivider()
            SettingsRow(
                title: L("A tab of its own"),
                subtitle: extensions.panelIDs.contains(id)
                    ? (preferences.sysbarPlacement == .notch ? L("In the panel and the island") : L("In the panel"))
                    : L("None")
            ) { EmptyView() }
        }
    }

    private func aboutGroup(_ entry: ExtensionManager.Entry, _ manifest: ExtensionManifest) -> some View {
        SettingsGroup(title: L("About this extension")) {
            SettingsRow(title: L("Made by")) {
                Text(manifest.author.isEmpty ? L("Unknown") : manifest.author).foregroundStyle(.secondary)
            }
            RowDivider()
            SettingsRow(title: L("Version")) { Text(manifest.version).foregroundStyle(.secondary) }
            RowDivider()
            actionRow(L("Show Log")) { showsLog = true }
            RowDivider()
            actionRow(L("Reload")) { extensions.reload(entry) }
            RowDivider()
            actionRow(L("Show in Finder")) { extensions.reveal(entry) }
            RowDivider()
            actionRow(L("Remove…"), isDestructive: true) {
                extensions.remove(entry)
                if extensions.manifest(for: id) == nil { onRemoved() }
            }
        }
    }

    private func actionRow(_ title: String, isDestructive: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            SettingsRow(title: title) { EmptyView() }
                .foregroundStyle(isDestructive ? Color.red : Color.primary)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func reason(_ permission: ExtensionPermission, _ manifest: ExtensionManifest) -> String {
        let hosts = permission == .network ? manifest.hosts.joined(separator: ", ") : ""
        return [manifest.permissions[permission] ?? "", hosts].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

extension NotchVisibility {
    /// For an extension's item, whose "on" is having something to show.
    var extensionTitle: String {
        switch self {
        case .activeOrOpen: L("While it shows something, and when open")
        default: title
        }
    }
}
