import CoreGraphics
import Testing
@testable import SysbarCore

@Suite struct ArrangeGapTests {
    /// A 1200 × 800 visible area starting at (0, 0), in AppKit's coordinates (y grows upward).
    private let screen = CGRect(x: 0, y: 0, width: 1200, height: 800)
    private let window = CGRect(x: 100, y: 100, width: 500, height: 400)

    @Test func maximizeLeavesTheGapAllRound() {
        #expect(ArrangePlacement.maximize.frame(for: window, in: screen, gap: 10) == CGRect(x: 10, y: 10, width: 1180, height: 780))
    }

    @Test func halvesSideBySideLeaveOneWholeGapBetweenThem() throws {
        let left = try #require(ArrangePlacement.leftHalf.frame(for: window, in: screen, gap: 10))
        let right = try #require(ArrangePlacement.rightHalf.frame(for: window, in: screen, gap: 10))
        #expect(left == CGRect(x: 10, y: 10, width: 585, height: 780))
        #expect(right.minX - left.maxX == 10)
        #expect(right.maxX == 1190)
    }

    @Test func aHalfWithAGapStillCyclesToTwoThirds() throws {
        let half = try #require(ArrangePlacement.leftHalf.frame(for: window, in: screen, gap: 10))
        let twoThirds = try #require(ArrangePlacement.leftHalf.frame(for: half, in: screen, gap: 10))
        #expect(twoThirds == CGRect(x: 10, y: 10, width: 785, height: 780))
    }

    @Test func centerIsLeftAsItIsAndNoGapChangesNothing() {
        #expect(ArrangePlacement.center.frame(for: window, in: screen, gap: 20) == CGRect(x: 350, y: 200, width: 500, height: 400))
        #expect(ArrangePlacement.topLeft.frame(for: window, in: screen, gap: 0) == CGRect(x: 0, y: 400, width: 600, height: 400))
    }

    @Test func theGapIsKeptWithinItsRange() {
        #expect(ArrangeGap.clamped(-5) == 0)
        #expect(ArrangeGap.clamped(12) == 12)
        #expect(ArrangeGap.clamped(90) == 40)
    }
}

@Suite struct ArrangeTilingTests {
    private let screen = CGRect(x: 0, y: 0, width: 1200, height: 800)

    @Test func fourWindowsMakeTwoByTwoFromTheTopLeft() {
        let frames = ArrangeTiling.grid(count: 4, in: screen)
        #expect(frames == [
            CGRect(x: 0, y: 400, width: 600, height: 400), CGRect(x: 600, y: 400, width: 600, height: 400),
            CGRect(x: 0, y: 0, width: 600, height: 400), CGRect(x: 600, y: 0, width: 600, height: 400),
        ])
    }

    @Test func aShortLastRowSharesItsWidth() {
        let frames = ArrangeTiling.grid(count: 3, in: screen)
        #expect(frames[2] == CGRect(x: 0, y: 0, width: 1200, height: 400))
        let five = ArrangeTiling.grid(count: 5, in: screen)
        #expect(five[3] == CGRect(x: 0, y: 0, width: 600, height: 400))
        #expect(five[4] == CGRect(x: 600, y: 0, width: 600, height: 400))
    }

    @Test func columnsAndRowsSplitTheScreenEvenly() {
        #expect(ArrangeTiling.columns(count: 3, in: screen).map(\.width) == [400, 400, 400])
        #expect(ArrangeTiling.rows(count: 2, in: screen) == [
            CGRect(x: 0, y: 400, width: 1200, height: 400), CGRect(x: 0, y: 0, width: 1200, height: 400),
        ])
    }

    @Test func tilesWithAGapLeaveTheSameRoomEverywhere() {
        let frames = ArrangeTiling.columns(count: 3, in: screen, gap: 12)
        #expect(frames.first?.minX == 12)
        #expect(frames.last?.maxX == 1188)
        #expect(frames[1].minX - frames[0].maxX == 12)
        #expect(frames.allSatisfy { $0.minY == 12 && $0.maxY == 788 })
    }

    @Test func aCascadePutsTheFrontWindowFurthestDownAndRight() {
        let frames = ArrangeTiling.cascade(count: 3, in: screen)
        #expect(frames[2] == CGRect(x: 0, y: 267, width: 800, height: 533))
        #expect(frames[1].minX - frames[2].minX == 32)
        #expect(frames[0].minX - frames[1].minX == 32)
        #expect(frames[0].maxY == frames[2].maxY - 64)
    }

    @Test func nothingToTileGivesNothing() {
        #expect(ArrangeTiling.grid(count: 0, in: screen).isEmpty)
        #expect(ArrangeTiling.cascade(count: 0, in: screen).isEmpty)
    }

    @Test func theNewPlacementsHaveTheirOwnGroupsAndShortcuts() {
        #expect(ArrangePlacement.tileGrid.group == .tiling)
        #expect(ArrangePlacement.restoreLayout.group == .layouts)
        #expect(ArrangePlacement.tileGrid.frame(for: .zero, in: screen) == nil)
        let shortcuts = ArrangePlacement.allCases.map { $0.defaultShortcut() }
        #expect(Set(shortcuts.map { "\($0.keyCode)-\($0.modifiers)" }).count == shortcuts.count)
    }
}

@Suite struct SavedLayoutTests {
    private let left = CGRect(x: 0, y: 0, width: 600, height: 800)
    private let right = CGRect(x: 600, y: 0, width: 600, height: 800)

    @Test func windowsGoBackByTitleFirstThenInOrder() {
        let layout = SavedLayout(displays: "a", windows: [
            SavedWindow(app: "safari", title: "News", frame: left),
            SavedWindow(app: "safari", title: "Mail", frame: right),
            SavedWindow(app: "notes", title: "", frame: right),
        ])
        let placed = layout.placements(for: [
            (app: "safari", title: "Mail"), (app: "safari", title: "Renamed"), (app: "notes", title: "List"), (app: "music", title: ""),
        ])
        #expect(placed == [0: right, 1: left, 2: right])
    }

    @Test func theDisplaysKeyIgnoresTheirOrder() {
        let main = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let side = CGRect(x: 1512, y: 0, width: 1920, height: 1080)
        #expect(SavedLayout.key(for: [main, side]) == SavedLayout.key(for: [side, main]))
        #expect(SavedLayout.key(for: [main]) != SavedLayout.key(for: [main, side]))
    }
}
