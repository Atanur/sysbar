import SwiftUI
import SysbarCore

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
