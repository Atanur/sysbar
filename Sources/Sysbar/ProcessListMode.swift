import AppKit
import os
import SwiftUI
import SysbarCore

/// The processes, or the ports being listened on, with a search: Return asks to quit the chosen one and
/// quits it on a second Return; ⌘Return forces it. Only the user's own processes can be quit.
@MainActor
final class ProcessListMode: CommandMode {
    enum Kind { case processes, ports }

    struct Row: Identifiable, Equatable {
        let id: String
        let pid: Int32
        let title: String
        let detail: String
    }

    let kind: Kind
    @Published var filter: String { didSet { if filter != oldValue { selection = 0; confirming = nil } } }
    @Published private(set) var rows: [Row] = []
    @Published var selection = 0 { didSet { if selection != oldValue { confirming = nil } } }
    @Published private(set) var confirming: String?
    @Published private(set) var loading = true

    private static let log = Logger(subsystem: "com.atanur.sysbar", category: "command-bar")

    init(kind: Kind, filter: String = "") {
        self.kind = kind
        self.filter = filter
        super.init(
            title: kind == .processes ? L("Quit a Process") : L("Listening Ports"),
            symbol: kind == .processes ? "xmark.octagon" : "network"
        )
    }

    override var height: CGFloat { 44 + 8 * 34 }
    override var keyHint: String { L("Return quits after you press it again. ⌘Return forces it to quit.") }

    var shown: [Row] {
        let typed = filter.trimmingCharacters(in: .whitespaces)
        guard !typed.isEmpty else { return rows }
        return rows.filter { CommandMatch.score(typed, title: $0.title, keywords: [$0.detail]) != nil }
    }

    override func start() {
        let kind = kind
        Task { [weak self] in
            let found = await Self.load(kind)
            guard let self else { return }
            self.rows = found
            self.loading = false
        }
    }

    override func handle(_ event: NSEvent) -> Bool {
        let list = shown
        switch event.keyCode {
        case 125: selection = min(selection + 1, max(list.count - 1, 0))
        case 126: selection = max(selection - 1, 0)
        case 36, 76:
            guard list.indices.contains(selection) else {
                NSSound.beep()
                return true
            }
            let row = list[selection]
            let force = Self.chord(event) == .command
            if !force, confirming != row.id {
                confirming = row.id
                return true
            }
            quit(row, force: force)
        default: return false
        }
        return true
    }

    private func quit(_ row: Row, force: Bool) {
        if kill(row.pid, force ? SIGKILL : SIGTERM) != 0 {
            Self.log.error("Could not quit \(row.pid): \(String(cString: strerror(errno)), privacy: .public)")
            NSSound.beep()
            return
        }
        confirming = nil
        rows.removeAll { $0.pid == row.pid }
        selection = min(selection, max(shown.count - 1, 0))
    }

    private nonisolated static func load(_ kind: Kind) async -> [Row] {
        switch kind {
        case .processes:
            // -x: this user's processes, which are the ones that can be quit.
            let output = run("/bin/ps", ["-xo", "pid=,pcpu=,rss=,comm="])
            let own = getpid()
            return RunningProcess.parse(ps: output)
                .filter { $0.pid != own }
                .sorted { $0.cpu != $1.cpu ? $0.cpu > $1.cpu : $0.memory > $1.memory }
                .map { process in
                    Row(
                        id: "\(process.pid)", pid: process.pid, title: process.name,
                        detail: "\(process.pid) · \(Format.decimal(process.cpu, digits: 1))% · \(Format.memory(process.memory))"
                    )
                }
        case .ports:
            let output = run("/usr/sbin/lsof", ["-nP", "-iTCP", "-sTCP:LISTEN", "-Fpcn"])
            return ListeningPort.parse(lsof: output).map { port in
                Row(id: "\(port.pid):\(port.port)", pid: port.pid, title: ":\(port.port)", detail: "\(port.command) · \(port.pid)")
            }
        }
    }

    private nonisolated static func run(_ tool: String, _ arguments: [String]) -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            log.error("Could not run \(tool, privacy: .public): \(error.localizedDescription, privacy: .public)")
            return ""
        }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(data: data, encoding: .utf8) ?? ""
    }

    override func makeView() -> AnyView { AnyView(ProcessListView(mode: self)) }
}

private struct ProcessListView: View {
    @ObservedObject var mode: ProcessListMode
    @FocusState private var focused: Bool

    var body: some View {
        let rows = mode.shown
        VStack(spacing: 0) {
            TextField(mode.kind == .processes ? L("Filter processes") : L("Filter ports"), text: $mode.filter)
                .textFieldStyle(.roundedBorder)
                .focused($focused)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            if rows.isEmpty {
                Text(mode.loading ? L("Loading…") : L("No matches"))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                                line(row, selected: index == mode.selection).id(row.id)
                            }
                        }
                        .padding(.horizontal, 6)
                    }
                    .scrollIndicators(.never)
                    .onChange(of: mode.selection) { _, selection in
                        if rows.indices.contains(selection) { proxy.scrollTo(rows[selection].id) }
                    }
                }
            }
        }
        .onAppear { focused = true }
    }

    private func line(_ row: ProcessListMode.Row, selected: Bool) -> some View {
        HStack {
            Text(row.title).lineLimit(1)
            Spacer()
            Text(mode.confirming == row.id ? L("Press Return again to quit") : row.detail)
                .font(.caption)
                .foregroundStyle(mode.confirming == row.id ? Color.orange : .secondary)
                .monospacedDigit()
        }
        .padding(.horizontal, 10)
        .frame(height: 32)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(selected ? Color.white.opacity(0.16) : .clear))
    }
}
