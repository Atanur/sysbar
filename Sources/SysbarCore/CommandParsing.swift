import Foundation

/// The parts of the command bar, each turned on or off on its page. Their order is the settings' order.
public enum CommandModule: String, CaseIterable, Sendable {
    case apps, sysbar, system, calculator, units, currency, timeZones, files, web, snippets, emoji, processes, ports, translate

    /// Those that send what is typed over the network, said so in Settings.
    public var usesNetwork: Bool { self == .currency || self == .translate }
}

// MARK: Units

/// "10 km to mi", "30 c in f", "5 kg lb", "10 km kaç mil": an amount, a unit, maybe a joining word, a unit
/// of the same kind.
public enum CommandUnits {
    public struct Conversion: Equatable, Sendable {
        public let value: Double
        public let from: Dimension
        public let to: Dimension

        public var result: Double {
            Measurement(value: value, unit: from).converted(to: to).value
        }
    }

    private static let joiners: Set<String> = ["to", "in", "as", "->", "→", "=", "kac", "kaç"]

    /// Each name a unit is typed by, folded, and its kind (only units of one kind convert).
    static let units: [String: (Dimension, String)] = {
        var table: [String: (Dimension, String)] = [:]
        func add(_ names: [String], _ unit: Dimension, _ kind: String) { names.forEach { table[$0] = (unit, kind) } }
        add(["mm", "millimeter", "millimeters", "milimetre"], UnitLength.millimeters, "length")
        add(["cm", "centimeter", "centimeters", "santimetre", "santim"], UnitLength.centimeters, "length")
        add(["m", "meter", "meters", "metre"], UnitLength.meters, "length")
        add(["km", "kilometer", "kilometers", "kilometre"], UnitLength.kilometers, "length")
        add(["in", "inch", "inches", "inc"], UnitLength.inches, "length")
        add(["ft", "foot", "feet", "fit"], UnitLength.feet, "length")
        add(["yd", "yard", "yards"], UnitLength.yards, "length")
        add(["mi", "mile", "miles", "mil"], UnitLength.miles, "length")
        add(["nmi", "nautical mile"], UnitLength.nauticalMiles, "length")
        add(["mg", "milligram", "milligrams", "miligram"], UnitMass.milligrams, "mass")
        add(["g", "gram", "grams"], UnitMass.grams, "mass")
        add(["kg", "kilogram", "kilograms", "kilo", "kilos"], UnitMass.kilograms, "mass")
        add(["t", "ton", "tons", "tonne", "tonnes"], UnitMass.metricTons, "mass")
        add(["lb", "lbs", "pound", "pounds"], UnitMass.pounds, "mass")
        add(["oz", "ounce", "ounces", "ons"], UnitMass.ounces, "mass")
        add(["st", "stone"], UnitMass.stones, "mass")
        add(["c", "°c", "celsius", "santigrat"], UnitTemperature.celsius, "temperature")
        add(["f", "°f", "fahrenheit"], UnitTemperature.fahrenheit, "temperature")
        add(["k", "kelvin"], UnitTemperature.kelvin, "temperature")
        add(["ml", "milliliter", "milliliters", "mililitre"], UnitVolume.milliliters, "volume")
        add(["l", "liter", "liters", "litre", "litres"], UnitVolume.liters, "volume")
        add(["gal", "gallon", "gallons", "galon"], UnitVolume.gallons, "volume")
        add(["floz", "fl oz"], UnitVolume.fluidOunces, "volume")
        add(["cup", "cups"], UnitVolume.cups, "volume")
        add(["kmh", "km/h", "kph"], UnitSpeed.kilometersPerHour, "speed")
        add(["mph"], UnitSpeed.milesPerHour, "speed")
        add(["m/s", "mps"], UnitSpeed.metersPerSecond, "speed")
        add(["kn", "knot", "knots"], UnitSpeed.knots, "speed")
        add(["m2", "m²", "sqm"], UnitArea.squareMeters, "area")
        add(["km2", "km²"], UnitArea.squareKilometers, "area")
        add(["ft2", "ft²", "sqft"], UnitArea.squareFeet, "area")
        add(["ha", "hectare", "hectares", "hektar"], UnitArea.hectares, "area")
        add(["acre", "acres", "ac"], UnitArea.acres, "area")
        add(["kb", "kilobyte", "kilobytes"], UnitInformationStorage.kilobytes, "data")
        add(["mb", "megabyte", "megabytes"], UnitInformationStorage.megabytes, "data")
        add(["gb", "gigabyte", "gigabytes"], UnitInformationStorage.gigabytes, "data")
        add(["tb", "terabyte", "terabytes"], UnitInformationStorage.terabytes, "data")
        add(["kib"], UnitInformationStorage.kibibytes, "data")
        add(["mib"], UnitInformationStorage.mebibytes, "data")
        add(["gib"], UnitInformationStorage.gibibytes, "data")
        return table
    }()

    public static func parse(_ text: String) -> Conversion? {
        guard let (value, rest) = CommandAmount.split(text) else { return nil }
        var words = rest.split(separator: " ").map { CommandMatch.folded(String($0)) }
        words.removeAll { joiners.contains($0) }
        // Two-word names ("fl oz", "nautical mile") are tried before one-word ones.
        let names = join(words)
        guard names.count == 2, let from = units[names[0]], let to = units[names[1]], from.1 == to.1, from.0 != to.0 else { return nil }
        return Conversion(value: value, from: from.0, to: to.0)
    }

    /// The words as unit names, putting back together the ones that are two words long.
    private static func join(_ words: [String]) -> [String] {
        var names: [String] = []
        var index = 0
        while index < words.count {
            if index + 1 < words.count, units["\(words[index]) \(words[index + 1])"] != nil {
                names.append("\(words[index]) \(words[index + 1])")
                index += 2
            } else {
                names.append(words[index])
                index += 1
            }
        }
        return names
    }
}

/// A number at the start of a text and what follows it: "10km to mi" → (10, "km to mi"). A comma or a
/// dot marks decimals.
public enum CommandAmount {
    public static func split(_ text: String) -> (Double, String)? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        let number = trimmed.prefix { $0.isNumber || $0 == "." || $0 == "," }
        guard !number.isEmpty, let value = Double(number.replacingOccurrences(of: ",", with: ".")) else { return nil }
        let rest = trimmed.dropFirst(number.count).trimmingCharacters(in: .whitespaces)
        guard !rest.isEmpty else { return nil }
        return (value, rest)
    }
}

// MARK: Currency

/// "100 usd to try", "100 usd try", "100$ in tl", "50 € to $", "100 eur": an amount and two currencies,
/// the second the user's own when it is left out.
public enum CommandCurrency {
    public struct Request: Equatable, Sendable {
        public let amount: Double
        public let from: String
        public let to: String
    }

    /// The currencies the European Central Bank publishes rates for.
    public static let codes: [String] = [
        "AUD", "BGN", "BRL", "CAD", "CHF", "CNY", "CZK", "DKK", "EUR", "GBP", "HKD", "HUF", "IDR", "ILS", "INR", "ISK",
        "JPY", "KRW", "MXN", "MYR", "NOK", "NZD", "PHP", "PLN", "RON", "SEK", "SGD", "THB", "TRY", "USD", "ZAR",
    ]

    private static let names: [String: String] = [
        "$": "USD", "dollar": "USD", "dollars": "USD", "dolar": "USD",
        "€": "EUR", "euro": "EUR", "euros": "EUR", "avro": "EUR",
        "£": "GBP", "pound": "GBP", "sterlin": "GBP",
        "₺": "TRY", "tl": "TRY", "lira": "TRY",
        "¥": "JPY", "yen": "JPY", "yuan": "CNY",
    ]

    public static func code(_ word: String) -> String? {
        let folded = CommandMatch.folded(word)
        if let named = names[folded] ?? names[word] { return named }
        let upper = word.uppercased()
        return codes.contains(upper) ? upper : nil
    }

    public static func parse(_ text: String, home: String) -> Request? {
        var input = text.trimmingCharacters(in: .whitespaces)
        // A symbol before the amount ("$100") is the currency it is in, so it is moved just after it.
        if let first = input.first, "$€£₺¥".contains(first) {
            let number = input.dropFirst().prefix { $0.isNumber || $0 == "." || $0 == "," }
            input = "\(number) \(first) " + input.dropFirst(1 + number.count)
        }
        guard let (amount, rest) = CommandAmount.split(input) else { return nil }
        // Symbols stuck to their neighbours are split off.
        var spaced = rest
        for symbol in ["$", "€", "£", "₺", "¥"] { spaced = spaced.replacingOccurrences(of: symbol, with: " \(symbol) ") }
        let words = spaced.split(separator: " ").map(String.init)
            .filter { !["to", "in", "as", "->", "→", "=", "kac", "kaç"].contains(CommandMatch.folded($0)) }
        guard (1...2).contains(words.count), let from = code(words[0]) else { return nil }
        let to = words.count == 2 ? code(words[1]) : home
        guard let to, to != from, codes.contains(to) else { return nil }
        return Request(amount: amount, from: from, to: to)
    }
}

/// Rates against one base, as frankfurter.dev gives them from the European Central Bank.
public struct CurrencyRates: Codable, Equatable, Sendable {
    public let base: String
    public let date: String
    public let rates: [String: Double]

    public init(base: String, date: String, rates: [String: Double]) {
        self.base = base
        self.date = date
        self.rates = rates
    }

    /// `amount` of `from` in `to`, across the base; nil for a currency it has no rate for.
    public func convert(_ amount: Double, from: String, to: String) -> Double? {
        func rate(_ code: String) -> Double? { code == base ? 1 : rates[code] }
        guard let fromRate = rate(from), let toRate = rate(to), fromRate > 0 else { return nil }
        return amount / fromRate * toRate
    }

    public static let url = URL(string: "https://api.frankfurter.dev/v1/latest?base=EUR")!
}

// MARK: Time zones

/// "time in tokyo", "tokyo time", "saat tokyo": the time zone of a city.
public enum CommandTimeZones {
    private static let words: Set<String> = ["time", "in", "saat", "kac", "what", "the", "is", "now", "simdi"]
    private static let aliases: [String: String] = [
        "san francisco": "America/Los_Angeles", "sf": "America/Los_Angeles", "seattle": "America/Los_Angeles",
        "la": "America/Los_Angeles", "nyc": "America/New_York", "washington": "America/New_York",
        "boston": "America/New_York", "miami": "America/New_York", "beijing": "Asia/Shanghai", "pekin": "Asia/Shanghai",
        "delhi": "Asia/Kolkata", "mumbai": "Asia/Kolkata", "bangalore": "Asia/Kolkata", "ankara": "Europe/Istanbul",
        "izmir": "Europe/Istanbul", "munich": "Europe/Berlin", "munih": "Europe/Berlin", "frankfurt": "Europe/Berlin",
        "barcelona": "Europe/Madrid", "milan": "Europe/Rome", "geneva": "Europe/Zurich", "abu dhabi": "Asia/Dubai",
        "londra": "Europe/London", "tokyo": "Asia/Tokyo", "toronto": "America/Toronto", "utc": "UTC", "gmt": "GMT",
        "moskova": "Europe/Moscow", "atina": "Europe/Athens", "viyana": "Europe/Vienna", "roma": "Europe/Rome",
    ]

    /// The zone of the city named, when the text asks for a time ("time", "saat") with a city.
    public static func match(_ text: String) -> TimeZone? {
        let all = CommandMatch.folded(text).split(separator: " ").map(String.init)
        guard all.contains("time") || all.contains("saat") else { return nil }
        let city = all.filter { !words.contains($0) }.joined(separator: " ")
        guard city.count >= 2 else { return nil }
        if let identifier = aliases[city] { return TimeZone(identifier: identifier) }
        let identifier = TimeZone.knownTimeZoneIdentifiers.first { identifier in
            let name = identifier.split(separator: "/").last.map { String($0).replacingOccurrences(of: "_", with: " ") } ?? ""
            return CommandMatch.folded(name) == city
        }
        return identifier.flatMap(TimeZone.init(identifier:))
    }
}

// MARK: Web

/// A keyword that opens a web address: "g swift" searches Google. `template` holds `{query}` where the
/// typed words go; without it the address opens as it is.
public struct QuickLink: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var keyword: String
    public var template: String

    public init(id: UUID = UUID(), name: String, keyword: String, template: String) {
        self.id = id
        self.name = name
        self.keyword = keyword
        self.template = template
    }

    public var takesQuery: Bool { template.contains("{query}") }

    public func url(for query: String) -> URL? {
        let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryValueAllowed) ?? query
        return URL(string: template.replacingOccurrences(of: "{query}", with: encoded))
    }

    public static let builtIn: [QuickLink] = [
        QuickLink(id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!, name: "Google", keyword: "g", template: "https://www.google.com/search?q={query}"),
        QuickLink(id: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!, name: "YouTube", keyword: "yt", template: "https://www.youtube.com/results?search_query={query}"),
        QuickLink(id: UUID(uuidString: "00000000-0000-0000-0000-000000000003")!, name: "Wikipedia", keyword: "w", template: "https://www.wikipedia.org/w/index.php?search={query}"),
        QuickLink(id: UUID(uuidString: "00000000-0000-0000-0000-000000000004")!, name: "GitHub", keyword: "gh", template: "https://github.com/search?q={query}"),
        QuickLink(id: UUID(uuidString: "00000000-0000-0000-0000-000000000005")!, name: "Google Maps", keyword: "maps", template: "https://www.google.com/maps/search/{query}"),
        QuickLink(id: UUID(uuidString: "00000000-0000-0000-0000-000000000006")!, name: "DuckDuckGo", keyword: "ddg", template: "https://duckduckgo.com/?q={query}"),
    ]

    /// The link whose keyword starts the text, and the rest as its query: "g swift testing" → (Google, "swift testing").
    public static func match(_ text: String, in links: [QuickLink]) -> (QuickLink, String)? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard let space = trimmed.firstIndex(of: " ") else { return nil }
        let keyword = CommandMatch.folded(String(trimmed[..<space]))
        let query = trimmed[space...].trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty, let link = links.first(where: { CommandMatch.folded($0.keyword) == keyword && $0.takesQuery }) else { return nil }
        return (link, query)
    }
}

extension CharacterSet {
    /// What may stand unescaped in a query value: `&`, `=`, `+` and `#` are escaped so they stay part of it.
    static let urlQueryValueAllowed: CharacterSet = {
        var set = CharacterSet.urlQueryAllowed
        set.remove(charactersIn: "&=+#?")
        return set
    }()
}

// MARK: Snippets

/// Text typed by a keyword. `{date}`, `{time}` and `{clipboard}` are filled in when it is typed.
public struct CommandSnippet: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var keyword: String
    public var text: String

    public init(id: UUID = UUID(), name: String, keyword: String, text: String) {
        self.id = id
        self.name = name
        self.keyword = keyword
        self.text = text
    }

    public func expanded(date: Date, clipboard: String, locale: Locale = .current) -> String {
        let day = DateFormatter()
        day.locale = locale
        day.dateStyle = .medium
        day.timeStyle = .none
        let time = DateFormatter()
        time.locale = locale
        time.dateStyle = .none
        time.timeStyle = .short
        return text
            .replacingOccurrences(of: "{date}", with: day.string(from: date))
            .replacingOccurrences(of: "{time}", with: time.string(from: date))
            .replacingOccurrences(of: "{clipboard}", with: clipboard)
    }
}

// MARK: Translation

/// Google Translate's keyless web endpoint: the address to ask, and its answer read.
public enum GoogleTranslate {
    public static func url(text: String, from source: String = "auto", to target: String) -> URL? {
        var components = URLComponents(string: "https://translate.googleapis.com/translate_a/single")
        components?.queryItems = [
            URLQueryItem(name: "client", value: "gtx"), URLQueryItem(name: "sl", value: source),
            URLQueryItem(name: "tl", value: target), URLQueryItem(name: "dt", value: "t"), URLQueryItem(name: "q", value: text),
        ]
        return components?.url
    }

    /// The translated text and the language it was taken to be in; nil for an answer it cannot read.
    public static func parse(_ data: Data) -> (text: String, detected: String?)? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [Any],
              let sentences = root.first as? [Any]
        else { return nil }
        let text = sentences.compactMap { ($0 as? [Any])?.first as? String }.joined()
        guard !text.isEmpty else { return nil }
        return (text, root.count > 2 ? root[2] as? String : nil)
    }

    /// The languages offered, by their codes.
    public static let languages = [
        "tr", "en", "de", "fr", "es", "it", "pt", "nl", "ru", "ar", "ja", "ko", "zh-CN", "zh-TW", "el", "pl", "sv",
        "da", "no", "fi", "cs", "hu", "ro", "uk", "bg", "he", "fa", "hi", "id", "ms", "th", "vi", "az", "ka",
    ]
}

// MARK: Processes and ports

public struct RunningProcess: Equatable, Sendable {
    public let pid: Int32
    /// The process that started it, or zero when ps gave only the four older columns.
    public let parentPID: Int32
    public let cpu: Double
    /// Resident memory in bytes.
    public let memory: UInt64
    public let name: String
    /// The executable's path, as ps prints it.
    public let path: String

    public init(pid: Int32, parentPID: Int32 = 0, cpu: Double, memory: UInt64, name: String, path: String? = nil) {
        self.pid = pid
        self.parentPID = parentPID
        self.cpu = cpu
        self.memory = memory
        self.name = name
        self.path = path ?? name
    }

    /// The `.app` bundle the executable is inside, found from its path, if it is in one.
    public var applicationPath: String? {
        let parts = path.split(separator: "/", omittingEmptySubsequences: true)
        guard let index = parts.firstIndex(where: { $0.hasSuffix(".app") }) else { return nil }
        return "/" + parts[...index].joined(separator: "/")
    }

    /// `ps -axo pid=,ppid=,pcpu=,rss=,comm=` (or the older four columns `pid pcpu rss comm`):
    /// one process a line, its command's path last.
    public static func parse(ps output: String) -> [RunningProcess] {
        output.split(separator: "\n").compactMap { line in
            let wide = line.split(separator: " ", maxSplits: 4, omittingEmptySubsequences: true)
            if wide.count == 5, let pid = Int32(wide[0]), let parent = Int32(wide[1]),
               let cpu = Double(wide[2]), let rss = UInt64(wide[3]) {
                let path = String(wide[4])
                return RunningProcess(
                    pid: pid, parentPID: parent, cpu: cpu, memory: rss * 1_024,
                    name: (path as NSString).lastPathComponent, path: path
                )
            }
            let fields = line.split(separator: " ", maxSplits: 3, omittingEmptySubsequences: true)
            guard fields.count == 4, let pid = Int32(fields[0]), let cpu = Double(fields[1]), let rss = UInt64(fields[2]) else { return nil }
            let path = String(fields[3])
            return RunningProcess(
                pid: pid, cpu: cpu, memory: rss * 1_024,
                name: (path as NSString).lastPathComponent, path: path
            )
        }
    }
}

public struct ListeningPort: Equatable, Sendable {
    public let pid: Int32
    public let parentPID: Int32?
    public let command: String
    public let port: Int

    public init(pid: Int32, command: String, port: Int, parentPID: Int32? = nil) {
        self.pid = pid
        self.parentPID = parentPID
        self.command = command
        self.port = port
    }

    /// `lsof -nP -iTCP -sTCP:LISTEN -FpRcn`: `p` starts a process, `R` names its parent, `c` names
    /// it, each `n` is an address ending in its port. A process listening on one port twice (IPv4
    /// and IPv6) is listed once.
    public static func parse(lsof output: String) -> [ListeningPort] {
        var ports: [ListeningPort] = []
        var pid: Int32?
        var parentPID: Int32?
        var command = ""
        for line in output.split(separator: "\n") {
            guard let tag = line.first else { continue }
            let value = String(line.dropFirst())
            switch tag {
            case "p": pid = Int32(value); parentPID = nil; command = ""
            case "R": parentPID = Int32(value)
            case "c": command = value
            case "n":
                guard let pid, let colon = value.lastIndex(of: ":"), let port = Int(value[value.index(after: colon)...]) else { continue }
                let entry = ListeningPort(pid: pid, command: command, port: port, parentPID: parentPID)
                if !ports.contains(entry) { ports.append(entry) }
            default: continue
            }
        }
        return ports.sorted { $0.port < $1.port }
    }

    /// `lsof -nP -a -d cwd -Fpn -p ...`: the directory each process runs from, by pid.
    public static func parse(lsofDirectories output: String) -> [Int32: String] {
        var directories: [Int32: String] = [:]
        var pid: Int32?
        for line in output.split(separator: "\n") {
            let value = String(line.dropFirst())
            switch line.first {
            case "p": pid = Int32(value)
            case "n": if let pid { directories[pid] = value }
            default: continue
            }
        }
        return directories
    }

    /// The directory as shown in a list: the home folder becomes `~`.
    public static func display(directory: String, home: String) -> String {
        if directory == home { return "~" }
        let prefix = home.hasSuffix("/") ? home : home + "/"
        return directory.hasPrefix(prefix) ? "~/" + directory.dropFirst(prefix.count) : directory
    }
}
