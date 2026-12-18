import AppKit
import SysbarCore

/// The rows each part of the command bar adds: those found by name, and those the typed text itself
/// makes (a sum, a conversion, a time, a web search).
@MainActor
enum CommandBarSources {
    // MARK: Found by name

    /// The rows that open a mode: Translate, Currency, the process and port lists, and Search Emoji.
    static func modeItems(preferences: Preferences, isOn: (CommandModule) -> Bool) -> [CommandItem] {
        var items: [CommandItem] = []
        if isOn(.translate) {
            items.append(CommandItem(
                id: "mode:translate", title: L("Translate"), subtitle: "Google Translate", icon: .symbol("character.bubble"),
                keywords: ["translate", "translation", "cevir", L("Translation")],
                action: .mode { TranslateMode(preferences: preferences, text: "") }
            ))
        }
        if isOn(.currency) {
            items.append(CommandItem(
                id: "mode:currency", title: L("Currency"), subtitle: L("Convert"), icon: .symbol("dollarsign.arrow.circlepath"),
                keywords: ["currency", "exchange", "doviz", "kur", L("Exchange rate")],
                action: .mode { CurrencyMode(request: nil) }
            ))
        }
        if isOn(.processes) {
            items.append(CommandItem(
                id: "mode:processes", title: L("Quit a Process"), subtitle: L("Processes"), icon: .symbol("xmark.octagon"),
                keywords: ["kill", "process", "force quit", L("Processes")], action: .mode { ProcessListMode(kind: .processes, preferences: preferences) }
            ))
        }
        if isOn(.ports) {
            items.append(CommandItem(
                id: "mode:ports", title: L("Listening Ports"), subtitle: L("Network"), icon: .symbol("network"),
                keywords: ["port", "ports", "lsof", "server"], action: .mode { ProcessListMode(kind: .ports, preferences: preferences) }
            ))
        }
        if isOn(.emoji) {
            items.append(CommandItem(
                id: "mode:emoji", title: L("Search Emoji"), subtitle: L("Type : and a name"), icon: .text("😀"),
                keywords: ["emoji", "smiley"], action: .search(":")
            ))
        }
        if isOn(.files) {
            items.append(CommandItem(
                id: "mode:folders", title: L("Search Folders"), subtitle: L("Folders"), icon: .symbol("folder"),
                keywords: ["folder", "folders", "directory", "dir", "klasor"], action: .search("/")
            ))
        }
        return items
    }

    static func snippetItems(_ snippets: [CommandSnippet]) -> [CommandItem] {
        snippets.map { snippet in
            CommandItem(
                id: "snippet:\(snippet.id.uuidString)", title: snippet.name.isEmpty ? snippet.keyword : snippet.name,
                subtitle: snippet.keyword.isEmpty ? L("Snippet") : L("Snippet · %@", snippet.keyword), icon: .symbol("text.quote"),
                keywords: [snippet.keyword], action: .type {
                    snippet.expanded(date: Date(), clipboard: NSPasteboard.general.string(forType: .string) ?? "")
                }, section: .snippets
            )
        }
    }

    /// Links without a query, opened by name; those with one are reached by keyword as typed.
    static func linkItems(_ custom: [QuickLink]) -> [CommandItem] {
        custom.filter { !$0.takesQuery }.compactMap { link in
            URL(string: link.template).map { url in
                CommandItem(
                    id: "link:\(link.id.uuidString)", title: link.name, subtitle: L("Link"), icon: .symbol("link"),
                    keywords: [link.keyword], action: .openURL(url), section: .web
                )
            }
        }
    }

    static func fileItem(_ url: URL, isFolder: Bool = false, foldersOnly: Bool = false) -> CommandItem {
        let folder = url.deletingLastPathComponent().path.replacingOccurrences(of: NSHomeDirectory(), with: "~")
        return CommandItem(
            id: isFolder ? "folder:\(url.path)" : "file:\(url.path)",
            title: FileManager.default.displayName(atPath: url.path), subtitle: folder,
            icon: .file(url), action: .open(url), counts: isFolder,
            section: foldersOnly ? .folders : .files, isFolder: isFolder
        )
    }

    static func webSearchItem(_ query: String) -> CommandItem {
        let google = QuickLink.builtIn[0]
        let text = query.trimmingCharacters(in: .whitespaces)
        return CommandItem(
            id: "typed:web", title: L("Search Google for “%@”", text), subtitle: L("Web"), icon: .symbol("magnifyingglass"),
            action: google.url(for: text).map { .openURL($0) } ?? .copy(text), counts: false, section: .web
        )
    }

    // MARK: Made from what is typed

    static func typedItems(
        for query: String, preferences: Preferences, isOn: (CommandModule) -> Bool,
        startCountdown: ((TimeInterval) -> Void)?, onRates: @escaping () -> Void
    ) -> [CommandItem] {
        let text = query.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return [] }
        if text.hasPrefix(":") {
            return isOn(.emoji) ? emojiItems(String(text.dropFirst())) : []
        }
        var items: [CommandItem] = []
        if isOn(.calculator), let value = CommandCalculator.evaluate(text) {
            let result = number(value)
            items.append(CommandItem(
                id: "typed:sum", title: result, subtitle: L("Result · Return copies it"), icon: .symbol("equal.square"),
                action: .copy(result), counts: false, section: .results
            ))
        }
        if isOn(.units), let conversion = CommandUnits.parse(text) {
            items.append(unitItem(conversion))
        }
        if isOn(.currency), let request = CommandCurrency.parse(text, home: CurrencyRatesStore.home) {
            items.append(currencyItem(request, onRates: onRates))
        }
        if isOn(.timeZones), let zone = CommandTimeZones.match(text) {
            items.append(timeItem(zone))
        }
        if preferences.colorPickerEnabled, let color = ColorValue.parse(text) {
            items += colorItems(color)
        }
        if let startCountdown, isOn(.sysbar), let seconds = CommandDuration.parse(text) {
            items.append(CommandItem(
                id: "typed:countdown", title: L("Start a %@ countdown", TimerController.length(seconds)), subtitle: L("Timers"),
                icon: .symbol("timer"), action: .perform { startCountdown(seconds) }, counts: false, section: .results
            ))
        }
        if isOn(.web), let (link, words) = QuickLink.match(text, in: QuickLink.builtIn + preferences.commandBarQuickLinks),
           let url = link.url(for: words) {
            items.append(CommandItem(
                id: "typed:link", title: L("Search %1$@ for “%2$@”", link.name, words), subtitle: L("Web"),
                icon: .symbol("magnifyingglass"), action: .openURL(url), counts: false, section: .web
            ))
        }
        items += commandWordItems(text, preferences: preferences, isOn: isOn)
        return items
    }

    /// "translate hello", "kill node", "port 3000": a mode opened with the rest of the text in it.
    private static func commandWordItems(_ text: String, preferences: Preferences, isOn: (CommandModule) -> Bool) -> [CommandItem] {
        guard let space = text.firstIndex(of: " ") else { return [] }
        let word = CommandMatch.folded(String(text[..<space]))
        let rest = text[space...].trimmingCharacters(in: .whitespaces)
        guard !rest.isEmpty else { return [] }
        if isOn(.translate), ["translate", "cevir", "tr", "ceviri"].contains(word) {
            return [CommandItem(
                id: "typed:translate", title: L("Translate “%@”", rest), subtitle: "Google Translate", icon: .symbol("character.bubble"),
                action: .mode { TranslateMode(preferences: preferences, text: rest) }, counts: false, section: .results
            )]
        }
        if isOn(.ports), let port = CommandPortKill.parse(text) {
            return [CommandItem(
                id: "typed:killPort", title: L("Kill the process on port %@", "\(port)"), subtitle: L("Ports"),
                icon: .symbol("network"),
                action: .mode { ProcessListMode(kind: .ports, preferences: preferences, filter: "\(port)", pendingKillPort: port) },
                counts: false, section: .results
            )]
        }
        if isOn(.processes), ["kill", "quit"].contains(word) {
            return [CommandItem(
                id: "typed:kill", title: L("Quit processes matching “%@”", rest), subtitle: L("Processes"), icon: .symbol("xmark.octagon"),
                action: .mode { ProcessListMode(kind: .processes, preferences: preferences, filter: rest) }, counts: false, section: .results
            )]
        }
        if isOn(.ports), ["port", "ports"].contains(word) {
            return [CommandItem(
                id: "typed:port", title: L("Show port %@", rest), subtitle: L("Network"), icon: .symbol("network"),
                action: .mode { ProcessListMode(kind: .ports, preferences: preferences, filter: rest) }, counts: false, section: .results
            )]
        }
        return []
    }

    private static func emojiItems(_ name: String) -> [CommandItem] {
        EmojiCatalog.matching(name).map { emoji in
            CommandItem(
                id: "emoji:\(emoji.character)", title: emoji.name.capitalized, subtitle: L("Emoji"), icon: .text(emoji.character),
                action: .type { emoji.character }, counts: false, section: .emoji
            )
        }
    }

    private static func unitItem(_ conversion: CommandUnits.Conversion) -> CommandItem {
        let formatter = MeasurementFormatter()
        formatter.locale = appLocale
        formatter.unitOptions = .providedUnit
        formatter.unitStyle = .medium
        formatter.numberFormatter.maximumFractionDigits = 4
        let from = formatter.string(from: Measurement(value: conversion.value, unit: conversion.from))
        let to = formatter.string(from: Measurement(value: conversion.result, unit: conversion.to))
        return CommandItem(
            id: "typed:units", title: to, subtitle: L("%@ · Return copies the number", from), icon: .symbol("ruler"),
            action: .copy(number(conversion.result)), counts: false, section: .results
        )
    }

    private static func currencyItem(_ request: CommandCurrency.Request, onRates: @escaping () -> Void) -> CommandItem {
        let store = CurrencyRatesStore.shared
        let converted = store.rates?.convert(request.amount, from: request.from, to: request.to)
        if store.rates == nil {
            // Asked for once; the row fills in when they come.
            Task { if await store.current() != nil { onRates() } }
        }
        let from = CurrencyRatesStore.format(request.amount, request.from)
        return CommandItem(
            id: "typed:currency",
            title: converted.map { CurrencyRatesStore.format($0, request.to) } ?? L("%1$@ in %2$@", from, request.to),
            subtitle: converted == nil ? L("Loading rates…") : L("%@ · Return opens Currency", from),
            icon: .symbol("dollarsign.arrow.circlepath"), action: .mode { CurrencyMode(request: request) }, counts: false, section: .results
        )
    }

    /// A color typed or pasted into the bar, in every format, each row copying its own text.
    private static func colorItems(_ color: ColorValue) -> [CommandItem] {
        ColorFormat.allCases.map { format in
            let value = color.formatted(as: format)
            return CommandItem(
                id: "typed:color:\(format.rawValue)", title: value,
                subtitle: "\(format.title) · \(L("Color"))", icon: .symbol("eyedropper"),
                action: .copy(value), counts: false, section: .results
            )
        }
    }

    private static func timeItem(_ zone: TimeZone) -> CommandItem {
        let formatter = DateFormatter()
        formatter.locale = appLocale
        formatter.timeZone = zone
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        let time = formatter.string(from: Date())
        formatter.dateFormat = DateFormatter.dateFormat(fromTemplate: "EEEEdMMMM", options: 0, locale: appLocale)
        let city = zone.identifier.split(separator: "/").last.map { $0.replacingOccurrences(of: "_", with: " ") } ?? zone.identifier
        return CommandItem(
            id: "typed:time", title: "\(time) · \(city)", subtitle: formatter.string(from: Date()), icon: .symbol("globe"),
            action: .copy(time), counts: false, section: .results
        )
    }

    private static var appLocale: Locale { Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en") }

    static func number(_ value: Double) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = false
        formatter.maximumFractionDigits = 10
        formatter.locale = appLocale
        return formatter.string(from: NSNumber(value: value)) ?? "\(value)"
    }
}
