import Foundation

/// The command bar's shortcut until another is recorded: ⌥Space.
public extension KeyShortcut {
    static let optionSpace = KeyShortcut(keyCode: 49, modifiers: 1 << 19, key: "Space")
    /// The Command Bar's own shortcut, which macOS gives Spotlight until the Command Bar takes it.
    static let commandSpace = KeyShortcut(keyCode: 49, modifiers: 1 << 20, key: "Space")

    /// Whether it is ⌘Space, Spotlight's, which has to be turned off for Sysbar to get it.
    var usesCommandSpace: Bool { keyCode == 49 && modifiers & 0x1E_0000 == 1 << 20 }
}

/// Something the command bar can find: its stable id (for counting uses), the name it is shown by,
/// other words it answers to, and how often the system says it is used (apps: Spotlight's use count).
public struct CommandCandidate: Equatable, Sendable {
    public let id: String
    public let title: String
    public let keywords: [String]
    public let popularity: Int

    public init(id: String, title: String, keywords: [String] = [], popularity: Int = 0) {
        self.id = id
        self.title = title
        self.keywords = keywords
        self.popularity = popularity
    }
}

/// How well a typed text matches a name: the whole name, its start, the start of a word, the words'
/// initials ("vsc" for Visual Studio Code), anywhere in it, then the letters in order with gaps.
public enum CommandMatch {
    /// The whole name typed: above a name-start match lifted by the most popularity, so typing an app's
    /// full name always finds it first.
    public static let exact = 1_300

    public static func score(_ query: String, title: String, keywords: [String] = []) -> Int? {
        let needle = folded(query.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !needle.isEmpty else { return nil }
        let name = folded(title)
        if name == needle { return exact }
        if name.hasPrefix(needle) { return 800 }
        let words = name.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        if words.contains(where: { $0.hasPrefix(needle) }) { return 600 }
        if words.count > 1, String(words.compactMap(\.first)).hasPrefix(needle) { return 500 }
        if name.contains(needle) { return 400 }
        let others = keywords.map(folded)
        if others.contains(where: { $0.hasPrefix(needle) }) { return 350 }
        if others.contains(where: { $0.contains(needle) }) { return 250 }
        return subsequence(needle, in: name).map { 100 - min($0, 99) }
    }

    /// Lower case, without accents, with the Turkish dotless and dotted i read as i.
    public static func folded(_ text: String) -> String {
        text.lowercased()
            .replacingOccurrences(of: "ı", with: "i")
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    /// The letters skipped between the first and last of `needle` found in order in `text`, starting at
    /// the start of a word ("sfr" in Safari, not "cal" in Tailscale); nil if they are not all there.
    private static func subsequence(_ needle: String, in text: String) -> Int? {
        var remaining = needle[...]
        var gaps = 0
        var started = false
        var previous: Character = " "
        for character in text {
            guard let next = remaining.first else { break }
            let startsWord = !previous.isLetter && !previous.isNumber
            previous = character
            if character == next, started || startsWord {
                remaining = remaining.dropFirst()
                started = true
            } else if started {
                gaps += 1
            }
        }
        return remaining.isEmpty ? gaps : nil
    }
}

/// What the user runs: how often and how lately each command, and which command was chosen after
/// typing what, so "c" leads to Chrome for someone who opens Chrome with "c".
public struct CommandUsage: Codable, Equatable, Sendable {
    public struct Entry: Codable, Equatable, Sendable {
        public var count: Int
        public var last: Date
    }

    public private(set) var entries: [String: Entry]
    /// Typed text (folded, up to `pickLength` letters) → command id → times chosen after typing it.
    public private(set) var picks: [String: [String: Int]]

    /// The most a command's uses count for, so an old favourite does not hide better matches forever.
    public static let cap = 20
    public static let pointsPerUse = 12
    /// Chosen after typing the same text: enough to lift a word-start match over a name-start one.
    public static let pickPoints = 350
    public static let pickLength = 8
    /// Extra choices after the same text that still add points, so 11 picks lead 9 and not tie with them.
    public static let pickRiseLimit = 30
    public static let pickKeyLimit = 500

    public init(entries: [String: Entry] = [:], picks: [String: [String: Int]] = [:]) {
        self.entries = entries
        self.picks = picks
    }

    /// Counts kept before uses had dates and typed text.
    public init(legacyCounts: [String: Int]) {
        self.init(entries: legacyCounts.mapValues { Entry(count: $0, last: .distantPast) })
    }

    public var counts: [String: Int] { entries.mapValues(\.count) }

    /// One more use of `id`, chosen after typing `query`; every start of the typed text remembers it.
    public func recording(_ id: String, query: String = "", at date: Date = Date()) -> CommandUsage {
        var entries = entries
        let count = (entries[id]?.count ?? 0) + 1
        entries[id] = Entry(count: count, last: date)
        var picks = picks
        let typed = CommandMatch.folded(query.trimmingCharacters(in: .whitespacesAndNewlines))
        for length in stride(from: 1, through: min(typed.count, Self.pickLength), by: 1) {
            picks[String(typed.prefix(length)), default: [:]][id, default: 0] += 1
        }
        if picks.count > Self.pickKeyLimit {
            // The longest texts are the least shared, so they go first.
            let drop = picks.keys.sorted { $0.count > $1.count }.prefix(picks.count - Self.pickKeyLimit)
            drop.forEach { picks[$0] = nil }
        }
        return CommandUsage(entries: entries, picks: picks)
    }

    /// `id` as if it had never been run: out of Recent, and without the rise its uses gave it.
    public func forgetting(_ id: String) -> CommandUsage {
        var entries = entries
        entries[id] = nil
        var picks = picks
        for key in picks.keys {
            picks[key]?[id] = nil
            if picks[key]?.isEmpty == true { picks[key] = nil }
        }
        return CommandUsage(entries: entries, picks: picks)
    }

    /// Points for how often and how lately `id` was used, and for being chosen after `query` before.
    public func boost(_ id: String, query: String = "", now: Date = Date()) -> Int {
        var points = 0
        if let entry = entries[id] {
            points += min(entry.count, Self.cap) * Self.pointsPerUse
            let age = now.timeIntervalSince(entry.last)
            points += age < 86_400 ? 80 : age < 7 * 86_400 ? 40 : age < 30 * 86_400 ? 15 : 0
        }
        let typed = CommandMatch.folded(query.trimmingCharacters(in: .whitespacesAndNewlines))
        if !typed.isEmpty, let chosen = picks[String(typed.prefix(Self.pickLength))]?[id] {
            // Each choice after the same text counts more, so what is chosen most for it stays on top.
            points += Self.pickPoints + 100 * min(chosen - 1, Self.pickRiseLimit)
        }
        return points
    }

    /// Points for how often the system says a command is used, growing slower the more it is: 9 000
    /// launches give 396, 18 give 127, one gives 30. Enough for an app opened every day to pass a
    /// rarely used one whose name merely starts with the letter typed.
    public static func popularityBoost(_ uses: Int) -> Int {
        guard uses > 0 else { return 0 }
        return min(Int(log10(Double(uses) + 1) * 100), 400)
    }
}

public enum CommandRanking {
    public static let limit = 30
    public static let recentLimit = 8
    /// An alias typed in full beats every name.
    public static let aliasPoints = 5_000

    /// The ids of the candidates that match, best first: by match, then use, then name. With nothing
    /// typed, the ones used before, most used and latest first. `aliases` maps typed words to ids.
    public static func ranked(
        _ candidates: [CommandCandidate], query: String, usage: CommandUsage,
        aliases: [String: String] = [:], now: Date = Date()
    ) -> [String] {
        let typed = CommandMatch.folded(query.trimmingCharacters(in: .whitespacesAndNewlines))
        if typed.isEmpty {
            let used: [(CommandCandidate, Int)] = candidates
                .filter { usage.entries[$0.id] != nil }
                .map { ($0, usage.boost($0.id, now: now)) }
            let ordered = used.sorted { left, right in
                left.1 != right.1 ? left.1 > right.1 : left.0.title < right.0.title
            }
            return ordered.prefix(recentLimit).map { $0.0.id }
        }
        let aliased = aliases.first { CommandMatch.folded($0.key) == typed }?.value
        let scored = candidates.compactMap { candidate -> (CommandCandidate, Int)? in
            let match: Int? = candidate.id == aliased
                ? aliasPoints
                : CommandMatch.score(query, title: candidate.title, keywords: candidate.keywords)
            guard let match else { return nil }
            let used: Int = usage.boost(candidate.id, query: query, now: now)
            let popular: Int = CommandUsage.popularityBoost(candidate.popularity)
            return (candidate, match + used + popular)
        }
        let ordered = scored.sorted { left, right in
            left.1 != right.1 ? left.1 > right.1 : left.0.title.localizedStandardCompare(right.0.title) == .orderedAscending
        }
        return ordered.prefix(limit).map { $0.0.id }
    }
}

/// Arithmetic typed into the command bar: + − × ÷ ^ and brackets, with a dot or a comma for decimals.
/// A plain number is not a calculation, so typing one still searches.
public enum CommandCalculator {
    public static func evaluate(_ text: String) -> Double? {
        let tokens = tokenize(text)
        guard let tokens, tokens.contains(where: \.isOperator) else { return nil }
        var parser = Parser(tokens: tokens)
        guard let value = parser.expression(), parser.isAtEnd, value.isFinite else { return nil }
        return value
    }

    enum Token: Equatable {
        case number(Double)
        case symbol(Character)

        var isOperator: Bool {
            if case .symbol(let symbol) = self { return "+-*/^".contains(symbol) }
            return false
        }
    }

    private static func tokenize(_ text: String) -> [Token]? {
        var tokens: [Token] = []
        var digits = ""
        func flush() -> Bool {
            guard !digits.isEmpty else { return true }
            defer { digits = "" }
            guard let number = Double(digits.replacingOccurrences(of: ",", with: ".")) else { return false }
            tokens.append(.number(number))
            return true
        }
        for character in text {
            switch character {
            case "0"..."9", ".", ",":
                digits.append(character)
            case " ":
                guard flush() else { return nil }
            case "+", "-", "−", "*", "×", "x", "/", "÷", ":", "^", "(", ")":
                guard flush() else { return nil }
                let symbol: Character = switch character {
                case "−": "-"
                case "×", "x": "*"
                case "÷", ":": "/"
                default: character
                }
                tokens.append(.symbol(symbol))
            default:
                return nil
            }
        }
        guard flush(), !tokens.isEmpty else { return nil }
        return tokens
    }

    /// Recursive descent: sums of products of powers, with unary minus and brackets.
    struct Parser {
        let tokens: [Token]
        var position = 0

        var isAtEnd: Bool { position == tokens.count }

        private func peek() -> Token? { position < tokens.count ? tokens[position] : nil }

        private mutating func take(_ symbols: String) -> Character? {
            guard case .symbol(let symbol) = peek(), symbols.contains(symbol) else { return nil }
            position += 1
            return symbol
        }

        mutating func expression() -> Double? {
            guard var value = term() else { return nil }
            while let symbol = take("+-") {
                guard let right = term() else { return nil }
                value = symbol == "+" ? value + right : value - right
            }
            return value
        }

        private mutating func term() -> Double? {
            guard var value = power() else { return nil }
            while let symbol = take("*/") {
                guard let right = power() else { return nil }
                value = symbol == "*" ? value * right : value / right
            }
            return value
        }

        private mutating func power() -> Double? {
            guard let base = unary() else { return nil }
            guard take("^") != nil else { return base }
            guard let exponent = power() else { return nil }
            return pow(base, exponent)
        }

        private mutating func unary() -> Double? {
            if take("-") != nil { return unary().map { -$0 } }
            if take("+") != nil { return unary() }
            return primary()
        }

        private mutating func primary() -> Double? {
            if case .number(let number) = peek() {
                position += 1
                return number
            }
            guard take("(") != nil, let value = expression(), take(")") != nil else { return nil }
            return value
        }
    }
}

/// A length of time typed into the command bar, for a countdown: "10m", "1h30m", "90s", "10 dk", or a
/// plain number of minutes.
public enum CommandDuration {
    public static let longest: TimeInterval = 24 * 3_600
    /// The most minutes a plain number is read as.
    public static let plainMinutesLimit = 999

    private static let units: [(names: [String], seconds: TimeInterval)] = [
        (["s", "sec", "secs", "second", "seconds", "sn", "saniye"], 1),
        (["m", "min", "mins", "minute", "minutes", "dk", "dakika"], 60),
        (["h", "hr", "hrs", "hour", "hours", "sa", "saat"], 3_600),
    ]

    public static func parse(_ text: String) -> TimeInterval? {
        let input = CommandMatch.folded(text).replacingOccurrences(of: " ", with: "")
        guard !input.isEmpty else { return nil }
        if let minutes = Int(input) {
            guard (1...plainMinutesLimit).contains(minutes) else { return nil }
            return TimeInterval(minutes * 60)
        }
        var total: TimeInterval = 0
        var rest = input[...]
        while !rest.isEmpty {
            let number = rest.prefix(while: \.isNumber)
            guard let amount = Int(number) else { return nil }
            rest = rest.dropFirst(number.count)
            let name = String(rest.prefix(while: \.isLetter))
            guard let unit = units.first(where: { $0.names.contains(name) }) else { return nil }
            rest = rest.dropFirst(name.count)
            total += TimeInterval(amount) * unit.seconds
        }
        guard total > 0, total <= longest else { return nil }
        return total
    }
}
