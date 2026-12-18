import AppKit
import SysbarCore

/// Files and folders whose names match, from Spotlight's index, newest used first. A search runs after
/// a short pause in typing, and only the latest one's results are kept. It can be narrowed to folders
/// only and to one folder's path.
@MainActor
final class FileSearch: NSObject {
    struct Request: Equatable {
        var text: String
        var foldersOnly: Bool
        var scope: URL?
        var settings: CommandFileSearchSettings
    }

    struct Result: Equatable {
        let url: URL
        let isFolder: Bool
    }

    /// How many of Spotlight's matches are looked through for each result shown.
    private static let scannedPerResult = 40
    private var query: NSMetadataQuery?
    private var pending: DispatchWorkItem?
    /// Where the search stands, for the line beside the search field.
    enum State: Equatable {
        case idle
        case searching
        case done(count: Int, milliseconds: Int)
    }

    /// The results found for the request last searched.
    private(set) var results: [Result] = []
    private(set) var request: Request?
    private(set) var state = State.idle
    private var startedAt = Date()
    var onChange: () -> Void = {}

    func search(_ request: Request) {
        pending?.cancel()
        var request = request
        let typed = request.text.trimmingCharacters(in: .whitespaces)
        request.text = typed
        let minimum = request.foldersOnly ? 1 : 2
        guard typed.count >= minimum else {
            stop()
            results = []
            self.request = request
            state = .idle
            return
        }
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.start(request) }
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

    private func start(_ request: Request) {
        stop()
        let query = NSMetadataQuery()
        query.predicate = CommandFileSearch.predicate(typed: request.text, foldersOnly: request.foldersOnly)
        query.searchScopes = CommandFileSearch.searchScopes(scope: request.scope)
        query.sortDescriptors = [NSSortDescriptor(key: NSMetadataItemLastUsedDateKey, ascending: false)]
        NotificationCenter.default.addObserver(self, selector: #selector(gathered), name: .NSMetadataQueryDidFinishGathering, object: query)
        self.query = query
        self.request = request
        startedAt = Date()
        state = .searching
        onChange()
        query.start()
    }

    @objc private func gathered(_ notification: Notification) {
        guard let query = notification.object as? NSMetadataQuery, query === self.query, let request else { return }
        query.disableUpdates()
        var found: [Result] = []
        let maxResults = request.settings.maxResults
        let scanned = max(300, maxResults * Self.scannedPerResult)
        for index in 0..<min(query.resultCount, scanned) where found.count < maxResults {
            guard let path = (query.result(at: index) as? NSMetadataItem)?.value(forAttribute: NSMetadataItemPathKey) as? String else { continue }
            let url = URL(fileURLWithPath: path)
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) else { continue }
            let isFolder = isDirectory.boolValue
            if request.foldersOnly, !isFolder { continue }
            guard CommandFileFilter.isShown(path, typed: request.text, foldersOnly: request.foldersOnly, settings: request.settings) else { continue }
            if request.settings.hidesPackageContents,
               (try? url.resourceValues(forKeys: [.isPackageKey]).isPackage) == true {
                continue
            }
            found.append(Result(url: url, isFolder: isFolder))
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
