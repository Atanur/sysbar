import AppKit
import os
import SwiftUI
import SysbarCore

/// The processes, or the ports being listened on, with a search. Processes are shown one row for
/// each app or one for each process, can be sorted by CPU or memory, quit with SIGTERM or force quit, killed all at once by name, restarted, copied or shown
/// in Finder. Ports can be quit, have their parent quit, and be named.
@MainActor
final class ProcessListMode: CommandMode {
    enum Kind { case processes, ports }

    struct Row: Identifiable, Equatable {
        let id: String
        let pid: Int32
        let title: String
        let detail: String
        let path: String
        let appPath: String?
        let parentPID: Int32?
        let parentName: String?
        let processName: String
        let port: Int?
        let cpu: Double
        let memory: UInt64
        let isSystem: Bool
        /// The processes a quit on this row signals, and their names.
        let pids: [Int32]
        let memberNames: [String]
        /// True when the row stands for a whole app.
        var isAppGroup = false
        /// Where a listening process runs from, with the home folder shown as `~`.
        var directory: String?
    }

    enum Action: String {
        case quit, forceKill, killAll, restart, killParent
        case copyPath, showInFinder, namePort, sort
    }

    struct Confirmation: Equatable {
        let rowID: String
        let action: Action
        let prompt: String
    }

    enum Notice: Equatable {
        case info(String)
        case success(String)
        case failure(String)

        var text: String {
            switch self {
            case .info(let text), .success(let text), .failure(let text): text
            }
        }

        var isFailure: Bool {
            if case .failure = self { return true }
            return false
        }
    }

    let kind: Kind
    private let preferences: Preferences
    private var pendingKillPort: Int?
    @Published var filter: String {
        didSet {
            if filter != oldValue {
                selection = 0
                confirming = nil
            }
        }
    }
    @Published var sort: ProcessSort {
        didSet {
            guard sort != oldValue else { return }
            preferences.commandBarProcessSort = sort
            rebuildRows()
        }
    }
    @Published var grouping: ProcessGroupingMode {
        didSet {
            guard grouping != oldValue else { return }
            preferences.commandBarProcessView = grouping
            selection = 0
            confirming = nil
            rebuildRows()
        }
    }
    /// Every process read, which the rows are built from. Empty for the port list.
    private var processes: [RunningProcess] = []
    @Published private(set) var rows: [Row] = []
    @Published var selection = 0 {
        didSet { if selection != oldValue { confirming = nil } }
    }
    @Published private(set) var confirming: Confirmation?
    @Published private(set) var loading = true
    @Published private(set) var busy = false
    @Published private(set) var notice: Notice?
    @Published private(set) var survived: Set<Int32> = []
    @Published private(set) var survivedParents: Set<Int32> = []
    @Published private(set) var namingPort: Int?
    @Published var portName = ""

    private nonisolated static let log = Logger(subsystem: "com.atanur.sysbar", category: "command-bar")
    /// How long a signal gets before the process is reported as still running.
    nonisolated static let exitWait: TimeInterval = 1.5

    init(kind: Kind, preferences: Preferences, filter: String = "", pendingKillPort: Int? = nil) {
        self.kind = kind
        self.preferences = preferences
        self.filter = filter
        self.pendingKillPort = pendingKillPort
        self.sort = preferences.commandBarProcessSort
        self.grouping = preferences.commandBarProcessView
        super.init(
            title: kind == .processes ? L("Quit a Process") : L("Listening Ports"),
            symbol: kind == .processes ? "xmark.octagon" : "network"
        )
    }

    override var height: CGFloat { 44 + 8 * 34 }

    override var keyHint: String {
        if namingPort != nil { return L("Return saves the name. Escape cancels.") }
        switch kind {
        case .processes:
            return L("↩ Quit · ⌘↩ Force Kill · ⌘K Kill All · ⌘R Restart · ⌘C Copy Path · ⌘F Show in Finder · ⌘S Sort · ⌘G Apps/Processes")
        case .ports:
            return L("↩ Quit · ⌘↩ Force Kill · ⌘P Kill Parent · ⌘N Name Port")
        }
    }

    var shown: [Row] {
        let typed = filter.trimmingCharacters(in: .whitespaces)
        guard !typed.isEmpty else { return rows }
        return rows.filter {
            CommandMatch.score(typed, title: $0.title, keywords: [$0.detail, $0.processName, $0.path, $0.parentName ?? "", $0.directory ?? ""] + $0.memberNames) != nil
        }
    }

    override func start() {
        loading = true
        reload(reset: true)
    }

    private func reload(reset: Bool = false) {
        let kind = kind
        let named = preferences.commandBarNamedPorts
        Task { [weak self] in
            let found = await Self.load(kind, named: named)
            guard let self else { return }
            switch found {
            case .processes(let processes):
                self.processes = processes
                self.rebuildRows()
            case .ports(let rows):
                self.rows = rows
            }
            self.loading = false
            self.selection = min(self.selection, max(self.shown.count - 1, 0))
            if reset, let port = self.pendingKillPort {
                self.pendingKillPort = nil
                self.armPendingKill(port: port)
            }
        }
    }

    /// "kill port 3000" opens the list on that port already waiting for the confirming Return.
    private func armPendingKill(port: Int) {
        guard let index = shown.firstIndex(where: { $0.port == port }) else {
            notice = .failure(L("No process is listening on port %@.", "\(port)"))
            NSSound.beep()
            return
        }
        selection = index
        let row = shown[index]
        // System processes still need the explicit confirmation step of their own.
        if !row.isSystem {
            confirming = Confirmation(rowID: row.id, action: .quit, prompt: L("Press Return again to quit"))
        }
    }

    override func handleEscape() -> Bool {
        if namingPort != nil {
            namingPort = nil
            portName = ""
            return true
        }
        if confirming != nil {
            confirming = nil
            return true
        }
        return false
    }

    override func handle(_ event: NSEvent) -> Bool {
        if namingPort != nil {
            if Self.isReturn(event) {
                savePortName()
                return true
            }
            return false
        }
        let list = shown
        let chord = Self.chord(event)
        switch event.keyCode {
        case 125:
            selection = min(selection + 1, max(list.count - 1, 0))
        case 126:
            selection = max(selection - 1, 0)
        case 36, 76:
            guard list.indices.contains(selection) else {
                NSSound.beep()
                return true
            }
            let row = list[selection]
            if chord == .command {
                perform(.forceKill, row: row, force: true)
            } else if chord.isEmpty {
                perform(.quit, row: row, force: false)
            } else {
                return false
            }
        case 40 where chord == .command: // ⌘K
            guard list.indices.contains(selection) else { return true }
            // An app's row already stands for all of its processes.
            let row = list[selection]
            perform(row.isAppGroup ? .quit : .killAll, row: row, force: false)
        case 15 where chord == .command: // ⌘R
            guard kind == .processes, list.indices.contains(selection) else { return true }
            perform(.restart, row: list[selection], force: false)
        case 8 where chord == .command: // ⌘C
            guard kind == .processes, list.indices.contains(selection) else { return true }
            perform(.copyPath, row: list[selection], force: false)
        case 3 where chord == .command: // ⌘F
            guard kind == .processes, list.indices.contains(selection) else { return true }
            perform(.showInFinder, row: list[selection], force: false)
        case 1 where chord == .command: // ⌘S
            guard kind == .processes else { return true }
            toggleSort()
        case 5 where chord == .command: // ⌘G
            guard kind == .processes else { return true }
            toggleGrouping()
        case 35 where chord == .command: // ⌘P
            guard kind == .ports, list.indices.contains(selection) else { return true }
            perform(.killParent, row: list[selection], force: false)
        case 45 where chord == .command: // ⌘N
            guard kind == .ports, list.indices.contains(selection) else { return true }
            perform(.namePort, row: list[selection], force: false)
        default:
            return false
        }
        return true
    }

    // MARK: Actions

    private func perform(_ action: Action, row: Row, force: Bool) {
        guard !busy else {
            NSSound.beep()
            return
        }
        if action == .sort {
            toggleSort()
            return
        }
        if confirmationRequired(action, row: row, force: force) {
            if confirming?.rowID != row.id || confirming?.action != action {
                confirming = Confirmation(rowID: row.id, action: action, prompt: prompt(for: action, row: row))
                return
            }
        }
        confirming = nil
        execute(action, row: row, force: force)
    }

    private func prompt(for action: Action, row: Row) -> String {
        let count = "\(row.pids.count)"
        if row.pids.count > 1 {
            switch action {
            case .quit: return L("Press Return again to quit %@ processes", count)
            case .forceKill: return L("Press ⌘↩ again to force quit %@ processes", count)
            case .restart: return L("Press ⌘R again to restart %@ processes", count)
            default: break
            }
        }
        return action == .quit ? L("Press Return again to quit") : L("Press Return again to confirm")
    }

    private func confirmationRequired(_ action: Action, row: Row, force: Bool) -> Bool {
        switch action {
        case .quit, .forceKill, .restart:
            return ProcessPolicy.requiresConfirmation(members: row.memberNames, force: force)
        case .killAll:
            let names = namesakes(of: row).map { _ in row.processName }
            return ProcessPolicy.requiresConfirmation(names: names.isEmpty ? [row.processName] : names, force: force)
        case .killParent:
            return ProcessPolicy.requiresConfirmation(name: row.parentName ?? "", force: force)
        default:
            return false
        }
    }

    private func execute(_ action: Action, row: Row, force: Bool) {
        switch action {
        case .quit:
            quitRow(row, signal: SIGTERM, force: false)
        case .forceKill:
            quitRow(row, signal: SIGKILL, force: true)
        case .killAll:
            quitAll(row)
        case .restart:
            restart(row)
        case .killParent:
            quitParent(row, signal: SIGTERM, force: false)
        case .copyPath:
            copy(row.path, notice: L("Copied path."))
        case .showInFinder:
            reveal(row)
        case .namePort:
            beginNaming(row)
        case .sort:
            toggleSort()
        }
    }

    /// Signals every process of the row.
    private func quitRow(_ row: Row, signal: Int32, force: Bool) {
        busy = true
        notice = .info(L("Waiting for %@ to exit…", row.title))
        let result = Self.signal(row.pids, signal)
        if result.succeeded.isEmpty, let failure = result.failed.first {
            busy = false
            let reason = String(cString: strerror(failure.value))
            Self.log.error("Could not signal \(failure.key): \(reason, privacy: .public)")
            notice = .failure(L("Could not quit %1$@: %2$@", row.title, reason))
            NSSound.beep()
            return
        }
        Task { [weak self] in
            let waited = await Self.waitForExit(result.succeeded)
            guard let self else { return }
            self.busy = false
            let survivors = Set(waited).union(result.failed.keys)
            let exited = Set(row.pids).subtracting(survivors)
            self.survived.subtract(exited)
            self.survived.formUnion(survivors)
            self.removeProcesses(exited)
            if survivors.isEmpty {
                self.notice = .success(L("Quit %@.", row.title))
            } else {
                let several = row.pids.count > 1
                let forced = several ? L("Could not force quit %@: some processes are still running.", row.title)
                    : L("Could not force quit %@: the process is still running.", row.title)
                let asked = several ? L("Could not quit %@: some processes are still running.", row.title)
                    : L("Could not quit %@: the process is still running.", row.title)
                self.notice = .failure(force ? forced : asked)
                NSSound.beep()
            }
        }
    }

    /// What Kill All takes: every process, or every port's process, with the row's name.
    private func namesakes(of row: Row) -> [Int32] {
        switch kind {
        case .processes: processes.filter { $0.name == row.processName }.map(\.pid)
        case .ports: rows.filter { $0.processName == row.processName }.map(\.pid)
        }
    }

    private func quitAll(_ row: Row) {
        let pids = namesakes(of: row)
        guard !pids.isEmpty else { return }
        busy = true
        notice = .info(L("Waiting for %@ to exit…", row.processName))
        let result = Self.signal(pids, SIGTERM)
        Task { [weak self] in
            let survivorsSent = await Self.waitForExit(result.succeeded)
            guard let self else { return }
            self.busy = false
            let failed = Set(result.failed.keys)
            let survivors = Set(survivorsSent).union(failed)
            let exited = Set(pids).subtracting(survivors)
            self.removeProcesses(exited)
            self.survived.formUnion(survivors)
            if survivors.isEmpty {
                self.notice = .success(L("Quit all processes named %@.", row.processName))
            } else {
                self.notice = .failure(L("Some processes named %@ are still running.", row.processName))
                NSSound.beep()
            }
        }
    }

    private func quitParent(_ row: Row, signal: Int32, force: Bool) {
        guard let pid = row.parentPID, pid > 1 else {
            notice = .failure(L("No parent process to quit."))
            NSSound.beep()
            return
        }
        let name = row.parentName ?? "PID \(pid)"
        busy = true
        notice = .info(L("Waiting for %@ to exit…", name))
        let result = Self.signal([pid], signal)
        if let code = result.failed[pid] {
            busy = false
            Self.log.error("Could not signal parent \(pid): \(String(cString: strerror(code)), privacy: .public)")
            notice = .failure(L("Could not quit %1$@: %2$@", name, String(cString: strerror(code))))
            NSSound.beep()
            return
        }
        Task { [weak self] in
            let survivors = await Self.waitForExit([pid])
            guard let self else { return }
            self.busy = false
            if survivors.isEmpty {
                self.survivedParents.remove(pid)
                self.notice = .success(L("Quit %@.", name))
                self.reload()
            } else {
                self.survivedParents.insert(pid)
                self.notice = .failure(
                    force ? L("Could not force quit %@: the process is still running.", name)
                        : L("Could not quit %@: the process is still running.", name)
                )
                NSSound.beep()
            }
        }
    }

    private func restart(_ row: Row) {
        guard let appPath = row.appPath else {
            notice = .failure(L("No app bundle to reopen."))
            NSSound.beep()
            return
        }
        busy = true
        notice = .info(L("Waiting for %@ to exit…", row.title))
        let result = Self.signal(row.pids, SIGTERM)
        if result.succeeded.isEmpty, let failure = result.failed.first {
            busy = false
            Self.log.error("Could not signal \(failure.key): \(String(cString: strerror(failure.value)), privacy: .public)")
            notice = .failure(L("Could not restart %@.", row.title))
            NSSound.beep()
            return
        }
        Task { [weak self] in
            let waited = await Self.waitForExit(result.succeeded)
            guard let self else { return }
            self.busy = false
            let survivors = Set(waited).union(result.failed.keys)
            let exited = Set(row.pids).subtracting(survivors)
            self.survived.subtract(exited)
            self.survived.formUnion(survivors)
            self.removeProcesses(exited)
            guard survivors.isEmpty else {
                self.notice = .failure(
                    row.pids.count > 1 ? L("Could not restart %@: some processes are still running.", row.title)
                        : L("Could not restart %@: the process is still running.", row.title)
                )
                NSSound.beep()
                return
            }
            let url = URL(fileURLWithPath: appPath)
            let mode = self
            let title = row.title
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()) { _, error in
                Task { @MainActor in
                    if error != nil {
                        mode.notice = .failure(L("Could not restart %@.", title))
                        NSSound.beep()
                    } else {
                        mode.notice = .success(L("Restarted %@.", title))
                    }
                }
            }
        }
    }

    private func reveal(_ row: Row) {
        let path = row.appPath ?? row.path
        let url = URL(fileURLWithPath: path)
        guard FileManager.default.fileExists(atPath: url.path) else {
            notice = .failure(L("Could not show %@ in Finder.", row.title))
            NSSound.beep()
            return
        }
        close()
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    private func copy(_ text: String, notice message: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        notice = .success(message)
    }

    private func beginNaming(_ row: Row) {
        guard let port = row.port else { return }
        namingPort = port
        portName = preferences.commandBarNamedPorts.first { $0.port == port }?.name ?? ""
        confirming = nil
        notice = nil
    }

    private func savePortName() {
        guard let port = namingPort else { return }
        preferences.commandBarNamedPorts = NamedPort.setting(portName, for: port, in: preferences.commandBarNamedPorts)
        namingPort = nil
        portName = ""
        notice = .success(L("Named port saved."))
        reload()
    }

    private func toggleSort() {
        sort = sort == .cpu ? .memory : .cpu
        notice = .info(L("Sorted by %@.", sort == .cpu ? L("CPU") : L("Memory")))
    }

    private func toggleGrouping() {
        grouping = grouping == .apps ? .processes : .apps
        notice = .info(grouping == .apps ? L("Showing apps.") : L("Showing processes."))
    }

    private func rebuildRows() {
        guard kind == .processes else { return }
        rows = ProcessEntry.list(processes, view: grouping).sorted(by: sort).map(Self.row)
    }

    private nonisolated static func row(_ entry: ProcessEntry) -> Row {
        let process = entry.members.first
        let usage = "\(Format.decimal(entry.cpu, digits: 1))% · \(Format.memory(entry.memory))"
        return Row(
            id: entry.id, pid: entry.pid, title: entry.name,
            detail: entry.isAppGroup ? usage : "\(entry.pid) · \(usage)",
            path: entry.path, appPath: entry.appPath,
            parentPID: process.flatMap { $0.parentPID > 0 ? $0.parentPID : nil }, parentName: nil,
            processName: entry.name, port: nil, cpu: entry.cpu, memory: entry.memory,
            isSystem: entry.isSystem, pids: entry.pids, memberNames: entry.memberNames,
            isAppGroup: entry.isAppGroup
        )
    }

    /// Drops processes that exited, so an app's row adds up what is left of it.
    private func removeProcesses(_ exited: Set<Int32>) {
        guard !exited.isEmpty else { return }
        processes.removeAll { exited.contains($0.pid) }
        if kind == .ports { rows.removeAll { exited.contains($0.pid) } }
        rebuildRows()
        confirming = nil
        selection = min(selection, max(shown.count - 1, 0))
    }

    // MARK: Loading and signals

    private enum Loaded: Sendable {
        case processes([RunningProcess])
        case ports([Row])
    }

    private nonisolated static func load(_ kind: Kind, named: [NamedPort]) async -> Loaded {
        switch kind {
        case .processes:
            let output = run("/bin/ps", ["-axo", "pid=,ppid=,pcpu=,rss=,comm="])
            let own = getpid()
            return .processes(RunningProcess.parse(ps: output).filter { $0.pid != own })
        case .ports:
            let psOutput = run("/bin/ps", ["-axo", "pid=,ppid=,pcpu=,rss=,comm="])
            let processes = RunningProcess.parse(ps: psOutput)
            let byPID = Dictionary(processes.map { ($0.pid, $0) }, uniquingKeysWith: { first, _ in first })
            let output = run("/usr/sbin/lsof", ["-nP", "-iTCP", "-sTCP:LISTEN", "-FpRcn"])
            let listening = ListeningPort.parse(lsof: output)
            let pids = Set(listening.map(\.pid)).sorted().map(String.init).joined(separator: ",")
            let directories = pids.isEmpty ? [:] : ListeningPort.parse(
                lsofDirectories: run("/usr/sbin/lsof", ["-nP", "-a", "-d", "cwd", "-Fpn", "-p", pids])
            )
            let home = NSHomeDirectory()
            let rows = listening.map { port in
                let process = byPID[port.pid]
                let processParent = process?.parentPID ?? 0
                let parentPID = port.parentPID ?? (processParent > 0 ? processParent : nil)
                let parentName = parentPID.flatMap { byPID[$0]?.name }
                let label = NamedPort.label(for: port.port, in: named)
                let title = label.map { "\($0) · \(port.port)" } ?? "\(port.port)"
                return Row(
                    id: "\(port.pid):\(port.port)", pid: port.pid, title: title,
                    detail: "\(port.command) · \(port.pid)", path: process?.path ?? port.command,
                    appPath: process?.applicationPath,
                    parentPID: parentPID, parentName: parentName,
                    processName: port.command, port: port.port,
                    cpu: process?.cpu ?? 0, memory: process?.memory ?? 0,
                    isSystem: ProcessPolicy.isSystemProcess(port.command),
                    pids: [port.pid], memberNames: [port.command],
                    directory: directories[port.pid].map { ListeningPort.display(directory: $0, home: home) }
                )
            }
            let order = PortTree.order(directories: rows.map(\.directory), ports: rows.map { $0.port ?? 0 })
            return .ports(order.map { rows[$0] })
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

    private nonisolated static func signal(_ pids: [Int32], _ signal: Int32) -> (succeeded: [Int32], failed: [Int32: Int32]) {
        var succeeded: [Int32] = []
        var failed: [Int32: Int32] = [:]
        for pid in pids {
            if kill(pid, signal) == 0 {
                succeeded.append(pid)
            } else {
                let code = errno
                // ESRCH means it already exited, which is what we wanted.
                if code == ESRCH {
                    succeeded.append(pid)
                } else {
                    failed[pid] = code
                }
            }
        }
        return (succeeded, failed)
    }

    private nonisolated static func waitForExit(_ pids: [Int32], timeout: TimeInterval = exitWait) async -> [Int32] {
        let deadline = Date().addingTimeInterval(timeout)
        var remaining = pids.filter { isAlive($0) }
        while !remaining.isEmpty && Date() < deadline {
            try? await Task.sleep(nanoseconds: 75_000_000)
            remaining = remaining.filter { isAlive($0) }
        }
        return remaining
    }

    private nonisolated static func isAlive(_ pid: Int32) -> Bool {
        guard pid > 0 else { return false }
        if kill(pid, 0) == 0 { return true }
        return errno == EPERM
    }

    override func makeView() -> AnyView { AnyView(ProcessListView(mode: self)) }
}

private struct ProcessListView: View {
    @ObservedObject var mode: ProcessListMode
    @FocusState private var focus: Field?

    private enum Field { case filter, name }

    var body: some View {
        Group {
            if let port = mode.namingPort {
                nameView(port)
            } else {
                listView
            }
        }
        .onAppear { focus = .filter }
        .onChange(of: mode.namingPort) { _, port in
            focus = port == nil ? .filter : .name
        }
    }

    private var listView: some View {
        let rows = mode.shown
        return VStack(spacing: 0) {
            HStack(spacing: 10) {
                TextField(mode.kind == .processes ? L("Filter processes") : L("Filter ports"), text: $mode.filter)
                    .textFieldStyle(.roundedBorder)
                    .focused($focus, equals: .filter)
                if mode.kind == .processes {
                    Picker(L("View"), selection: $mode.grouping) {
                        Text(L("Apps")).tag(ProcessGroupingMode.apps)
                        Text(L("Processes")).tag(ProcessGroupingMode.processes)
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .controlSize(.small)
                    .fixedSize()
                    Picker(L("Sort"), selection: $mode.sort) {
                        Text(L("CPU")).tag(ProcessSort.cpu)
                        Text(L("Memory")).tag(ProcessSort.memory)
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .controlSize(.small)
                    .fixedSize()
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)

            if let notice = mode.notice {
                HStack(spacing: 6) {
                    if notice.isFailure {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    }
                    Text(notice.text)
                        .font(.caption)
                        .foregroundStyle(notice.isFailure ? Color.orange : .secondary)
                        .lineLimit(2)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 4)
            }

            if rows.isEmpty {
                Text(mode.loading ? L("Loading…") : L("No matches"))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                if mode.kind == .processes { columnsHeader }
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            if mode.kind == .ports {
                                ForEach(Array(PortTree.items(directories: rows.map(\.directory)).enumerated()), id: \.offset) { _, item in
                                    treeLine(item, rows: rows)
                                }
                            } else {
                                ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                                    line(row, selected: index == mode.selection).id(row.id)
                                }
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
    }

    private static let treeIndent: CGFloat = 12

    @ViewBuilder
    private func treeLine(_ item: PortTreeItem, rows: [ProcessListMode.Row]) -> some View {
        let indent = CGFloat(item.depth) * Self.treeIndent
        switch item.kind {
        case .folder(let label):
            HStack(spacing: 6) {
                Image(systemName: "folder").font(.caption).foregroundStyle(.secondary)
                Text(label).font(.caption.weight(.medium)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.head)
                Spacer(minLength: 0)
            }
            .padding(.leading, 10 + indent)
            .padding(.top, 4)
            .frame(height: 22)
        case .port(let index):
            line(rows[index], selected: index == mode.selection)
                .padding(.leading, indent)
                .id(rows[index].id)
        }
    }

    private var columnsHeader: some View {
        HStack(spacing: 10) {
            Spacer()
            Text(L("CPU")).frame(width: 56, alignment: .trailing)
            Text(L("Memory")).frame(width: 52, alignment: .trailing)
            Text("PID").frame(width: 52, alignment: .trailing)
        }
        .font(.caption2)
        .foregroundStyle(.tertiary)
        .padding(.horizontal, 16)
        .padding(.bottom, 2)
    }

    private func line(_ row: ProcessListMode.Row, selected: Bool) -> some View {
        let confirmation = mode.confirming?.rowID == row.id ? mode.confirming : nil
        return HStack(spacing: 10) {
            if mode.kind == .processes {
                Text(row.title).lineLimit(1).help(row.path)
                if row.isAppGroup {
                    Text(row.pids.count == 1 ? L("1 process") : L("%@ processes", "\(row.pids.count)"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                if row.isSystem {
                    Image(systemName: "lock.fill")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .help(L("System process"))
                }
                Spacer(minLength: 8)
                if let confirmation {
                    Text(confirmation.prompt)
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .lineLimit(1)
                } else {
                    if !mode.survived.isDisjoint(with: row.pids) {
                        Text(L("Still running"))
                            .font(.caption)
                            .foregroundStyle(.red)
                            .lineLimit(1)
                    }
                    Text("\(Format.decimal(row.cpu, digits: 1))%")
                        .frame(width: 56, alignment: .trailing)
                        .monospacedDigit()
                    Text(Format.memory(row.memory))
                        .frame(width: 52, alignment: .trailing)
                        .monospacedDigit()
                    Text(row.isAppGroup ? "" : "\(row.pid)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(width: 52, alignment: .trailing)
                        .monospacedDigit()
                }
            } else {
                Text(row.title).lineLimit(1).monospacedDigit()
                Text(row.detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                Spacer(minLength: 8)
                if let confirmation {
                    Text(confirmation.prompt)
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .lineLimit(1)
                } else {
                    if let parentPID = row.parentPID, mode.survivedParents.contains(parentPID) {
                        Text(L("Parent still running"))
                            .font(.caption)
                            .foregroundStyle(.red)
                            .lineLimit(1)
                    } else if let parentName = row.parentName {
                        Text("↑ \(parentName)").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    } else if let parentPID = row.parentPID {
                        Text("↑ \(parentPID)").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
            }
        }
        .padding(.horizontal, 10)
        .frame(height: mode.kind == .ports ? 26 : 32)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(selected ? Color.white.opacity(0.16) : .clear))
    }

    private func nameView(_ port: Int) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L("Name port %@", ":\(port)")).font(.system(size: 15, weight: .semibold))
            TextField(L("Name"), text: $mode.portName)
                .textFieldStyle(.roundedBorder)
                .focused($focus, equals: .name)
            Text(L("Leave it empty to remove the name."))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(16)
    }
}
