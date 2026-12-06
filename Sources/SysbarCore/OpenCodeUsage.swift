import Foundation

/// What OpenCode says about use, from `opencode stats --json --days N`: the sessions, the tokens and the
/// cost over the last N days (0 is today). It is OpenCode's own command, so no file of its is opened.
public enum OpenCodeStats {
    /// Nil when the output is not the statistics. A period with no use is a total of zero, not nil.
    public static func totals(from text: String) -> UsageTotals? {
        guard let object = JSONText.object(in: text),
              let sessions = integer(object["sessions"]),
              let tokens = object["tokens"] as? [String: Any],
              let input = integer(tokens["input"]), let output = integer(tokens["output"]) else { return nil }
        let reasoning = integer(tokens["reasoning"]) ?? 0
        let cost = (object["cost"] as? NSNumber)?.doubleValue ?? 0
        // The cache is not added: reading the same context again is not more use of it.
        return UsageTotals(sessions: sessions, tokens: input + output + reasoning, cost: cost)
    }

    private static func integer(_ value: Any?) -> Int? {
        guard let value = value as? NSNumber, CFGetTypeID(value) != CFBooleanGetTypeID() else { return nil }
        return value.intValue
    }
}

/// The limits of OpenCode Go, from the usage address OpenCode documents for it. The answer has `rolling`
/// (five hours), `weekly` and `monthly` meters, each with a `status` (`ok` or `rate-limited`), a
/// `percent` used (0 to 100) and when it `resetsAt`.
public enum OpenCodeGoUsage {
    public enum Result: Equatable, Sendable {
        case windows([LimitWindow])
        /// The key was refused (401).
        case unauthorized
        /// The key is not one Go covers (403).
        case notCovered
        case unreadable
    }

    public static let url = URL(string: "https://opencode.ai/inference/go/v1/usage")!

    public static func result(status: Int, body: Data, now: Date) -> Result {
        switch status {
        case 200...299:
            let windows = Self.windows(in: body)
            return windows.isEmpty ? .unreadable : .windows(windows)
        case 401: return .unauthorized
        case 403: return .notCovered
        default: return .unreadable
        }
    }

    private static func windows(in body: Data) -> [LimitWindow] {
        guard let object = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] else { return [] }
        // The meters are in the answer; one nested under `usage` is read too, in case it is wrapped.
        let meters = object["usage"] as? [String: Any] ?? object
        let found = [("rolling", LimitKind.fiveHour, 300 as Int?), ("weekly", .weekly, 10080), ("monthly", .monthly, nil)]
            .compactMap { key, kind, minutes in window(meters[key] ?? object[key], kind: kind, minutes: minutes) }
        return found
    }

    private static func window(_ value: Any?, kind: LimitKind, minutes: Int?) -> LimitWindow? {
        guard let meter = value as? [String: Any], let number = meter["percent"] as? NSNumber,
              CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
        let percent = min(max(number.doubleValue, 0), 100)
        // A meter that is rate-limited is full, whatever its percent says.
        let used = meter["status"] as? String == "rate-limited" ? 1 : percent / 100
        return LimitWindow(
            kind: kind, model: nil, name: "", used: used, resetsAt: (meter["resetsAt"] as? String).flatMap(isoTime), minutes: minutes
        )
    }

    private static func isoTime(_ text: String) -> Date? {
        let plain = ISO8601DateFormatter()
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return plain.date(from: text) ?? fractional.date(from: text)
    }
}

/// Where OpenCode keeps what it signs in with, `~/.local/share/opencode/auth.json`. Only the Go entry is
/// looked at; whatever else is in the file is not read, kept or passed on.
public enum OpenCodeAuth {
    public static func goKey(in data: Data) -> String? {
        guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let entry = object["opencode-go"] as? [String: Any], entry["type"] as? String == "api",
              let key = (entry["key"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty else { return nil }
        return key
    }
}

/// What the client asks its answers of: a session that fetches a request.
public protocol AgentHTTPSession: Sendable {
    func fetch(_ request: URLRequest) async throws -> (Data, URLResponse)
}

extension URLSession: AgentHTTPSession {
    public func fetch(_ request: URLRequest) async throws -> (Data, URLResponse) {
        try await data(for: request)
    }
}

/// The one request the key is sent in: a GET to opencode.ai's Go usage address, over https, with the key as
/// a bearer token. The key is in memory for the request only; it is not logged, stored or sent anywhere
/// else, and a redirect is not followed, so it cannot be sent on to another address.
public enum OpenCodeGoClient {
    /// The longest answer that is read: the real one is a few hundred bytes.
    static let longestAnswer = 256 * 1024

    public static func request(key: String) -> URLRequest {
        var request = URLRequest(url: OpenCodeGoUsage.url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.httpMethod = "GET"
        request.httpShouldHandleCookies = false
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return request
    }

    public static func read(key: String, session: any AgentHTTPSession, now: Date) async -> OpenCodeGoUsage.Result {
        do {
            let (data, response) = try await session.fetch(request(key: key))
            guard let http = response as? HTTPURLResponse, data.count <= longestAnswer else { return .unreadable }
            return OpenCodeGoUsage.result(status: http.statusCode, body: data, now: now)
        } catch {
            return .unreadable
        }
    }

    /// A session that keeps nothing (no cache, no cookies) and follows no redirect.
    public static func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = 20
        configuration.tlsMinimumSupportedProtocolVersion = .TLSv12
        return URLSession(configuration: configuration, delegate: RefusesRedirects(), delegateQueue: nil)
    }

    /// Answers every redirect with "don't": the 3xx itself is what comes back.
    final class RefusesRedirects: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
        func urlSession(
            _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
        ) {
            completionHandler(nil)
        }
    }
}

/// JSON found in what a command printed, which may have notes of its own around it.
enum JSONText {
    static func object(in text: String) -> [String: Any]? {
        func parse(_ string: String) -> [String: Any]? {
            string.data(using: .utf8).flatMap { (try? JSONSerialization.jsonObject(with: $0)) as? [String: Any] }
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let whole = parse(trimmed) { return whole }
        guard let first = trimmed.firstIndex(of: "{"), let last = trimmed.lastIndex(of: "}"), first < last else { return nil }
        return parse(String(trimmed[first...last]))
    }
}
