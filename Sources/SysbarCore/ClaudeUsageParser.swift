import Foundation

/// Reads what `claude -p "/usage"` prints: a line for each limit of the plan, such as
/// `Current session: 70% used · resets Dec 6 at 4:40pm (Europe/Istanbul)`. Which limits there are
/// depends on the plan, so every line of that shape is a limit, whatever its name, and anything else
/// in the text is left alone.
public enum ClaudeUsageParser {
    public static func windows(from text: String, now: Date) -> [LimitWindow] {
        text.split(whereSeparator: \.isNewline).compactMap { window(in: String($0), now: now) }
    }

    // MARK: A line

    private static let line = try! NSRegularExpression(
        pattern: #"^\s*([^:]+?):\s*(\d+(?:\.\d+)?)\s*%\s*used\b(.*)$"#
    )
    private static let resets = try! NSRegularExpression(pattern: #"resets\s+(.+?)\s*$"#)
    private static let brackets = try! NSRegularExpression(pattern: #"\(([^)]*)\)"#)

    private static func window(in text: String, now: Date) -> LimitWindow? {
        guard let match = line.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let name = capture(1, of: match, in: text),
              let percent = capture(2, of: match, in: text).flatMap(Double.init) else { return nil }
        let rest = capture(3, of: match, in: text) ?? ""
        let resetsAt = resets.firstMatch(in: rest, range: NSRange(rest.startIndex..., in: rest))
            .flatMap { capture(1, of: $0, in: rest) }
            .flatMap { resetDate($0, now: now) }
        return LimitWindow(kind: kind(of: name), model: model(in: name), name: name, used: percent / 100, resetsAt: resetsAt)
    }

    private static func capture(_ index: Int, of match: NSTextCheckingResult, in text: String) -> String? {
        Range(match.range(at: index), in: text).map { String(text[$0]) }
    }

    /// The type of limit a name stands for.
    static func kind(of name: String) -> LimitKind {
        let name = name.lowercased()
        if name.contains("session") || name.contains("5-hour") || name.contains("5 hour") || name.contains("five hour") { return .fiveHour }
        if name.contains("week") { return .weekly }
        if name.contains("month") { return .monthly }
        if name.contains("day") || name.contains("daily") { return .daily }
        return .other
    }

    /// The model a limit counts alone: the name in brackets, unless it says all of them.
    private static func model(in name: String) -> String? {
        guard let match = brackets.firstMatch(in: name, range: NSRange(name.startIndex..., in: name)),
              let inside = capture(1, of: match, in: name)?.trimmingCharacters(in: .whitespaces),
              !inside.isEmpty, !inside.lowercased().contains("all") else { return nil }
        return inside
    }

    // MARK: The reset time

    private static let zone = try! NSRegularExpression(pattern: #"\(([^)]+)\)\s*$"#)

    /// The formats a reset time comes in: with a date (`Dec 6 at 4:40pm`) or only a time (`4:40pm`),
    /// on the hour or not.
    private static let dated = ["MMM d 'at' h:mma", "MMM d 'at' ha", "MMM d, h:mma", "MMM d, ha", "MMM d h:mma", "MMM d ha",
                                "MMMM d 'at' h:mma", "MMMM d 'at' ha", "MMMM d, h:mma", "MMMM d, ha"]
    private static let timeOnly = ["h:mma", "ha"]

    /// A reset time in the zone the tool names, or this Mac's. The year is not said: it is the one that
    /// makes the date the next one, and a time without a date is the next time it comes round.
    static func resetDate(_ text: String, now: Date) -> Date? {
        var text = text.trimmingCharacters(in: .whitespaces)
        var timeZone = TimeZone.current
        if let match = zone.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
           let range = Range(match.range, in: text) {
            if let named = capture(1, of: match, in: text).flatMap({ TimeZone(identifier: $0) }) { timeZone = named }
            text = String(text[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
        }
        // "4:40pm" is read as "4:40PM", which the formats take.
        text = text.replacingOccurrences(of: #"(?i)\s*([ap])m\b"#, with: "$1M", options: .regularExpression)
            .replacingOccurrences(of: "aM", with: "AM").replacingOccurrences(of: "pM", with: "PM")
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        formatter.timeZone = timeZone
        for format in dated {
            formatter.dateFormat = format
            guard let parsed = formatter.date(from: text) else { continue }
            let parts = calendar.dateComponents([.month, .day, .hour, .minute], from: parsed)
            var wanted = DateComponents(year: calendar.component(.year, from: now), month: parts.month, day: parts.day, hour: parts.hour, minute: parts.minute)
            guard var date = calendar.date(from: wanted) else { continue }
            // A date well behind now is the same date next year.
            if date < now.addingTimeInterval(-36 * 3600) {
                wanted.year = (wanted.year ?? 0) + 1
                date = calendar.date(from: wanted) ?? date
            }
            return date
        }
        for format in timeOnly {
            formatter.dateFormat = format
            guard let parsed = formatter.date(from: text) else { continue }
            let parts = calendar.dateComponents([.hour, .minute], from: parsed)
            return calendar.nextDate(after: now, matching: parts, matchingPolicy: .nextTime)
        }
        return nil
    }
}
