import Foundation

/// Reads what `gh api copilot_internal/user` says about a GitHub Copilot account's quotas. `gh` asks
/// with its own saved sign-in, so Sysbar never sees a token. The address is GitHub's own internal one,
/// which GitHub does not document, so the shape may change: whatever is not as expected is not read, and
/// nothing is shown that was guessed.
///
/// The answer has `quota_snapshots` with `chat`, `completions` and `premium_interactions`, each either
/// `unlimited` or with an `entitlement` and what `remaining`, and a `quota_reset_date` for the month.
public enum CopilotQuota {
    public enum Reading: Equatable, Sendable {
        /// The limits (a bar each) and the quotas the plan does not limit (a line each).
        case quota(windows: [LimitWindow], figures: [UsageFigure])
        /// The account has no Copilot.
        case noCopilot
        /// `gh` is not signed in to GitHub.
        case signedOut
        /// It answered, or failed, in a way that is not understood.
        case unreadable
    }

    /// What the command's exit status and output (its errors together with its answer) amount to.
    public static func reading(status: Int32, output: String, now: Date) -> Reading {
        if status != 0 { return failure(output) }
        guard let object = JSONText.object(in: output) else { return .unreadable }
        guard let snapshots = object["quota_snapshots"] as? [String: Any] else { return .unreadable }
        if snapshots.isEmpty { return .noCopilot }
        let reset = resetDate(in: object)
        var windows: [LimitWindow] = []
        var figures: [UsageFigure] = []
        // A fixed order, so the card does not move about between reads.
        for key in ["premium_interactions", "chat", "completions"] {
            guard let snapshot = snapshots[key] as? [String: Any] else { continue }
            if snapshot["unlimited"] as? Bool == true {
                if let quota = unlimited(key) { figures.append(.unlimited(quota)) }
            } else if let window = window(key, snapshot, reset: reset) {
                windows.append(window)
            }
        }
        return windows.isEmpty && figures.isEmpty ? .unreadable : .quota(windows: windows, figures: figures)
    }

    // MARK: Failures

    private static func failure(_ output: String) -> Reading {
        let text = output.lowercased()
        if text.contains("http 404") { return .noCopilot }
        if text.contains("http 401") || text.contains("gh auth login") || text.contains("not logged in") || text.contains("bad credentials") {
            return .signedOut
        }
        return .unreadable
    }

    // MARK: The answer

    private static func unlimited(_ key: String) -> UnlimitedQuota? {
        switch key {
        case "chat": .chat
        case "completions": .completions
        default: nil
        }
    }

    private static func unit(_ key: String) -> LimitUnit? {
        switch key {
        case "premium_interactions": .premiumRequests
        case "chat": .chatMessages
        case "completions": .completions
        default: nil
        }
    }

    private static func number(_ value: Any?) -> Double? {
        // A number, not a string or a bool that happens to convert.
        guard let value = value as? NSNumber, CFGetTypeID(value) != CFBooleanGetTypeID() else { return nil }
        return value.doubleValue
    }

    private static func window(_ key: String, _ snapshot: [String: Any], reset: Date?) -> LimitWindow? {
        guard let unit = unit(key), let total = number(snapshot["entitlement"]), total > 0 else { return nil }
        let left: Double
        if let remaining = number(snapshot["remaining"]) ?? number(snapshot["quota_remaining"]) {
            left = remaining
        } else if let percent = number(snapshot["percent_remaining"]) {
            left = total * percent / 100
        } else {
            return nil
        }
        // Requests past the entitlement are counted on top of it.
        let over = max(number(snapshot["overage_count"]) ?? 0, 0)
        let used = max(total - left, 0) + over
        return LimitWindow(
            kind: .monthly, model: nil, name: "", used: used / total, resetsAt: reset,
            amount: LimitAmount(used: Int(used.rounded()), total: Int(total.rounded()), unit: unit)
        )
    }

    /// The month's reset: a date (`2027-01-01`, which is the start of that day in UTC) or a full time.
    private static func resetDate(in object: [String: Any]) -> Date? {
        if let text = object["quota_reset_date_utc"] as? String, let date = isoTime(text) { return date }
        guard let text = object["quota_reset_date"] as? String else { return nil }
        return isoTime(text) ?? isoTime(text + "T00:00:00Z")
    }

    private static func isoTime(_ text: String) -> Date? {
        let plain = ISO8601DateFormatter()
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return plain.date(from: text) ?? fractional.date(from: text)
    }
}
