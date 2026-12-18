import AppKit
import SwiftUI
import SysbarCore

// The Command Bar's long lists, each the content of a subpage of its settings page. They observe the
// preferences themselves, so they stay current while the subpage is open.

/// Which parts of the Command Bar are on, one switch each.
struct CommandModulesList: View {
    @ObservedObject var preferences: Preferences

    var body: some View {
        SettingsGroup(
            footer: L("Translate sends the text to Google Translate, and Currency asks frankfurter.dev for the European Central Bank's rates, only when you use them.")
        ) {
            ForEach(Array(CommandModule.allCases.enumerated()), id: \.element) { index, module in
                if index > 0 { RowDivider() }
                SettingsRow(title: module.title, subtitle: module.detail) {
                    RowToggle(isOn: Binding(
                        get: { !preferences.commandBarOffModules.contains(module) },
                        set: { on in
                            if on { preferences.commandBarOffModules.remove(module) } else { preferences.commandBarOffModules.insert(module) }
                        }
                    ))
                }
            }
        }
    }
}

/// The apps on the quick keys: the Command Bar shortcut's modifiers with 1 to 5.
struct QuickKeysList: View {
    @ObservedObject var preferences: Preferences

    var body: some View {
        let modifiers = (preferences.commandBarShortcut ?? .commandSpace).display.replacingOccurrences(of: "Space", with: "")
        SettingsGroup {
            ForEach(0..<Preferences.appSlotCount, id: \.self) { slot in
                if slot > 0 { RowDivider() }
                let path = preferences.commandBarAppSlots[slot]
                SettingsRow(title: "\(modifiers)\(slot + 1)", subtitle: path.isEmpty ? L("No app") : FileManager.default.displayName(atPath: path)) {
                    HStack(spacing: 8) {
                        if !path.isEmpty {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable().frame(width: 20, height: 20)
                            Button(L("Clear")) { setSlot(slot, "") }
                        }
                        Button(L("Choose…")) { choose(slot) }
                    }
                }
            }
        }
    }

    private func setSlot(_ slot: Int, _ path: String) {
        var slots = preferences.commandBarAppSlots
        for index in slots.indices where !path.isEmpty && slots[index] == path { slots[index] = "" }
        slots[slot] = path
        preferences.commandBarAppSlots = slots
    }

    private func choose(_ slot: Int) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.prompt = L("Choose")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        setSlot(slot, url.path)
    }
}

/// A one-line row of a list the user keeps, with its remove button.
private struct ListEntryRow<Detail: View>: View {
    let keyword: String
    var keywordWidth: CGFloat = 70
    @ViewBuilder let detail: Detail
    var onRemove: (() -> Void)?

    var body: some View {
        HStack(spacing: 10) {
            Text(keyword).monospaced().frame(width: keywordWidth, alignment: .leading)
            detail
            Spacer(minLength: 12)
            if let onRemove {
                Button(L("Remove"), action: onRemove)
            } else {
                Text(L("Built in")).font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(minHeight: 40)
    }
}

/// The fields for adding one entry, in a card of their own.
private struct AdderGroup<Fields: View>: View {
    let addTitle: String
    let canAdd: Bool
    let add: () -> Void
    @ViewBuilder let fields: Fields

    var body: some View {
        SettingsGroup(title: L("Add one")) {
            VStack(spacing: 6) {
                fields
                HStack {
                    Spacer()
                    Button(addTitle, action: add).disabled(!canAdd)
                }
            }
            .textFieldStyle(.roundedBorder)
            .padding(12)
        }
    }
}

/// Web searches and links: those that come with Sysbar, and the user's own.
struct QuickLinksEditor: View {
    @ObservedObject var preferences: Preferences
    @State private var name = ""
    @State private var keyword = ""
    @State private var address = ""

    var body: some View {
        SettingsGroup {
            let builtIn = QuickLink.builtIn
            ForEach(Array(builtIn.enumerated()), id: \.element.id) { index, link in
                if index > 0 { RowDivider() }
                ListEntryRow(keyword: link.keyword) { Text(link.name) }
            }
            ForEach(preferences.commandBarQuickLinks) { link in
                RowDivider()
                ListEntryRow(keyword: link.keyword) {
                    Text(link.name)
                } onRemove: {
                    preferences.commandBarQuickLinks.removeAll { $0.id == link.id }
                }
            }
        }
        AdderGroup(addTitle: L("Add"), canAdd: canAdd, add: add) {
            TextField(L("Name"), text: $name)
            TextField(L("Keyword"), text: $keyword)
            TextField("https://example.com/search?q={query}", text: $address)
        }
    }

    private var canAdd: Bool {
        let trimmed = address.trimmingCharacters(in: .whitespaces)
        return !name.trimmingCharacters(in: .whitespaces).isEmpty
            && URL(string: trimmed.replacingOccurrences(of: "{query}", with: "x"))?.scheme?.hasPrefix("http") == true
    }

    private func add() {
        preferences.commandBarQuickLinks.append(QuickLink(
            name: name.trimmingCharacters(in: .whitespaces), keyword: keyword.trimmingCharacters(in: .whitespaces),
            template: address.trimmingCharacters(in: .whitespaces)
        ))
        name = ""
        keyword = ""
        address = ""
    }
}

/// Text the user keeps, typed where the cursor is.
struct SnippetsEditor: View {
    @ObservedObject var preferences: Preferences
    @State private var name = ""
    @State private var keyword = ""
    @State private var text = ""

    var body: some View {
        if !preferences.commandBarSnippets.isEmpty {
            SettingsGroup {
                ForEach(Array(preferences.commandBarSnippets.enumerated()), id: \.element.id) { index, snippet in
                    if index > 0 { RowDivider() }
                    ListEntryRow(keyword: snippet.keyword, keywordWidth: 60) {
                        VStack(alignment: .leading) {
                            Text(snippet.name)
                            Text(snippet.text).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                    } onRemove: {
                        preferences.commandBarSnippets.removeAll { $0.id == snippet.id }
                    }
                }
            }
        }
        AdderGroup(addTitle: L("Add"), canAdd: !text.isEmpty && !(name.isEmpty && keyword.isEmpty), add: add) {
            TextField(L("Name"), text: $name)
            TextField(L("Keyword"), text: $keyword)
            TextField(L("Text"), text: $text, axis: .vertical).lineLimit(1...4)
        }
    }

    private func add() {
        preferences.commandBarSnippets.append(CommandSnippet(
            name: name.trimmingCharacters(in: .whitespaces), keyword: keyword.trimmingCharacters(in: .whitespaces), text: text
        ))
        name = ""
        keyword = ""
        text = ""
    }
}

/// The words that run a command at once. They are added from the Command Bar, so this only removes.
struct AliasesEditor: View {
    @ObservedObject var preferences: Preferences

    var body: some View {
        let aliases = preferences.commandBarAliases
        if !aliases.isEmpty {
            SettingsGroup {
                ForEach(Array(aliases.keys.sorted().enumerated()), id: \.element) { index, alias in
                    if index > 0 { RowDivider() }
                    ListEntryRow(keyword: alias, keywordWidth: 90) {
                        Text(Self.describe(aliases[alias] ?? "")).foregroundStyle(.secondary).lineLimit(1)
                    } onRemove: {
                        preferences.commandBarAliases[alias] = nil
                    }
                }
            }
        }
    }

    /// A readable name for a command id: an app's name, else the id's last part.
    private static func describe(_ id: String) -> String {
        if id.hasPrefix("app:") {
            let rest = String(id.dropFirst(4))
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: rest) ?? (rest.hasPrefix("/") ? URL(fileURLWithPath: rest) : nil) {
                return FileManager.default.displayName(atPath: url.path)
            }
        }
        return id.split(separator: ":").last.map(String.init) ?? id
    }
}

/// Labels for ports, shown beside the port in Listening Ports.
struct NamedPortsEditor: View {
    @ObservedObject var preferences: Preferences
    @State private var port = ""
    @State private var name = ""

    var body: some View {
        if !preferences.commandBarNamedPorts.isEmpty {
            SettingsGroup {
                ForEach(Array(preferences.commandBarNamedPorts.enumerated()), id: \.element.id) { index, entry in
                    if index > 0 { RowDivider() }
                    ListEntryRow(keyword: ":\(entry.port)", keywordWidth: 70) {
                        Text(entry.name)
                    } onRemove: {
                        preferences.commandBarNamedPorts.removeAll { $0.port == entry.port }
                    }
                }
            }
        }
        AdderGroup(addTitle: L("Add"), canAdd: canAdd, add: add) {
            TextField(L("Port"), text: $port)
            TextField(L("Name"), text: $name)
            if !port.isEmpty && parsedPort == nil {
                Text(L("Port must be a number between 1 and 65535."))
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
    }

    private var parsedPort: Int? {
        let trimmed = port.trimmingCharacters(in: .whitespaces)
        guard let value = Int(trimmed), NamedPort.validPort(value) else { return nil }
        return value
    }

    private var canAdd: Bool {
        parsedPort != nil && !name.trimmingCharacters(in: .whitespaces).isEmpty
    }

    private func add() {
        guard let port = parsedPort else { return }
        preferences.commandBarNamedPorts = NamedPort.setting(name, for: port, in: preferences.commandBarNamedPorts)
        self.port = ""
        name = ""
    }
}
