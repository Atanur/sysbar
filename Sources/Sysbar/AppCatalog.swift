import AppKit
import CoreServices
import os

/// The apps the command bar can open: those in the Applications folders, found off the main thread
/// and looked for again when the list is older than a few minutes.
@MainActor
final class AppCatalog {
    struct App: Sendable {
        let url: URL
        let name: String
        let bundleID: String?
        /// How many times it has been opened, as Spotlight counts.
        let uses: Int
    }

    private static let staleAfter: TimeInterval = 300
    nonisolated private static let log = Logger(subsystem: "com.atanur.sysbar", category: "command-bar")

    private(set) var apps: [App] = []
    private var scannedAt: Date?
    private var scanning = false
    /// Called on the main thread when a fresh list is in.
    var onChange: () -> Void = {}

    func refreshIfStale() {
        guard !scanning, scannedAt.map({ Date().timeIntervalSince($0) > Self.staleAfter }) ?? true else { return }
        scanning = true
        Task.detached(priority: .userInitiated) {
            let found = Self.scan()
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.apps = found
                self.scannedAt = Date()
                self.scanning = false
                self.onChange()
            }
        }
    }

    private nonisolated static var folders: [URL] {
        let manager = FileManager.default
        return [
            URL(fileURLWithPath: "/Applications"),
            URL(fileURLWithPath: "/System/Applications"),
            URL(fileURLWithPath: "/System/Library/CoreServices/Applications"),
            manager.homeDirectoryForCurrentUser.appendingPathComponent("Applications"),
        ]
    }

    /// Apps two folders deep at most (Utilities, a vendor's folder), each once, Finder added.
    private nonisolated static func scan() -> [App] {
        let manager = FileManager.default
        var seen = Set<String>()
        var found: [App] = []
        func add(_ url: URL) {
            let path = url.resolvingSymlinksInPath().path
            guard seen.insert(path).inserted else { return }
            let bundle = Bundle(url: url)
            var name = manager.displayName(atPath: url.path)
            if name.hasSuffix(".app") { name.removeLast(4) }
            let item: MDItem? = MDItemCreateWithURL(nil, url as CFURL)
            // Spotlight's count of launches; not in the SDK's headers, so asked for by name.
            let uses = item.flatMap { MDItemCopyAttribute($0, "kMDItemUseCount" as CFString) as? Int } ?? 0
            found.append(App(url: url, name: name, bundleID: bundle?.bundleIdentifier, uses: uses))
        }
        for folder in folders {
            // Links to apps (Safari lives in a cryptex, linked from /Applications) are not walked into below.
            let names = (try? manager.contentsOfDirectory(atPath: folder.path)) ?? []
            names.filter { $0.hasSuffix(".app") }.forEach { add(folder.appendingPathComponent($0)) }
            guard let enumerator = manager.enumerator(
                at: folder, includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles, .skipsPackageDescendants],
                errorHandler: { url, error in
                    log.debug("Skipped \(url.path, privacy: .public): \(error.localizedDescription, privacy: .public)")
                    return true
                }
            ) else { continue }
            for case let url as URL in enumerator {
                if url.pathExtension == "app" {
                    add(url)
                } else if enumerator.level >= 2 {
                    enumerator.skipDescendants()
                }
            }
        }
        add(URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app"))
        return found
    }
}
