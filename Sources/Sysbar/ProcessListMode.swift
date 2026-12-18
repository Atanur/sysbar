import AppKit
import os
import SwiftUI
import SysbarCore

/// The processes, or the ports being listened on, with a search. Processes can be sorted by CPU or
/// memory, quit with SIGTERM or force quit, killed all at once by name, restarted, copied or shown
/// in Finder. Ports can be quit, have their parent quit, show and copy their info, and be named.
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
        /// Where a listening process runs from, with the home folder shown as `~`.
        var directory: String?
    }

    enum Action: String {
        case quit, forceKill, killAll, restart, killParent, forceKillParent
        case copyPath, showInFinder, showInfo, copyInfo, namePort, sort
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

    struct Info: Equatable {
        let title: String
        let body: String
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
            resortRows()
        }
    }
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
    @Published private(set) var info: Info?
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
        super.init(
            title: kind == .processes ? L("Quit a Process") : L("Listening Ports"),
            symbol: kind == .processes ? "xmark.octagon" : "network"
        )
    }

    override var height: CGFloat { 44 + 8 * 34 }

    override var keyHint: String {
        if info != nil { return L("Escape closes the details.") }
        if namingPort != nil { return L("Return saves the name. Escape cancels.") }
        switch kind {
        case .processes:
            return L("↩ Quit · ⌘↩ Force Kill · ⌘K Kill All · ⌘R Restart · ⌘C Copy Path · ⌘F Show in Finder · ⌘S Sort")
        case .ports:
            return L("↩ Quit · ⌘↩ Force Kill · ⌘P Kill Parent · ⌥⌘P Force Parent · ⌘I Show Info · ⌘C Copy Info · ⌘N Name Port")
        }
    }

    var shown: [Row] {
        let typed = filter.trimmingCharacters(in: .whitespaces)
        guard !typed.isEmpty else { return rows }
        return rows.filter {
            CommandMatch.score(typed, title: $0.title, keywords: [$0.detail, $0.processName, $0.path, $0.parentName ?? "", $0.directory ?? ""]) != nil
        }
    }

    override func start() {
        loading = true
        reload(reset: true)
    }

    private func reload(reset: Bool = false) {
        let kind = kind
        let named = preferences.commandBarNamedPorts
        let sort = preferences.commandBarProcessSort
        Task { [weak self] in
            let found = await Self.load(kind, named: named, sort: sort)
            guard let self else { return }
            self.rows = found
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
        if info != nil {
            info = nil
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
        if let info {
            let chord = Self.chord(event)
            if Self.isReturn(event) {
                self.info = nil
                return true
            }
            if event.keyCode == 8, chord == .command {
                copy(info.body, notice: L("Copied port info."))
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
            perform(.killAll, row: list[selection], force: false)
        case 15 where chord == .command: // ⌘R
            guard kind == .processes, list.indices.contains(selection) else { return true }
            perform(.restart, row: list[selection], force: false)
        case 8 where chord == .command: // ⌘C
            guard list.indices.contains(selection) else { return true }
            let row = list[selection]
            perform(kind == .processes ? .copyPath : .copyInfo, row: row, force: false)
        case 3 where chord == .command: // ⌘F
            guard kind == .processes, list.indices.contains(selection) else { return true }
            perform(.showInFinder, row: list[selection], force: false)
        case 1 where chord == .command: // ⌘S
            guard kind == .processes else { return true }
            toggleSort()
        case 34 where chord == .command: // ⌘I
            guard kind == .ports, list.indices.contains(selection) else { return true }
            perform(.showInfo, row: list[selection], force: false)
        case 35: // ⌘P / ⌥⌘P
            guard kind == .ports, list.indices.contains(selection) else { return true }
            if chord == .command {
                perform(.killParent, row: list[selection], force: false)
            } else if chord == [.command, .option] {
                perform(.forceKillParent, row: list[selection], force: true)
            } else {
                return false
            }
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
                confirming = Confirmation(
                    rowID: row.id, action: action,
                    prompt: action == .quit ? L("Press Return again to quit") : L("Press Return again to confirm")
                )
                return
            }
        }
        confirming = nil
        execute(action, row: row, force: force)
    }

    private func confirmationRequired(_ action: Action, row: Row, force: Bool) -> Bool {
        switch action {
        case .quit, .forceKill, .restart:
            return ProcessPolicy.requiresConfirmation(name: row.processName, force: force)
        case .killAll:
            let names = rows.filter { $0.processName == row.processName }.map(\.processName)
            return ProcessPolicy.requiresConfirmation(names: names.isEmpty ? [row.processName] : names, force: force)
        case .killParent, .forceKillParent:
            return ProcessPolicy.requiresConfirmation(name: row.parentName ?? "", force: force)
        default:
            return false
        }
    }

    private func execute(_ action: Action, row: Row, force: Bool) {
        switch action {
        case .quit:
            quitSingle(row, signal: SIGTERM, force: false)
        case .forceKill:
            quitSingle(row, signal: SIGKILL, force: true)
        case .killAll:
            quitAll(row)
        case .restart:
            restart(row)
        case .killParent:
            quitParent(row, signal: SIGTERM, force: false)
        case .forceKillParent:
            quitParent(row, signal: SIGKILL, force: true)
        case .copyPath:
            copy(row.path, notice: L("Copied path."))
        case .showInFinder:
            reveal(row)
        case .showInfo:
            showInfo(row)
        case .copyInfo:
            copy(infoText(for: row), notice: L("Copied port info."))
        case .namePort:
            beginNaming(row)
        case .sort:
            toggleSort()
        }
    }

    private func quitSingle(_ row: Row, signal: Int32, force: Bool) {
        busy = true
        notice = .info(L("Waiting for %@ to exit…", row.title))
        let result = Self.signal([row.pid], signal)
        if let code = result.failed[row.pid] {
            busy = false
            Self.log.error("Could not signal \(row.pid): \(String(cString: strerror(code)), privacy: .public)")
            notice = .failure(L("Could not quit %1$@: %2$@", row.title, String(cString: strerror(code))))
            NSSound.beep()
            return
        }
        Task { [weak self] in
            let survivors = await Self.waitForExit([row.pid])
            guard let self else { return }
            self.busy = false
            if survivors.isEmpty {
                self.survived.remove(row.pid)
                self.removeRows { $0.pid == row.pid }
                self.notice = .success(L("Quit %@.", row.title))
            } else {
                self.survived.insert(row.pid)
                self.notice = .failure(
                    force ? L("Could not force quit %@: the process is still running.", row.title)
                        : L("Could not quit %@: the process is still running.", row.title)
                )
                NSSound.beep()
            }
        }
    }

    private func quitAll(_ row: Row) {
        let targets = rows.filter { $0.processName == row.processName }
        let pids = targets.map(\.pid)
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
            if !exited.isEmpty {
                self.removeRows { exited.contains($0.pid) }
            }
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
        let result = Self.signal([row.pid], SIGTERM)
        if let code = result.failed[row.pid] {
            busy = false
            Self.log.error("Could not signal \(row.pid): \(String(cString: strerror(code)), privacy: .public)")
            notice = .failure(L("Could not restart %@.", row.title))
            NSSound.beep()
            return
        }
        Task { [weak self] in
            let survivors = await Self.waitForExit([row.pid])
            guard let self else { return }
            self.busy = false
            guard survivors.isEmpty else {
                self.survived.insert(row.pid)
                self.notice = .failure(L("Could not restart %@: the process is still running.", row.title))
                NSSound.beep()
                return
            }
            self.survived.remove(row.pid)
            self.removeRows { $0.pid == row.pid }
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

    private func showInfo(_ row: Row) {
        let title = row.port.map { port in
            if let label = NamedPort.label(for: port, in: preferences.commandBarNamedPorts) {
                return "\(label) · :\(port)"
            }
            return ":\(port)"
        } ?? row.title
        info = Info(title: title, body: infoText(for: row))
    }

    private func infoText(for row: Row) -> String {
        var lines: [String] = []
        if let port = row.port {
            lines.append("\(L("Port")): \(port)")
            if let label = NamedPort.label(for: port, in: preferences.commandBarNamedPorts) {
                lines.append("\(L("Name")): \(label)")
            }
            lines.append("\(L("Command")): \(row.processName)")
            lines.append("PID: \(row.pid)")
            if let parentPID = row.parentPID {
                if let parentName = row.parentName {
                    lines.append("\(L("Parent")): \(parentName) (\(parentPID))")
                } else {
                    lines.append("\(L("Parent")): \(parentPID)")
                }
            }
            if !row.path.isEmpty { lines.append("\(L("Path")): \(row.path)") }
        } else {
            lines.append("\(L("Command")): \(row.title)")
            lines.append("PID: \(row.pid)")
            lines.append("\(L("CPU")): \(Format.decimal(row.cpu, digits: 1))%")
            lines.append("\(L("Memory")): \(Format.memory(row.memory))")
            lines.append("\(L("Path")): \(row.path)")
        }
        return lines.joined(separator: "\n")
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

    private func resortRows() {
        guard kind == .processes else { return }
        let key = sort
        rows = rows.sorted { left, right in
            switch key {
            case .cpu:
                if left.cpu != right.cpu { return left.cpu > right.cpu }
                if left.memory != right.memory { return left.memory > right.memory }
            case .memory:
                if left.memory != right.memory { return left.memory > right.memory }
                if left.cpu != right.cpu { return left.cpu > right.cpu }
            }
            if left.title != right.title {
                return left.title.localizedStandardCompare(right.title) == .orderedAscending
            }
            return left.pid < right.pid
        }
    }

    private func removeRows(where matches: (Row) -> Bool) {
        rows.removeAll(where: matches)
        confirming = nil
        selection = min(selection, max(shown.count - 1, 0))
    }

    // MARK: Loading and signals

    private nonisolated static func load(_ kind: Kind, named: [NamedPort], sort: ProcessSort) async -> [Row] {
        switch kind {
        case .processes:
            let output = run("/bin/ps", ["-axo", "pid=,ppid=,pcpu=,rss=,comm="])
            let own = getpid()
            return RunningProcess.sorted(RunningProcess.parse(ps: output).filter { $0.pid != own }, by: sort)
                .map { process in
                    Row(
                        id: "\(process.pid)", pid: process.pid, title: process.name,
                        detail: "\(process.pid) · \(Format.decimal(process.cpu, digits: 1))% · \(Format.memory(process.memory))",
                        path: process.path, appPath: process.applicationPath,
                        parentPID: process.parentPID > 0 ? process.parentPID : nil, parentName: nil,
                        processName: process.name, port: nil, cpu: process.cpu, memory: process.memory,
                        isSystem: ProcessPolicy.isSystemProcess(process.name)
                    )
                }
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
                    directory: directories[port.pid].map { ListeningPort.display(directory: $0, home: home) }
                )
            }
            let order = PortTree.order(directories: rows.map(\.directory), ports: rows.map { $0.port ?? 0 })
            return order.map { rows[$0] }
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
            if let info = mode.info {
                infoView(info)
            } else if let port = mode.namingPort {
                nameView(port)
            } else {
                listView
            }
        }
        .onAppear { focus = .filter }
        .onChange(of: mode.namingPort) { _, port in
            focus = port == nil ? .filter : .name
        }
        .onChange(of: mode.info != nil) { _, shown in
            if !shown { focus = .filter }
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
                    if mode.survived.contains(row.pid) {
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
                    Text("\(row.pid)")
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
                        badge("↑ \(parentName)")
                    } else if let parentPID = row.parentPID {
                        badge("↑ \(parentPID)")
                    }
                }
            }
        }
        .padding(.horizontal, 10)
        .frame(height: mode.kind == .ports ? 26 : 32)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(selected ? Color.white.opacity(0.16) : .clear))
    }

    private func badge(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color.white.opacity(0.1)))
    }

    private func infoView(_ info: ProcessListMode.Info) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(info.title).font(.system(size: 15, weight: .semibold))
            ScrollView {
                Text(info.body)
                    .font(.system(size: 12).monospaced())
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.06)))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.white.opacity(0.08)))
        }
        .padding(16)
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
