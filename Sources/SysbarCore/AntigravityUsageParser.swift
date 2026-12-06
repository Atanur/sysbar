import Foundation

/// Reads what Google's Antigravity CLI says about its limits: `agy usage --json`, or on an older version
/// `agy -p "/usage"`, which prints a line for each limit in tab-separated fields:
/// `Gemini Models<TAB>Five Hour Limit Remaining<TAB>100%<TAB>2026-12-06T19:19:39Z`.
///
/// The JSON has the same limits as buckets of groups of models (`command.data.groups[].buckets[]`, each
/// with a `window`, a `remaining_fraction` and a `reset_time`). The limits are of a group of models
/// together, so the group's name is shown beside each.
public enum AntigravityUsageParser {
    public static func windows(from text: String, now: Date) -> [LimitWindow] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("{") else { return ordered(fromLines: trimmed) }
        guard let data = trimmed.data(using: .utf8), let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return []
        }
        let found = ordered(fromGroups: groups(in: object))
        if !found.isEmpty { return found }
        // JSON that does not have the groups may still carry the same lines as text.
        return (object["response"] as? String).map { ordered(fromLines: $0) } ?? []
    }

    /// Whether the text is an older version saying it does not know `agy usage`.
    public static func isUnknownSubcommand(_ text: String) -> Bool {
        text.contains("unexpected argument")
    }

    // MARK: JSON

    private typealias Entry = (group: String, window: LimitWindow)

    private static func groups(in object: [String: Any]) -> [Entry] {
        guard let command = object["command"] as? [String: Any], let data = command["data"] as? [String: Any],
              let groups = data["groups"] as? [[String: Any]] else { return [] }
        return groups.flatMap { group -> [Entry] in
            let name = (group["name"] as? String) ?? ""
            return ((group["buckets"] as? [[String: Any]]) ?? []).compactMap { bucket in
                guard let remaining = (bucket["remaining_fraction"] as? NSNumber)?.doubleValue else { return nil }
                let label = (bucket["name"] as? String) ?? ""
                let kind = kind(window: bucket["window"] as? String, label: label)
                return (name, make(group: name, kind: kind, used: 1 - remaining, reset: bucket["reset_time"] as? String))
            }
        }
    }

    // MARK: Text

    private static func lines(in text: String) -> [Entry] {
        text.split(whereSeparator: \.isNewline).compactMap { line in
            let fields = line.split(separator: "\t", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
            guard fields.count >= 3, let percent = percent(fields[2]) else { return nil }
            let label = fields[1].lowercased()
            // Which way the number counts is in the label; a label that says neither is not guessed at.
            let used: Double
            if label.contains("remaining") || label.contains("left") {
                used = (100 - percent) / 100
            } else if label.contains("used") {
                used = percent / 100
            } else {
                return nil
            }
            let group = fields[0]
            return (group, make(group: group, kind: kind(window: nil, label: fields[1]), used: used, reset: fields.count > 3 ? fields[3] : nil))
        }
    }

    private static func percent(_ text: String) -> Double? {
        let digits = text.hasSuffix("%") ? String(text.dropLast()) : text
        return Double(digits.trimmingCharacters(in: .whitespaces))
    }

    private static func ordered(fromLines text: String) -> [LimitWindow] { ordered(fromGroups: lines(in: text)) }

    // MARK: Shared

    private static func make(group: String, kind: LimitKind, used: Double, reset: String?) -> LimitWindow {
        let used = min(max(used, 0), 1)
        return LimitWindow(
            kind: kind, model: group.isEmpty ? nil : group, name: "", used: used,
            // A limit nobody started is reported with "now plus its length", which moves on every read:
            // there is nothing to count down to until something is used.
            resetsAt: used > 0 ? reset.flatMap(resetDate) : nil
        )
    }

    /// The groups in the order the tool lists them, each with its short window before its long one.
    private static func ordered(fromGroups entries: [Entry]) -> [LimitWindow] {
        var order: [String] = []
        for entry in entries where !order.contains(entry.group) { order.append(entry.group) }
        func rank(_ kind: LimitKind) -> Int {
            switch kind {
            case .fiveHour: 0
            case .daily: 1
            case .weekly: 2
            case .monthly: 3
            case .other: 4
            }
        }
        return entries.enumerated()
            .sorted { lhs, rhs in
                let (a, b) = (order.firstIndex(of: lhs.element.group) ?? 0, order.firstIndex(of: rhs.element.group) ?? 0)
                if a != b { return a < b }
                let (x, y) = (rank(lhs.element.window.kind), rank(rhs.element.window.kind))
                return x != y ? x < y : lhs.offset < rhs.offset
            }
            .map(\.element.window)
    }

    /// The kind of a limit from the window the tool names, or failing that from the label.
    private static func kind(window: String?, label: String) -> LimitKind {
        switch window?.lowercased() {
        case "5h", "5-hour", "5 hour", "five hour", "five_hour", "rolling": return .fiveHour
        case "daily", "day", "1d", "24h": return .daily
        case "weekly", "week", "7d": return .weekly
        case "monthly", "month", "30d": return .monthly
        default: break
        }
        return ClaudeUsageParser.kind(of: label)
    }

    /// An ISO 8601 time; nil for none, or for one in 1970, which stands for "no time".
    private static func resetDate(_ text: String) -> Date? {
        let plain = ISO8601DateFormatter()
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        guard let date = plain.date(from: text) ?? fractional.date(from: text) else { return nil }
        return date.timeIntervalSince1970 < 86400 * 365 ? nil : date
    }
}
