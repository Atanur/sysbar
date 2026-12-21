import Foundation

/// Members that share a key, such as the processes of one app. The panel and the process list both
/// group through this.
public struct ProcessGroup<Key: Hashable & Sendable, Member: Sendable>: Sendable {
    public let key: Key
    public let members: [Member]

    public func total<Value: AdditiveArithmetic>(_ value: (Member) -> Value) -> Value {
        members.reduce(.zero) { $0 + value($1) }
    }
}

extension AppGrouping {
    /// One group for each key, in no particular order. Members keep the order they came in.
    public static func groups<Key: Hashable & Sendable, Member: Sendable>(
        _ members: [Member], by key: (Member) -> Key
    ) -> [ProcessGroup<Key, Member>] {
        Dictionary(grouping: members, by: key).map { ProcessGroup(key: $0.key, members: $0.value) }
    }
}

/// Whether the process list shows one row for each app or one for each process.
public enum ProcessGroupingMode: String, CaseIterable, Sendable {
    case apps, processes
}

/// One row of the process list: an app with all of its processes, or a single process.
public struct ProcessEntry: Equatable, Sendable, ProcessMeasured {
    /// The bundle path for an app, otherwise the process id.
    public let id: String
    public let name: String
    public let appPath: String?
    /// The bundle path for an app, otherwise the executable's path.
    public let path: String
    /// True when the row stands for a whole app bundle.
    public let isAppGroup: Bool
    /// Never empty, in process id order.
    public let members: [RunningProcess]
    public let cpu: Double
    public let memory: UInt64

    public var pid: Int32 { members.first?.pid ?? 0 }
    public var pids: [Int32] { members.map(\.pid) }
    public var memberNames: [String] { members.map(\.name) }
    public var isSystem: Bool { memberNames.contains(where: ProcessPolicy.isSystemProcess) }

    private init(single process: RunningProcess) {
        id = "\(process.pid)"
        name = process.name
        appPath = process.applicationPath
        path = process.path
        isAppGroup = false
        members = [process]
        cpu = process.cpu
        memory = process.memory
    }

    private init(bundle: String, group: ProcessGroup<String, RunningProcess>) {
        id = bundle
        name = AppGrouping.name(forExecutablePath: bundle, fallback: bundle)
        appPath = bundle
        path = bundle
        isAppGroup = true
        members = group.members.sorted { $0.pid < $1.pid }
        cpu = group.total(\.cpu)
        memory = group.total(\.memory)
    }

    /// The rows for `processes`, unsorted. In the apps view processes are grouped by bundle path, so
    /// two apps with one name stay apart, and those outside a bundle keep a row each.
    ///
    /// A bundle inside a framework is an interpreter's (Homebrew's Python.app), not an app: unrelated
    /// scripts share it, so they keep a row each too.
    public static func list(_ processes: [RunningProcess], view: ProcessGroupingMode) -> [ProcessEntry] {
        guard view == .apps else { return processes.map { ProcessEntry(single: $0) } }
        let isApp = { (process: RunningProcess) in
            process.applicationPath.map { !$0.contains(".framework/") } ?? false
        }
        let singles = processes.filter { !isApp($0) }.map { ProcessEntry(single: $0) }
        let bundled = processes.filter(isApp)
        let apps = AppGrouping.groups(bundled) { $0.applicationPath ?? $0.path }
            .map { ProcessEntry(bundle: $0.key, group: $0) }
        return apps + singles
    }
}
