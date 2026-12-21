import Foundation

/// How the process list is ordered: highest CPU first, or highest resident memory first.
public enum ProcessSort: String, CaseIterable, Sendable {
    case cpu, memory
}

/// What the process list orders its rows by.
public protocol ProcessMeasured {
    var cpu: Double { get }
    var memory: UInt64 { get }
    var name: String { get }
    var pid: Int32 { get }
}

extension Sequence where Element: ProcessMeasured {
    /// Highest first by `sort`, breaking ties by the other measure, then by name and pid so the
    /// order never jumps between reads.
    public func sorted(by sort: ProcessSort) -> [Element] {
        sorted { left, right in
            switch sort {
            case .cpu:
                if left.cpu != right.cpu { return left.cpu > right.cpu }
                if left.memory != right.memory { return left.memory > right.memory }
            case .memory:
                if left.memory != right.memory { return left.memory > right.memory }
                if left.cpu != right.cpu { return left.cpu > right.cpu }
            }
            if left.name != right.name {
                return left.name.localizedStandardCompare(right.name) == .orderedAscending
            }
            return left.pid < right.pid
        }
    }
}

extension RunningProcess: ProcessMeasured {
    public static func sorted(_ processes: [RunningProcess], by sort: ProcessSort) -> [RunningProcess] {
        processes.sorted(by: sort)
    }
}

/// The processes macOS itself depends on. Quitting them can log the user out or worse, so they
/// always take a confirmation even when the user holds the force key.
public enum ProcessPolicy {
    public static let systemProcessNames = ["launchd", "WindowServer", "loginwindow"]
    private static let systemNames = Set(systemProcessNames.map(CommandMatch.folded))

    public static func isSystemProcess(_ name: String) -> Bool {
        systemNames.contains(CommandMatch.folded(name))
    }

    /// Ordinary termination asks twice; a forced one asks once unless it is a system process,
    /// which always asks.
    public static func requiresConfirmation(name: String, force: Bool = false) -> Bool {
        isSystemProcess(name) || !force
    }

    public static func requiresConfirmation(names: [String], force: Bool = false) -> Bool {
        !force || names.contains(where: isSystemProcess)
    }

    /// For one row that signals all of `members`: more than one process always asks, even forced.
    public static func requiresConfirmation(members: [String], force: Bool = false) -> Bool {
        members.count > 1 || requiresConfirmation(names: members, force: force)
    }
}

/// What happened to a process we asked to quit. Only an exit counts as done: a process still
/// running after the wait is a failed kill, not a success.
public enum KillOutcome: Equatable, Sendable {
    case exited
    case stillRunning
    case refused

    public var succeeded: Bool { self == .exited }
    public var failed: Bool { !succeeded }

    public static func resolve(signalSent: Bool, stillRunning: Bool) -> KillOutcome {
        guard signalSent else { return .refused }
        return stillRunning ? .stillRunning : .exited
    }
}

/// A label for a port, kept in Settings and shown in the port list.
public struct NamedPort: Codable, Equatable, Identifiable, Sendable {
    public var port: Int
    public var name: String

    public var id: Int { port }

    public init(port: Int, name: String) {
        self.port = port
        self.name = name
    }

    public static func validPort(_ port: Int) -> Bool {
        (1...65_535).contains(port)
    }

    public static func label(for port: Int, in ports: [NamedPort]) -> String? {
        let label = ports.first { $0.port == port }?.name.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return label.isEmpty ? nil : label
    }

    /// Puts `name` on `port`, removing the label instead when the name is blank, and keeping the
    /// list ordered by port number.
    public static func setting(_ name: String, for port: Int, in ports: [NamedPort]) -> [NamedPort] {
        guard validPort(port) else { return ports }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        var result = ports.filter { $0.port != port }
        if !trimmed.isEmpty { result.append(NamedPort(port: port, name: trimmed)) }
        return result.sorted { $0.port < $1.port }
    }

    /// Drops invalid ports, blank labels and repeated ports, keeping the first label for each port.
    public static func normalized(_ ports: [NamedPort]) -> [NamedPort] {
        var seen = Set<Int>()
        var result: [NamedPort] = []
        for entry in ports.sorted(by: { $0.port < $1.port }) where validPort(entry.port) {
            let name = entry.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, !seen.contains(entry.port) else { continue }
            seen.insert(entry.port)
            result.append(NamedPort(port: entry.port, name: name))
        }
        return result
    }
}

/// "kill port 3000", "port kill 3000" or "port 3000 kill": the port whose listener should be quit.
public enum CommandPortKill {
    public static func parse(_ text: String) -> Int? {
        let words = CommandMatch.folded(text)
            .split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "\n" })
            .map(String.init)
        let number: String?
        switch words.count {
        case 2 where words[0] == "killport":
            number = words[1]
        case 3 where words[0] == "kill" && words[1] == "port":
            number = words[2]
        case 3 where words[0] == "port" && words[1] == "kill":
            number = words[2]
        case 3 where words[0] == "port" && words[2] == "kill":
            number = words[1]
        default:
            number = nil
        }
        guard let number, let port = Int(number), (1...65_535).contains(port) else { return nil }
        return port
    }
}
