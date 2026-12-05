import SwiftUI
import SysbarCore

/// The extensions added to Sysbar, installed or loaded from a folder: each with what it asks for,
/// its switch, and its log, reload and remove.
struct AddedExtensionsGroup: View {
    @ObservedObject var preferences: Preferences
    @ObservedObject var extensions: ExtensionManager
    let openPage: (SettingsPage) -> Void
    @State private var logsFor: String?

    var body: some View {
        SettingsGroup(
            title: L("Community"),
            footer: L("Extensions run JavaScript that can only do what they ask for here, and Sysbar asks you before turning one on. Their commands are in the Command Bar. A folder loaded for development reloads whenever you save a file in it.")
        ) {
            if extensions.entries.isEmpty {
                Text(L("No extensions yet. Load a folder with a manifest.json and a main.js to try one."))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 12)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            ForEach(extensions.entries) { entry in
                row(entry)
                RowDivider(inset: 50)
            }
            HStack(spacing: 8) {
                Button(L("Load Folder…")) { extensions.addDeveloperFolder() }
                Button(L("Open Extensions Folder")) { extensions.openInstallFolder() }
                Spacer(minLength: 0)
                if !preferences.commandBarEnabled, !extensions.entries.isEmpty {
                    Button(L("Turn on the Command Bar")) { openPage(.commandBar) }
                        .buttonStyle(.link)
                        .font(.caption)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
        }
        .sheet(item: Binding(get: { logsFor.map(LogTarget.init) }, set: { logsFor = $0?.id })) { target in
            ExtensionLogView(extensions: extensions, id: target.id)
        }
    }

    private struct LogTarget: Identifiable { let id: String }

    private func row(_ entry: ExtensionManager.Entry) -> some View {
        let manifest = entry.manifest
        let isOn = extensions.isOn(entry)
        let commands = extensions.commands[entry.id] ?? []
        return HStack(alignment: .top, spacing: 12) {
            IconTile(symbol: manifest?.symbol ?? "puzzlepiece.extension", size: 28)
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(manifest?.name ?? entry.folder.lastPathComponent).fontWeight(.medium)
                    if let version = manifest?.version {
                        Text(version).font(.caption).foregroundStyle(.secondary)
                    }
                    if entry.isDeveloper { Tag(text: L("Developer")) }
                }
                if let problem = entry.problem {
                    Label(problem, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                } else if let manifest, !manifest.description.isEmpty {
                    Text(manifest.description).font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let manifest {
                    permissions(manifest, isOn: isOn)
                }
                if extensions.needsApproval(entry) {
                    Label(L("It asks for more than you allowed. Turn it on again to allow it."), systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                if isOn, !commands.isEmpty {
                    Text(L("Adds %@ to the Command Bar", commands.map(\.title).joined(separator: ", ")))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 12)
            HStack(spacing: 8) {
                if manifest != nil, entry.problem == nil {
                    RowToggle(isOn: Binding(get: { isOn }, set: { extensions.setOn($0, for: entry) }))
                        .environment(\.settingsRowTitle, manifest?.name ?? "")
                }
                Menu {
                    Button(L("Show Log")) { logsFor = entry.id }
                    Button(L("Reload")) { extensions.reload(entry) }
                    Button(L("Show in Finder")) { extensions.reveal(entry) }
                    Divider()
                    Button(L("Remove…")) { extensions.remove(entry) }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .accessibilityLabel(L("More"))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    @ViewBuilder
    private func permissions(_ manifest: ExtensionManifest, isOn: Bool) -> some View {
        let asked = manifest.askedPermissions
        if asked.isEmpty {
            Text(L("Needs no special access")).font(.caption2).foregroundStyle(.tertiary)
        } else {
            HStack(spacing: 5) {
                ForEach(asked, id: \.self) { permission in
                    let reason = manifest.permissions[permission] ?? ""
                    let hosts = permission == .network ? manifest.hosts.joined(separator: ", ") : ""
                    AccessBadge(
                        symbol: permission.symbol, title: permission.title,
                        reason: [reason, hosts].filter { !$0.isEmpty }.joined(separator: "\n"),
                        isSensitive: permission.isSensitive, stateText: isOn ? L("Allowed") : nil
                    )
                }
            }
        }
    }
}

/// A small grey label beside a name.
private struct Tag: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.caption2.weight(.medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(Capsule().fill(Color.primary.opacity(0.08)))
    }
}

/// What an extension wrote with console.log, and its errors, newest last.
struct ExtensionLogView: View {
    @ObservedObject var extensions: ExtensionManager
    let id: String
    @Environment(\.dismiss) private var dismiss

    private static let time: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter
    }()

    private var entry: ExtensionManager.Entry? { extensions.entries.first { $0.id == id } }

    var body: some View {
        let lines = extensions.logs[id] ?? []
        VStack(spacing: 0) {
            HStack {
                Text(L("%@ Log", entry?.manifest?.name ?? id)).font(.headline)
                Spacer()
            }
            .padding(12)
            Divider()
            if lines.isEmpty {
                Text(L("Nothing logged yet."))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 3) {
                            ForEach(lines) { line in
                                HStack(alignment: .firstTextBaseline, spacing: 8) {
                                    Text(Self.time.string(from: line.date)).foregroundStyle(.tertiary)
                                    Text(line.text)
                                        .foregroundStyle(line.isError ? Color.red : .primary)
                                        .textSelection(.enabled)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                .font(.system(.caption, design: .monospaced))
                                .id(line.id)
                            }
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .onAppear { proxy.scrollTo(lines.last?.id) }
                    .onChange(of: lines.count) { _, _ in proxy.scrollTo(lines.last?.id) }
                }
            }
            Divider()
            HStack {
                if let entry {
                    Button(L("Clear")) { extensions.clearLog(entry) }
                    Button(L("Reload")) { extensions.reload(entry) }
                }
                Spacer()
                Button(L("Done")) { dismiss() }.keyboardShortcut(.defaultAction)
            }
            .padding(12)
        }
        .frame(width: 560, height: 380)
    }
}
