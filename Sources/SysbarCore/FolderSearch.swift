import Foundation

/// Settings for finding files and folders by name.
public struct CommandFileSearchSettings: Codable, Equatable, Sendable {
    public var hidesLibrary: Bool
    public var hidesPackageContents: Bool
    public var maxResults: Int

    public static let maxResultsRange = 1...30
    public static let defaultMaxResults = 8
    public static let standard = CommandFileSearchSettings()

    public init(hidesLibrary: Bool = true, hidesPackageContents: Bool = true, maxResults: Int = defaultMaxResults) {
        self.hidesLibrary = hidesLibrary
        self.hidesPackageContents = hidesPackageContents
        self.maxResults = Self.clamped(maxResults)
    }

    public static func clamped(_ value: Int) -> Int {
        min(max(value, maxResultsRange.lowerBound), maxResultsRange.upperBound)
    }

    private enum CodingKeys: String, CodingKey { case hidesLibrary, hidesPackageContents, maxResults }

    /// Lenient: a stored value that is missing or out of range falls back to the standard, never crashes.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let standard = Self.standard
        self.init(
            hidesLibrary: (try? container.decode(Bool.self, forKey: .hidesLibrary)) ?? standard.hidesLibrary,
            hidesPackageContents: (try? container.decode(Bool.self, forKey: .hidesPackageContents)) ?? standard.hidesPackageContents,
            maxResults: (try? container.decode(Int.self, forKey: .maxResults)) ?? standard.maxResults
        )
    }
}

/// The prefix or toggle that narrows file search to folders only.
public enum CommandFolderFilter {
    public static let prefix = "/"
    private static let wordPrefixes = ["folders:", "folder:", "folders ", "folder "]

    public struct Parsed: Equatable, Sendable {
        public let text: String
        public let foldersOnly: Bool

        public init(text: String, foldersOnly: Bool) {
            self.text = text
            self.foldersOnly = foldersOnly
        }
    }

    /// Whether the text itself asks for folders only, regardless of the toggle.
    public static func hasPrefix(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix(prefix) { return true }
        let folded = CommandMatch.folded(trimmed)
        return wordPrefixes.contains { folded.hasPrefix($0) }
    }

    /// The text to search for, and whether only folders are wanted. The prefix is taken off, and the
    /// toggle keeps folders-only on for whatever is typed.
    public static func parse(_ raw: String, toggleOn: Bool) -> Parsed {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix(prefix) {
            return Parsed(text: String(trimmed.dropFirst()).trimmingCharacters(in: .whitespaces), foldersOnly: true)
        }
        let folded = CommandMatch.folded(trimmed)
        for word in wordPrefixes where folded.hasPrefix(word) {
            let rest = trimmed.dropFirst(word.count)
            return Parsed(text: rest.trimmingCharacters(in: .whitespaces), foldersOnly: true)
        }
        return Parsed(text: trimmed, foldersOnly: toggleOn)
    }
}

/// What file and folder search leaves out and what names it accepts.
public enum CommandFileFilter {
    /// Build output, dependencies and caches nobody opens by name.
    private static let skippedFolders = [
        "/node_modules/", "/.git/", "/target/", "/build/", "/.build/", "/DerivedData/", "/Pods/", "/.venv/",
        "/venv/", "/__pycache__/", "/dist/", "/.cache/", "/vendor/",
    ]

    /// Bundles whose insides are package contents, not folders a person browses.
    public static let packageExtensions: Set<String> = [
        "app", "appex", "bundle", "dsym", "framework", "kext", "lproj", "mdimporter", "nib", "pkg", "playground",
        "plugin", "prefpane", "qlgenerator", "rtfd", "saver", "service", "storyboardc", "workflow", "xcassets",
        "xcodeproj", "xcworkspace", "xpc",
    ]

    /// Hidden paths, build output, and optionally Library and package contents.
    public static func isSkipped(_ path: String, hidesLibrary: Bool, hidesPackageContents: Bool) -> Bool {
        let components = path.split(separator: "/").map(String.init)
        guard !components.isEmpty else { return true }
        if components.contains(where: { $0.hasPrefix(".") }) { return true }
        let wrapped = "/" + components.joined(separator: "/") + "/"
        if skippedFolders.contains(where: wrapped.contains) { return true }
        if hidesLibrary, components.contains("Library") { return true }
        if hidesPackageContents {
            if components.contains(where: { packageExtensions.contains(($0 as NSString).pathExtension.lowercased()) }) { return true }
        }
        return false
    }

    /// Whether a Spotlight result is worth showing: its name matches what was typed, with the same
    /// word-start rule as files for ordinary search and any name match for folder search.
    public static func isShown(_ path: String, typed: String, foldersOnly: Bool, settings: CommandFileSearchSettings) -> Bool {
        guard !isSkipped(path, hidesLibrary: settings.hidesLibrary, hidesPackageContents: settings.hidesPackageContents) else { return false }
        let name = (path as NSString).lastPathComponent
        guard let score = CommandMatch.score(typed, title: name) else { return false }
        return foldersOnly ? true : score >= 600
    }

    /// Pinned folders first, in the order pinned, then the matches in the order given (last used first).
    public static func pinnedFirst(_ paths: [String], pinned: [String]) -> [String] {
        let found = Set(paths)
        var ordered = pinned.filter { found.contains($0) }
        var seen = Set(ordered)
        for path in paths where !seen.contains(path) && !pinned.contains(path) {
            ordered.append(path)
            seen.insert(path)
        }
        return ordered
    }
}

/// The Spotlight query and limits for file and folder search.
public enum CommandFileSearch {
    public static func predicate(typed: String, foldersOnly: Bool) -> NSPredicate {
        let name = NSPredicate(format: "kMDItemDisplayName LIKE[cd] %@", "*\(typed)*")
        let kind: NSPredicate = foldersOnly
            ? NSPredicate(format: "kMDItemContentType == %@", "public.folder")
            : NSPredicate(format: "NOT (kMDItemContentType == %@)", "com.apple.application-bundle")
        return NSCompoundPredicate(andPredicateWithSubpredicates: [name, kind])
    }

    /// The home folder, or the one folder being searched inside.
    public static func searchScopes(scope: URL?) -> [Any] {
        if let scope { return [scope] }
        return [NSMetadataQueryUserHomeScope]
    }
}

/// The POSIX paths Finder says are selected.
public enum FinderSelection {
    public static func parse(_ output: String) -> [String] {
        output.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }
}

/// Moves what Finder had selected into a folder, without overwriting anything or moving a folder into itself.
public enum FolderMove {
    public struct Outcome: Equatable, Sendable {
        public let moved: [String]
        public let failed: [String]
        public let skipped: [String]

        public init(moved: [String] = [], failed: [String] = [], skipped: [String] = []) {
            self.moved = moved
            self.failed = failed
            self.skipped = skipped
        }
    }

    public static func move(_ sources: [URL], into folder: URL) -> Outcome {
        let fileManager = FileManager.default
        let folderPath = folder.standardizedFileURL.path
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: folderPath, isDirectory: &isDirectory), isDirectory.boolValue else {
            return Outcome(failed: sources.map(\.path))
        }
        var moved: [String] = []
        var failed: [String] = []
        var skipped: [String] = []
        for source in sources {
            let sourcePath = source.standardizedFileURL.path
            let destinationPath = folder.appendingPathComponent(source.lastPathComponent).standardizedFileURL.path
            if sourcePath == folderPath || sourcePath == destinationPath {
                skipped.append(sourcePath)
                continue
            }
            // A folder cannot go inside itself or one of its own descendants.
            if folderPath.hasPrefix(sourcePath + "/") {
                failed.append(sourcePath)
                continue
            }
            var sourceIsDirectory: ObjCBool = false
            guard fileManager.fileExists(atPath: sourcePath, isDirectory: &sourceIsDirectory) else {
                failed.append(sourcePath)
                continue
            }
            guard !fileManager.fileExists(atPath: destinationPath) else {
                failed.append(sourcePath)
                continue
            }
            do {
                try fileManager.moveItem(atPath: sourcePath, toPath: destinationPath)
                moved.append(sourcePath)
            } catch {
                failed.append(sourcePath)
            }
        }
        return Outcome(moved: moved, failed: failed, skipped: skipped)
    }
}
