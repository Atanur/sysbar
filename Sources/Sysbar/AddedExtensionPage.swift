import SwiftUI
import SysbarCore

/// An added extension's own settings page: its switch, what it asks for and why, what it adds to
/// Sysbar, where it comes from, and its log, reload and remove.
struct AddedExtensionPage: View {
    @ObservedObject var extensions: ExtensionManager
    let id: String
    /// After it is removed, the page goes back to the list of them all.
    let onRemoved: () -> Void
    @State private var showsLog = false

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
            accessory: {
                RowToggle(isOn: Binding(get: { isOn }, set: { extensions.setOn($0, for: entry) }))
                    .environment(\.settingsRowTitle, manifest.name)
            }
        ) {
            SettingsGroup(title: L("What it asks for")) {
                let asked = manifest.askedPermissions
                if asked.isEmpty {
                    SettingsRow(symbol: "checkmark.shield", title: L("Needs no special access")) { EmptyView() }
                }
                ForEach(Array(asked.enumerated()), id: \.element) { index, permission in
                    if index > 0 { RowDivider() }
                    SettingsRow(symbol: permission.symbol, title: permission.title, subtitle: reason(permission, manifest)) {
                        if isOn { Text(L("Allowed")).font(.caption).foregroundStyle(.secondary) }
                    }
                }
            }

            SettingsGroup(title: L("What it adds")) {
                let commands = extensions.commands[id] ?? []
                SettingsRow(
                    symbol: "command", title: L("Command Bar"),
                    subtitle: commands.isEmpty ? L("No commands") : commands.map(\.title).joined(separator: ", ")
                ) { EmptyView() }
                RowDivider()
                SettingsRow(
                    symbol: "macbook", title: L("Beside the notch"),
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
                RowDivider()
                SettingsRow(
                    symbol: "rectangle.on.rectangle", title: L("A tab of its own"),
                    subtitle: extensions.panelIDs.contains(id) ? L("In the panel and the island") : L("None")
                ) { EmptyView() }
            }

            SettingsGroup(title: L("Details")) {
                SettingsRow(symbol: "number", title: L("Version")) {
                    Text(manifest.version).foregroundStyle(.secondary)
                }
                if !manifest.author.isEmpty {
                    RowDivider()
                    SettingsRow(symbol: "person", title: L("Author")) {
                        Text(manifest.author).foregroundStyle(.secondary)
                    }
                }
                RowDivider()
                SettingsRow(
                    symbol: "folder", title: entry.isDeveloper ? L("Loaded from a folder for development") : L("Installed"),
                    subtitle: entry.folder.path
                ) {
                    Button(L("Show in Finder")) { extensions.reveal(entry) }
                }
            }

            HStack(spacing: 8) {
                Button(L("Show Log")) { showsLog = true }
                Button(L("Reload")) { extensions.reload(entry) }
                Spacer(minLength: 0)
                Button(L("Remove…")) {
                    extensions.remove(entry)
                    if extensions.manifest(for: id) == nil { onRemoved() }
                }
            }
        }
        .sheet(isPresented: $showsLog) {
            ExtensionLogView(extensions: extensions, id: id)
        }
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
