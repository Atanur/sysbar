import SwiftUI
import SysbarCore

/// The user's own shortcuts, as `shortcuts list` names them, read off the main thread.
enum ShortcutsList {
    static func load() async -> [String] {
        await Task.detached(priority: .utility) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
            process.arguments = ["list"]
            let output = Pipe()
            process.standardOutput = output
            process.standardError = Pipe()
            do { try process.run() } catch { return [] }
            let data = output.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { return [] }
            let text = String(data: data, encoding: .utf8) ?? ""
            return text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        }.value
    }
}

/// Picks a shortcut from the ones in the Shortcuts app. While the list is loading, or when it is
/// empty (Shortcuts cannot be read), the name can still be typed.
struct ShortcutChoice: View {
    let name: String
    let onChange: (String) -> Void
    @State private var names: [String]?

    var body: some View {
        Group {
            if let names, !names.isEmpty {
                Menu {
                    ForEach(names, id: \.self) { shortcut in
                        Button { onChange(shortcut) } label: {
                            if shortcut == name { Label(shortcut, systemImage: "checkmark") } else { Text(shortcut) }
                        }
                    }
                } label: {
                    Text(name.isEmpty ? L("Choose a shortcut") : name)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .accessibilityLabel(L("Shortcut name"))
            } else {
                ShortcutNameField(name: name, onCommit: onChange)
                    .accessibilityLabel(L("Shortcut name"))
            }
        }
        .task { names = await ShortcutsList.load() }
    }
}

/// The commands a profile runs: one per line, shown as written so it is clear what will run. It
/// only commits when editing ends, so half-typed lines are never what a profile runs.
struct ProfileScriptsEditor: View {
    let lines: [String]
    let onChange: ([String]) -> Void
    let onRemove: () -> Void
    @State private var draft: String
    @FocusState private var focused: Bool

    init(lines: [String], onChange: @escaping ([String]) -> Void, onRemove: @escaping () -> Void) {
        self.lines = lines
        self.onChange = onChange
        self.onRemove = onRemove
        _draft = State(initialValue: lines.joined(separator: "\n"))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SettingsRow(
                title: L("Run scripts"),
                subtitle: L("Runs each line with zsh, as you, in order, when the profile turns on. Not undone.")
            ) {
                Button(action: onRemove) { Image(systemName: "minus.circle") }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                    .help(L("Remove %@", L("Run scripts")))
                    .accessibilityLabel(L("Remove %@", L("Run scripts")))
            }
            TextEditor(text: $draft)
                .font(.system(.body, design: .monospaced))
                .frame(minHeight: 70, maxHeight: 140)
                .scrollContentBackground(.hidden)
                .padding(6)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.primary.opacity(0.06)))
                .focused($focused)
                .padding(.horizontal, 12)
                .padding(.bottom, 10)
                .accessibilityLabel(L("Commands to run, one per line"))
                .onChange(of: focused) { _, isFocused in
                    if !isFocused { commit() }
                }
                .onChange(of: lines) { _, new in
                    if !focused { draft = new.joined(separator: "\n") }
                }
                .onDisappear(perform: commit)
        }
    }

    private func commit() {
        var next = draft.split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
        while next.last == "" { next.removeLast() }
        guard next != lines else { return }
        onChange(next)
    }
}
