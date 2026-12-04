import SwiftUI
import SysbarCore

/// The sheet the command bar's lists are edited in: a title, a line on what it is, the rows, a way to
/// add one, and Done.
private struct EditorSheet<Rows: View, Adder: View>: View {
    let title: String
    let message: String
    @ViewBuilder let rows: Rows
    @ViewBuilder let adder: Adder
    let onDone: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.headline)
            Text(message).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            List { rows }.frame(height: 200)
            adder
            HStack {
                Spacer()
                Button(L("Done"), action: onDone).keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 480)
    }
}

struct QuickLinksSheet: View {
    @Binding var links: [QuickLink]
    let onDone: () -> Void
    @State private var name = ""
    @State private var keyword = ""
    @State private var address = ""

    var body: some View {
        EditorSheet(
            title: L("Web searches and links"),
            message: L("Type the keyword and words to search: put {query} in the address where they go. An address without it opens by name.")
        ) {
            ForEach(QuickLink.builtIn) { link in row(link, removable: false) }
            ForEach(links) { link in row(link, removable: true) }
        } adder: {
            HStack(spacing: 6) {
                TextField(L("Name"), text: $name).frame(width: 90)
                TextField(L("Keyword"), text: $keyword).frame(width: 70)
                TextField("https://example.com/search?q={query}", text: $address)
                Button(L("Add"), action: add).disabled(!canAdd)
            }
            .textFieldStyle(.roundedBorder)
        } onDone: { onDone() }
    }

    private func row(_ link: QuickLink, removable: Bool) -> some View {
        HStack {
            Text(link.keyword).monospaced().frame(width: 50, alignment: .leading)
            Text(link.name)
            Spacer()
            if removable {
                Button(L("Remove")) { links.removeAll { $0.id == link.id } }
            } else {
                Text(L("Built in")).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var canAdd: Bool {
        let trimmed = address.trimmingCharacters(in: .whitespaces)
        return !name.trimmingCharacters(in: .whitespaces).isEmpty
            && URL(string: trimmed.replacingOccurrences(of: "{query}", with: "x"))?.scheme?.hasPrefix("http") == true
    }

    private func add() {
        links.append(QuickLink(
            name: name.trimmingCharacters(in: .whitespaces), keyword: keyword.trimmingCharacters(in: .whitespaces),
            template: address.trimmingCharacters(in: .whitespaces)
        ))
        name = ""
        keyword = ""
        address = ""
    }
}

struct SnippetsSheet: View {
    @Binding var snippets: [CommandSnippet]
    let onDone: () -> Void
    @State private var name = ""
    @State private var keyword = ""
    @State private var text = ""

    var body: some View {
        EditorSheet(
            title: L("Snippets"),
            message: L("Find a snippet by its name or keyword, and Return types it where the cursor is. {date}, {time} and {clipboard} are filled in.")
        ) {
            ForEach(snippets) { snippet in
                HStack {
                    Text(snippet.keyword).monospaced().frame(width: 60, alignment: .leading)
                    VStack(alignment: .leading) {
                        Text(snippet.name)
                        Text(snippet.text).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer()
                    Button(L("Remove")) { snippets.removeAll { $0.id == snippet.id } }
                }
            }
        } adder: {
            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    TextField(L("Name"), text: $name)
                    TextField(L("Keyword"), text: $keyword).frame(width: 90)
                }
                HStack(spacing: 6) {
                    TextField(L("Text"), text: $text, axis: .vertical).lineLimit(1...4)
                    Button(L("Add"), action: add).disabled(text.isEmpty || (name.isEmpty && keyword.isEmpty))
                }
            }
            .textFieldStyle(.roundedBorder)
        } onDone: { onDone() }
    }

    private func add() {
        snippets.append(CommandSnippet(
            name: name.trimmingCharacters(in: .whitespaces), keyword: keyword.trimmingCharacters(in: .whitespaces), text: text
        ))
        name = ""
        keyword = ""
        text = ""
    }
}

struct AliasesSheet: View {
    @Binding var aliases: [String: String]
    let onDone: () -> Void

    var body: some View {
        EditorSheet(
            title: L("Aliases"),
            message: L("A word that runs a command at once. Add one with ⌘K on a row in the Command Bar.")
        ) {
            ForEach(aliases.keys.sorted(), id: \.self) { alias in
                HStack {
                    Text(alias).monospaced().frame(width: 90, alignment: .leading)
                    Text(Self.describe(aliases[alias] ?? "")).foregroundStyle(.secondary).lineLimit(1)
                    Spacer()
                    Button(L("Remove")) { aliases[alias] = nil }
                }
            }
        } adder: {
            EmptyView()
        } onDone: { onDone() }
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
