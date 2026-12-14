import Foundation

/// Reads Codex's limits from the session files it keeps (`~/.codex/sessions/YYYY/MM/DD/rollout-*.jsonl`).
/// Each line is `{timestamp, type, payload}`; a `token_count` event in an `event_msg` line carries
/// `rate_limits`, with a `primary` and a `secondary` window of `used_percent`, `window_minutes` and
/// `resets_at` (seconds since 1970), as codex-rs defines them. Only the end of the newest file is read,
/// and only these fields of it.
public enum CodexRateLimits {
    /// The limits of the newest `token_count` event that has any, for each named limit.
    public static func windows(inTail text: String, now: Date) -> [LimitWindow] {
        var seen = Set<String>()
        var latest: [(id: String, windows: [LimitWindow])] = []
        for line in text.split(whereSeparator: \.isNewline).reversed() where line.contains("rate_limits") {
            guard let data = line.data(using: .utf8),
                  let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                  object["type"] as? String == "event_msg",
                  let payload = object["payload"] as? [String: Any],
                  payload["type"] as? String == "token_count",
                  let limits = payload["rate_limits"] as? [String: Any] else { continue }
            let id = (limits["limit_id"] as? String) ?? "codex"
            guard seen.insert(id).inserted else { continue }
            let model = id == "codex" ? nil : ((limits["limit_name"] as? String) ?? id)
            let found = ["primary", "secondary"].compactMap { window(limits[$0], model: model) }
            if !found.isEmpty { latest.append((id, found)) }
        }
        // The plain limit first, then the named ones, each as it was written.
        return latest.sorted { ($0.id == "codex" ? 0 : 1) < ($1.id == "codex" ? 0 : 1) }.flatMap(\.windows)
    }

    private static func window(_ value: Any?, model: String?) -> LimitWindow? {
        guard let value = value as? [String: Any], let percent = (value["used_percent"] as? NSNumber)?.doubleValue else { return nil }
        let minutes = (value["window_minutes"] as? NSNumber)?.intValue
        let resets = (value["resets_at"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) }
        return LimitWindow(kind: kind(forMinutes: minutes), model: model, name: "", used: percent / 100, resetsAt: resets, minutes: minutes)
    }

    /// The type of a window of this length: five hours, a day, a week or a month, give or take a tenth.
    public static func kind(forMinutes minutes: Int?) -> LimitKind {
        guard let minutes else { return .other }
        func near(_ target: Int) -> Bool { abs(minutes - target) * 10 <= target }
        if near(300) { return .fiveHour }
        if near(1440) { return .daily }
        if near(10080) { return .weekly }
        if near(43200) { return .monthly }
        return .other
    }

    // MARK: The files

    /// The newest rollout files, newest first: the dated folders are walked from the latest, so a
    /// folder of old sessions is never listed.
    public static func newestRollouts(in root: URL, limit: Int) -> [URL] {
        let manager = FileManager.default
        func children(_ url: URL) -> [URL] {
            ((try? manager.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)) ?? [])
                .sorted { $0.lastPathComponent > $1.lastPathComponent }
        }
        var found: [URL] = []
        for year in children(root) where Int(year.lastPathComponent) != nil {
            for month in children(year) where Int(month.lastPathComponent) != nil {
                for day in children(month) where Int(day.lastPathComponent) != nil {
                    let files = children(day).filter { $0.lastPathComponent.hasPrefix("rollout-") && $0.pathExtension == "jsonl" }
                    found += files.prefix(limit - found.count)
                    if found.count >= limit { return found }
                }
            }
        }
        return found
    }

    /// The newest rollout files of a folder that holds them directly (Codex moves finished sessions to
    /// `archived_sessions`, without dated folders), newest first.
    public static func newestFlatRollouts(in folder: URL, limit: Int) -> [URL] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files
            .filter { $0.lastPathComponent.hasPrefix("rollout-") && $0.pathExtension == "jsonl" }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
            .prefix(limit)
            .map { $0 }
    }

    /// The last `bytes` of a file, from the start of a whole line.
    public static func tail(of url: URL, bytes: Int) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let size = try? handle.seekToEnd() else { return nil }
        let start = size > UInt64(bytes) ? size - UInt64(bytes) : 0
        do { try handle.seek(toOffset: start) } catch { return nil }
        guard let data = try? handle.readToEnd() else { return nil }
        var text = String(decoding: data, as: UTF8.self)
        // A cut that falls in the middle of a line leaves its end: that is dropped.
        if start > 0, let newline = text.firstIndex(of: "\n") { text = String(text[text.index(after: newline)...]) }
        return text
    }
}
