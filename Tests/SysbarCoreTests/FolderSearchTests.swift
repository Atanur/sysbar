import Foundation
import Testing
@testable import SysbarCore

@Suite struct CommandFolderFilterTests {
    @Test func slashOrTheFolderWordNarrowsToFoldersAndStripsThePrefix() {
        #expect(CommandFolderFilter.parse("/proj", toggleOn: false) == .init(text: "proj", foldersOnly: true))
        #expect(CommandFolderFilter.parse("  / my projects ", toggleOn: false) == .init(text: "my projects", foldersOnly: true))
        #expect(CommandFolderFilter.parse("folder:proj", toggleOn: false) == .init(text: "proj", foldersOnly: true))
        #expect(CommandFolderFilter.parse("Folder docs", toggleOn: false) == .init(text: "docs", foldersOnly: true))
        #expect(CommandFolderFilter.parse("folders:work", toggleOn: false) == .init(text: "work", foldersOnly: true))
        #expect(CommandFolderFilter.parse("/", toggleOn: false) == .init(text: "", foldersOnly: true))
    }

    @Test func theToggleKeepsFoldersOnlyForPlainText() {
        #expect(CommandFolderFilter.parse("proj", toggleOn: true) == .init(text: "proj", foldersOnly: true))
        #expect(CommandFolderFilter.parse("proj", toggleOn: false) == .init(text: "proj", foldersOnly: false))
        #expect(!CommandFolderFilter.hasPrefix("proj"))
        #expect(CommandFolderFilter.hasPrefix("/proj"))
        #expect(CommandFolderFilter.hasPrefix("FOLDER proj"))
    }
}

@Suite struct CommandFileFilterTests {
    private let standard = CommandFileSearchSettings.standard

    @Test func hiddenBuildAndDependencyFoldersAreAlwaysLeftOut() {
        #expect(CommandFileFilter.isSkipped("/Users/me/Projects/node_modules/foo", hidesLibrary: false, hidesPackageContents: false))
        #expect(CommandFileFilter.isSkipped("/Users/me/.git/config", hidesLibrary: false, hidesPackageContents: false))
        #expect(CommandFileFilter.isSkipped("/Users/me/Projects/build/app", hidesLibrary: false, hidesPackageContents: false))
        #expect(!CommandFileFilter.isSkipped("/Users/me/Projects", hidesLibrary: true, hidesPackageContents: true))
    }

    @Test func libraryAndPackageContentsFollowTheSettings() {
        #expect(CommandFileFilter.isSkipped("/Users/me/Library/Caches", hidesLibrary: true, hidesPackageContents: true))
        #expect(!CommandFileFilter.isSkipped("/Users/me/Library/Caches", hidesLibrary: false, hidesPackageContents: true))
        #expect(CommandFileFilter.isSkipped("/Applications/Xcode.app/Contents/Developer", hidesLibrary: true, hidesPackageContents: true))
        #expect(CommandFileFilter.isSkipped("/Users/me/Work/Foo.xcodeproj/project.pbxproj", hidesLibrary: false, hidesPackageContents: true))
        #expect(!CommandFileFilter.isSkipped("/Applications/Xcode.app/Contents/Developer", hidesLibrary: true, hidesPackageContents: false))
    }

    @Test func folderSearchAcceptsAnyNameMatchWhileFileSearchNeedsAWordStart() {
        let folder = "/Users/me/Documents/My Projects"
        let file = "/Users/me/Documents/My Projects/notes.txt"
        #expect(CommandFileFilter.isShown(folder, typed: "proj", foldersOnly: true, settings: standard))
        #expect(CommandFileFilter.isShown(folder, typed: "ects", foldersOnly: true, settings: standard))
        #expect(!CommandFileFilter.isShown(folder, typed: "xyz", foldersOnly: true, settings: standard))
        #expect(CommandFileFilter.isShown(file, typed: "notes", foldersOnly: false, settings: standard))
        #expect(!CommandFileFilter.isShown(file, typed: "tes", foldersOnly: false, settings: standard))
    }

    @Test func pinnedFoldersStayFirstInTheirPinnedOrder() {
        let paths = ["/Users/me/Projects", "/Users/me/Desktop", "/Users/me/Work"]
        let ordered = CommandFileFilter.pinnedFirst(paths, pinned: ["/Users/me/Work", "/Users/me/Projects"])
        #expect(ordered == ["/Users/me/Work", "/Users/me/Projects", "/Users/me/Desktop"])
        // A pinned folder that is not in the matches is not added.
        #expect(CommandFileFilter.pinnedFirst(paths, pinned: ["/Users/me/Missing"]) == paths)
    }
}

@Suite struct CommandFileSearchTests {
    @Test func folderModeAsksSpotlightForPublicFoldersOnly() {
        let folder = CommandFileSearch.predicate(typed: "doc", foldersOnly: true)
        #expect(folder.predicateFormat.contains("kMDItemContentType"))
        #expect(folder.predicateFormat.contains("public.folder"))
        #expect(folder.predicateFormat.contains("doc"))
        #expect(!folder.predicateFormat.contains("com.apple.application-bundle"))
    }

    @Test func fileModeLeavesOutApplicationBundles() {
        let files = CommandFileSearch.predicate(typed: "notes", foldersOnly: false)
        #expect(files.predicateFormat.contains("com.apple.application-bundle"))
        #expect(!files.predicateFormat.contains("public.folder"))
    }

    @Test func scopeIsTheHomeFolderOrTheEnteredFolder() {
        let home = CommandFileSearch.searchScopes(scope: nil)
        #expect(home.count == 1)
        #expect(home.first as? String == NSMetadataQueryUserHomeScope)
        let url = URL(fileURLWithPath: "/Users/me/Projects")
        let scoped = CommandFileSearch.searchScopes(scope: url)
        #expect(scoped.count == 1)
        #expect(scoped.first as? URL == url)
    }

    @Test func settingsClampAndDecodeLeniently() {
        #expect(CommandFileSearchSettings(maxResults: 0).maxResults == 1)
        #expect(CommandFileSearchSettings(maxResults: 99).maxResults == 30)
        #expect(CommandFileSearchSettings.standard == CommandFileSearchSettings(hidesLibrary: true, hidesPackageContents: true, maxResults: 8))
        let decoded = try? JSONDecoder().decode(CommandFileSearchSettings.self, from: Data("{}".utf8))
        #expect(decoded == .standard)
        var custom = CommandFileSearchSettings.standard
        custom.maxResults = 12
        custom.hidesLibrary = false
        let roundTrip = try? JSONDecoder().decode(CommandFileSearchSettings.self, from: JSONEncoder().encode(custom))
        #expect(roundTrip == custom)
    }
}

@Suite struct FinderSelectionAndMoveTests {
    @Test func parsesFinderPathsOnePerLine() {
        let output = "/Users/me/Desktop/a.txt\n/Users/me/Documents/b c.pdf\n\n"
        #expect(FinderSelection.parse(output) == ["/Users/me/Desktop/a.txt", "/Users/me/Documents/b c.pdf"])
        #expect(FinderSelection.parse("  \n ").isEmpty)
    }

    @Test func movesSelectedItemsAndLeavesCollisionsAndNestedMovesOut() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("FolderMove-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appendingPathComponent("Target", isDirectory: true)
        let nested = folder.appendingPathComponent("Nested", isDirectory: true)
        let source = root.appendingPathComponent("source.txt")
        let existing = folder.appendingPathComponent("clash.txt")
        let clash = root.appendingPathComponent("clash.txt")
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        try Data("a".utf8).write(to: source)
        try Data("old".utf8).write(to: existing)
        try Data("new".utf8).write(to: clash)

        let outcome = FolderMove.move([source, existing, clash, root.appendingPathComponent("missing")], into: folder)

        #expect(outcome.moved == [source.path])
        #expect(outcome.failed.contains(clash.path))
        #expect(outcome.failed.contains(root.appendingPathComponent("missing").path))
        #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent("source.txt").path))
        #expect(!FileManager.default.fileExists(atPath: source.path))
        // The existing file in the target was not replaced.
        #expect(try String(contentsOf: existing, encoding: .utf8) == "old")
        #expect(try String(contentsOf: clash, encoding: .utf8) == "new")
        // Moving a parent folder into its own child is refused.
        let nestedOutcome = FolderMove.move([root], into: nested)
        #expect(nestedOutcome.failed == [root.path])
        #expect(nestedOutcome.moved.isEmpty)
    }

    @Test func anItemAlreadyInTheFolderIsSkipped() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("FolderMove-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let item = root.appendingPathComponent("already.txt")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: item)
        let outcome = FolderMove.move([item], into: root)
        #expect(outcome == FolderMove.Outcome(moved: [], failed: [], skipped: [item.path]))
        #expect(FileManager.default.fileExists(atPath: item.path))
    }
}
