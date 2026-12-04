import AppKit
import SysbarCore

/// Files whose names match, from Spotlight's index, newest used first. A search runs after a short
/// pause in typing, and only the latest one's results are kept.
@MainActor
final class FileSearch: NSObject {
    static let limit = 8
    /// How many of Spotlight's matches are looked through for the few shown.
    private static let scanned = 300
    /// Folders full of files nobody opens by name: build output, dependencies, app data.
    private static let skipped = [
        "/node_modules/", "/.git/", "/target/", "/build/", "/.build/", "/DerivedData/", "/Library/", "/Pods/", "/.venv/",
        "/venv/", "/__pycache__/", "/dist/", "/.cache/", "/vendor/",
    ]

    /// A file whose name has a word starting with what was typed, outside build and app-data folders.
    private static func isWorthShowing(_ path: String, typed: String) -> Bool {
        guard !skipped.contains(where: path.contains), !path.split(separator: "/").contains(where: { $0.hasPrefix(".") }) else { return false }
        let name = (path as NSString).lastPathComponent
        return (CommandMatch.score(typed, title: name) ?? 0) >= 600
    }
    private var query: NSMetadataQuery?
    private var pending: DispatchWorkItem?
    /// Where the search stands, for the line beside the search field.
    enum State: Equatable {
        case idle
        case searching
        case done(count: Int, milliseconds: Int)
    }

    /// The files found for the text last searched.
    private(set) var results: [URL] = []
    private(set) var searchedText = ""
    private(set) var state = State.idle
    private var startedAt = Date()
    var onChange: () -> Void = {}

    func search(_ text: String) {
        pending?.cancel()
        let typed = text.trimmingCharacters(in: .whitespaces)
        guard typed.count >= 2 else {
            stop()
            results = []
            searchedText = typed
            state = .idle
            return
        }
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.start(typed) }
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)
    }

    func stop() {
        pending?.cancel()
        query?.stop()
        if let query { NotificationCenter.default.removeObserver(self, name: .NSMetadataQueryDidFinishGathering, object: query) }
        query = nil
    }

    private func start(_ text: String) {
        stop()
        let query = NSMetadataQuery()
        query.predicate = NSPredicate(format: "kMDItemDisplayName LIKE[cd] %@ AND NOT (kMDItemContentType == 'com.apple.application-bundle')", "*\(text)*")
        query.searchScopes = [NSMetadataQueryUserHomeScope]
        query.sortDescriptors = [NSSortDescriptor(key: NSMetadataItemLastUsedDateKey, ascending: false)]
        NotificationCenter.default.addObserver(self, selector: #selector(gathered), name: .NSMetadataQueryDidFinishGathering, object: query)
        self.query = query
        searchedText = text
        startedAt = Date()
        state = .searching
        onChange()
        query.start()
    }

    @objc private func gathered(_ notification: Notification) {
        guard let query = notification.object as? NSMetadataQuery, query === self.query else { return }
        query.disableUpdates()
        let typed = searchedText
        var found: [URL] = []
        for index in 0..<min(query.resultCount, Self.scanned) where found.count < Self.limit {
            guard let path = (query.result(at: index) as? NSMetadataItem)?.value(forAttribute: NSMetadataItemPathKey) as? String,
                  Self.isWorthShowing(path, typed: typed)
            else { continue }
            found.append(URL(fileURLWithPath: path))
        }
        results = found
        state = .done(count: found.count, milliseconds: Int(Date().timeIntervalSince(startedAt) * 1_000))
        query.stop()
        onChange()
    }
}

/// Every emoji with its name, for ":heart" and the like.
enum EmojiCatalog {
    struct Emoji {
        let character: String
        let name: String
    }

    static let all: [Emoji] = {
        let ranges: [ClosedRange<UInt32>] = [
            0x1F300...0x1F5FF, 0x1F600...0x1F64F, 0x1F680...0x1F6FF, 0x1F900...0x1F9FF, 0x1FA70...0x1FAFF, 0x2600...0x27BF, 0x2B00...0x2BFF,
        ]
        return ranges.flatMap { $0 }.compactMap { value in
            guard let scalar = Unicode.Scalar(value), scalar.properties.isEmoji, let name = scalar.properties.name else { return nil }
            // Text-style symbols (❤, ☀) are asked for in colour with the emoji variation selector.
            let character = scalar.properties.isEmojiPresentation ? String(scalar) : String(scalar) + "\u{FE0F}"
            return Emoji(character: character, name: name.lowercased())
        }
    }()

    static func matching(_ text: String, limit: Int = 30) -> [Emoji] {
        let words = CommandMatch.folded(text).split(separator: " ").map(String.init)
        guard !words.isEmpty else { return Array(all.prefix(limit)) }
        let found = all.filter { emoji in words.allSatisfy { emoji.name.contains($0) } }
        // Whole-word matches first ("cat" before "category"), then the shortest names: "heart" before
        // "couple with heart".
        func wholeWord(_ emoji: Emoji) -> Bool { emoji.name.split(separator: " ").contains { words.contains(String($0)) } }
        let ordered = found.sorted { lhs, rhs in
            let left = wholeWord(lhs)
            let right = wholeWord(rhs)
            return left != right ? left : lhs.name.count < rhs.name.count
        }
        return Array(ordered.prefix(limit))
    }
}
