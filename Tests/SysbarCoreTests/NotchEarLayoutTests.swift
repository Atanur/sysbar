import CoreGraphics
import Foundation
import Testing
@testable import SysbarCore

@Suite struct NotchEarLayoutTests {
    private let everything = Set(NotchItem.allCases)

    private let tabs: Set<NotchItem> = [.system, .stash, .clipboard, .timer]
    private let everyTab: Set<NotchItem> = [.system, .temperature, .keepAwake, .stash, .clipboard, .timer, .agentUsage, .keyboardLight, .extensions]
    private let defaultRight: [NotchItem] = [.temperature, .keepAwake, .stash, .clipboard, .timer, .agentUsage, .keyboardLight, .extensions, .switcher, .commandBar, .arrange]

    @Test func theStandardLayoutHasTheReadoutsLeftAndTheFeatureIconsRight() {
        let layout = NotchEarLayout.standard
        #expect(layout.left == [.system, .meetings, .dictation])
        #expect(layout.right == defaultRight)
        #expect(layout.whenOpen.isEmpty)
        #expect(layout.ears(available: everything, open: false) == (left: [.system], right: [.stash, .clipboard, .timer, .extensions]))
    }

    @Test func eachItemShowsByDefaultAsBefore() {
        let layout = NotchEarLayout.standard
        #expect(layout.visibility(of: .stash) == .always)
        #expect(layout.visibility(of: .keepAwake) == .activeOrOpen)
        #expect(layout.visibility(of: .dictation) == .whileActive)
        #expect(layout.visibility(of: .commandBar) == .hidden)
        let active: Set<NotchItem> = [.keepAwake, .dictation]
        #expect(layout.ears(available: everything, active: active, open: false).right == [.keepAwake, .stash, .clipboard, .timer, .extensions])
        #expect(layout.ears(available: everything, active: active, open: false).left == [.system, .dictation])
        // Open, the fans' and keep awake's tabs are there whether or not they apply.
        #expect(layout.ears(available: everything, open: true).right == [.temperature, .keepAwake, .stash, .clipboard, .timer, .agentUsage, .keyboardLight, .extensions])
        #expect(Set(NotchItem.allCases.filter { $0.kind == .tab }) == everyTab)
    }

    @Test func aRunningTimerOrAFilledStashCanBeTheReasonTheyShowClosed() {
        for item in [NotchItem.timer, .stash] {
            #expect(item.visibilities == [.always, .activeOrOpen, .whenOpen])
            let layout = NotchEarLayout.standard.setting(item, to: .activeOrOpen)
            #expect(layout.visibility(of: item) == .activeOrOpen)
            #expect(layout.shows(item, available: true, active: true, open: false))
            #expect(!layout.shows(item, available: true, active: false, open: false))
            #expect(layout.shows(item, available: true, active: false, open: true))
        }
    }

    @Test func everyVisibilityDecidesBothStates() {
        let item = NotchItem.keepAwake
        func shown(_ visibility: NotchVisibility, active: Bool, open: Bool) -> Bool {
            NotchEarLayout.standard.setting(item, to: visibility).shows(item, available: true, active: active, open: open)
        }
        #expect(shown(.always, active: false, open: false))
        #expect(shown(.activeOrOpen, active: true, open: false) && shown(.activeOrOpen, active: false, open: true))
        #expect(!shown(.activeOrOpen, active: false, open: false))
        #expect(!shown(.whenOpen, active: true, open: false) && shown(.whenOpen, active: false, open: true))
        let launcher = NotchEarLayout.standard.setting(.arrange, to: .hidden)
        #expect(!launcher.shows(.arrange, available: true, active: true, open: true))
        let recording = NotchEarLayout.standard
        #expect(recording.shows(.dictation, available: true, active: true, open: false))
        #expect(!recording.shows(.dictation, available: true, active: false, open: true))
        #expect(!NotchEarLayout.standard.shows(.stash, available: false, active: true, open: true))
    }

    @Test func aVisibilityAnItemDoesNotOfferIsRefused() {
        let layout = NotchEarLayout.standard
        #expect(layout.setting(.stash, to: .hidden) == layout)
        #expect(layout.setting(.dictation, to: .always) == layout)
        #expect(layout.setting(.switcher, to: .whileActive) == layout)
        // The fans and keep awake are tabs now, so they are always on the open island.
        #expect(layout.setting(.keepAwake, to: .hidden) == layout)
        #expect(layout.setting(.temperature, to: .whileActive) == layout)
        for item in NotchItem.allCases {
            #expect(item.visibilities.contains(item.defaultVisibility))
            // A tab is the way to its page, so it cannot be hidden; Agent usage may be, as the Command Bar opens it too.
            if item.kind == .tab, item != .agentUsage { #expect(!item.visibilities.contains(.hidden)) }
        }
    }

    @Test func aLauncherCanBeShownAndMoved() {
        let layout = NotchEarLayout.standard.setting(.commandBar, to: .always).moving(.commandBar, to: .left, at: 0)
        #expect(layout.left.first == .commandBar)
        #expect(layout.ears(available: everything, open: false).left == [.commandBar, .system])
        #expect(layout.setting(.commandBar, to: .hidden).ears(available: everything, open: true).left == [.system])
    }

    @Test func duplicatesAreDroppedAndTheFirstPlaceWins() {
        let layout = NotchEarLayout(left: [.stash, .stash, .clipboard], right: [.clipboard, .stash])
        #expect(layout.left == [.system, .stash, .clipboard, .meetings, .dictation])
        #expect(layout.right == [.temperature, .keepAwake, .timer, .agentUsage, .keyboardLight, .extensions, .switcher, .commandBar, .arrange])
        #expect(Set(layout.left + layout.right) == everything)
        #expect((layout.left + layout.right).count == everything.count)
    }

    @Test func anEmptyLayoutBecomesTheStandardOne() {
        #expect(NotchEarLayout(left: [], right: []) == .standard)
    }

    @Test func aMissingItemGoesToItsDefaultPlace() {
        let layout = NotchEarLayout(left: [.stash], right: [])
        #expect(layout.left == [.system, .stash, .meetings, .dictation])
        #expect(layout.right == [.temperature, .keepAwake, .clipboard, .timer, .agentUsage, .keyboardLight, .extensions, .switcher, .commandBar, .arrange])
        // A layout from before the glyphs were items: they go by the notch, the launchers last.
        let old = NotchEarLayout(left: [.system], right: [.timer, .stash, .clipboard])
        #expect(old.right == [.temperature, .keepAwake, .timer, .stash, .clipboard, .agentUsage, .keyboardLight, .extensions, .switcher, .commandBar, .arrange])
    }

    @Test func movingAnItemAcrossKeepsEveryItemOnce() {
        let moved = NotchEarLayout.standard.moving(.stash, to: .left, at: 0)
        #expect(moved.left == [.stash, .system, .meetings, .dictation])
        #expect(!moved.right.contains(.stash))
        let end = moved.moving(.stash, to: .right)
        #expect(end.right.last == .stash)
    }

    @Test func anEarMayBeLeftEmpty() {
        var layout = NotchEarLayout.standard
        for item in layout.left { layout = layout.moving(item, to: .right, at: 0) }
        #expect(layout.left.isEmpty)
        #expect(layout.right.count == NotchItem.allCases.count)
    }

    @Test func shiftingStaysInsideTheEar() {
        let layout = NotchEarLayout.standard
        #expect(layout.shifting(.clipboard, by: -1).right == [.temperature, .keepAwake, .clipboard, .stash, .timer, .agentUsage, .keyboardLight, .extensions, .switcher, .commandBar, .arrange])
        #expect(layout.shifting(.temperature, by: -1) == layout)
        #expect(layout.shifting(.arrange, by: 1) == layout)
    }

    @Test func droppingOneRowOnAnotherPutsItBeforeIt() {
        let layout = NotchEarLayout.standard
        #expect(layout.moving(.clipboard, before: .stash).right.prefix(4) == [.temperature, .keepAwake, .clipboard, .stash])
        #expect(layout.moving(.system, before: .clipboard).right.prefix(5) == [.temperature, .keepAwake, .stash, .system, .clipboard])
        #expect(layout.moving(.stash, before: .stash) == layout)
    }

    @Test func anItemShownOnlyWhenOpenLeavesTheClosedIsland() {
        let layout = NotchEarLayout.standard.setting(.clipboard, to: .whenOpen)
        #expect(layout.visibility(of: .clipboard) == .whenOpen)
        #expect(layout.ears(available: tabs, open: false).right == [.stash, .timer])
        #expect(layout.ears(available: tabs, open: true).right == [.stash, .clipboard, .timer])
        #expect(layout.setting(.clipboard, to: .always) == .standard)
    }

    @Test func unavailableItemsAreLeftOutOfBothStates() {
        let available: Set<NotchItem> = [.system, .stash]
        let layout = NotchEarLayout.standard
        #expect(layout.ears(available: available, open: true) == (left: [.system], right: [.stash]))
        #expect(layout.ears(available: available, open: false) == (left: [.system], right: [.stash]))
    }

    @Test func iconsHiddenBeforeBecomeShownOnlyWhenOpen() {
        let layout = NotchEarLayout.migrated(hiddenFeatures: ["fan", "clipboard", "nonsense", "system"])
        #expect(layout.whenOpen == [.system, .clipboard])
        #expect(layout.left == NotchEarLayout.standard.left && layout.right == NotchEarLayout.standard.right)
        #expect(NotchEarLayout.migrated(hiddenFeatures: []) == .standard)
    }

    @Test func itSurvivesBeingStoredAndSkipsWhatItDoesNotKnow() throws {
        let layout = NotchEarLayout.standard.moving(.stash, to: .left).setting(.clipboard, to: .whenOpen)
            .setting(.keepAwake, to: .whenOpen).setting(.switcher, to: .always)
        let data = try JSONEncoder().encode(layout)
        #expect(try JSONDecoder().decode(NotchEarLayout.self, from: data) == layout)
        let newer = Data(#"{"left":["hologram","stash"],"right":["clipboard"],"whenOpen":["hologram","clipboard"],"visibility":{"hologram":"always","dictation":"sometimes","keepAwake":"always","temperature":"hidden"}}"#.utf8)
        let read = try JSONDecoder().decode(NotchEarLayout.self, from: newer)
        #expect(read.left == [.system, .stash, .meetings, .dictation])
        #expect(read.right == [.temperature, .keepAwake, .clipboard, .timer, .agentUsage, .keyboardLight, .extensions, .switcher, .commandBar, .arrange])
        #expect(read.whenOpen == [.clipboard])
        #expect(read.visibility(of: .keepAwake) == .always)
        #expect(read.visibility(of: .temperature) == .activeOrOpen)
        #expect(read.visibility(of: .dictation) == .whileActive)
    }

    @Test func anOlderVersionStillReadsWhichItemsShowOnlyWhenOpen() throws {
        let layout = NotchEarLayout.standard.setting(.stash, to: .whenOpen)
        let stored = try JSONSerialization.jsonObject(with: JSONEncoder().encode(layout)) as? [String: Any]
        #expect(stored?["whenOpen"] as? [String] == ["stash"])
    }

    @Test func aLayoutStoredWithTheOldFanItemLosesIt() throws {
        let stored = Data(#"{"left":["system","fan"],"right":["clipboard","stash"],"whenOpen":["fan","stash"]}"#.utf8)
        let read = try JSONDecoder().decode(NotchEarLayout.self, from: stored)
        #expect(read.left == [.system, .meetings, .dictation])
        #expect(read.right == [.temperature, .keepAwake, .clipboard, .stash, .timer, .agentUsage, .keyboardLight, .extensions, .switcher, .commandBar, .arrange])
        #expect(read.whenOpen == [.stash])
    }

    @Test func garbageDecodesToTheStandardLayout() throws {
        let read = try JSONDecoder().decode(NotchEarLayout.self, from: Data("{}".utf8))
        #expect(read == .standard)
    }
}

@Suite struct NotchEarFitTests {
    private let side = NotchGeometry.featureIconSide
    private func icon(_ item: NotchItem) -> NotchEarEntry { NotchEarEntry(item: item, width: side) }
    private func bars(_ width: CGFloat) -> NotchEarEntry { NotchEarEntry(item: .system, width: width, isBars: true) }

    @Test func iconsSitIconGapApartAndBarsKeepMoreRoom() {
        let entries = [icon(.stash), icon(.clipboard), bars(40), icon(.clipboard)]
        let gap = NotchGeometry.featureIconGap
        let barsGap = NotchGeometry.barsGap
        #expect(NotchGeometry.earOffsets(entries) == [0, side + gap, 2 * side + gap + barsGap, 2 * side + gap + 40 + 2 * barsGap])
        #expect(NotchGeometry.earWidth(entries) == 3 * side + gap + 40 + 2 * barsGap)
        #expect(NotchGeometry.earWidth([]) == 0)
    }

    @Test func theStandardRightEarStillFits() {
        let entries = [.stash, .clipboard].map(icon)
        #expect(NotchGeometry.fit(entries, ear: .right) == entries)
        #expect(NotchGeometry.earWidth(entries) == NotchGeometry.featureIconsWidth(2))
    }

    @Test func everyGlyphBelongsToAnItemThatIsNotATab() {
        #expect(NotchStatus.meeting.item == .meetings)
        for status in NotchStatus.allCases { #expect(status.item.kind != .tab) }
        let glyphItems = Set(NotchStatus.allCases.map(\.item))
        #expect(glyphItems == Set(NotchItem.allCases.filter { $0.kind != .tab }))
    }

    @Test func anEarTooFullDropsItsFarEnd() {
        let big = NotchEarEntry(item: .system, width: NotchGeometry.earRoom - side)
        let entries = [big, icon(.stash), icon(.clipboard)]
        // On the right the far end is the last; on the left it is the first.
        #expect(NotchGeometry.fit(entries, ear: .right).map(\.item) == [.system])
        #expect(NotchGeometry.fit(entries, ear: .left).map(\.item) == [.stash, .clipboard])
        #expect(NotchGeometry.earWidth(NotchGeometry.fit(entries, ear: .right)) <= NotchGeometry.earRoom)
    }

    @Test func anItemWiderThanTheEarIsDroppedAlone() {
        #expect(NotchGeometry.fit([bars(NotchGeometry.earRoom + 1)], ear: .left).isEmpty)
    }

    @Test func readoutsShareTheirEarWithIcons() {
        let withIcons = NotchGeometry.readoutRoom([bars(0), icon(.clipboard), icon(.stash)])
        #expect(withIcons == NotchGeometry.earRoom - (2 * side + NotchGeometry.featureIconGap + NotchGeometry.barsGap))
        #expect(NotchGeometry.readoutRoom([bars(0)]) == NotchGeometry.earRoom)
        let full = (0..<8).map { _ in icon(.stash) } + [bars(0)]
        #expect(NotchGeometry.readoutRoom(full) == 0)
    }

    @Test func fewerReadoutsAreChosenWhenIconsTakeRoom() {
        let slots: [MenuBarSlot] = [.battery]
        let widths: [CGFloat] = [60]
        #expect(NotchGeometry.earReadouts(slots, widths: widths, room: 100) == [0])
        #expect(NotchGeometry.earReadouts(slots, widths: widths, room: 59).isEmpty)
    }
}

@Suite struct AgentUsageNotchItemTests {
    @Test func agentUsageIsATabInTheRightEarThatAppliesWhenALimitRunsHigh() {
        #expect(NotchItem.agentUsage.kind == .tab)
        #expect(NotchItem.agentUsage.defaultEar == .right)
        #expect(NotchItem.agentUsage.defaultVisibility == .activeOrOpen)
        #expect(NotchItem.agentUsage.visibilities == [.always, .activeOrOpen, .whenOpen, .hidden])
    }

    @Test func itShowsClosedOnlyWhileALimitIsHighAndAlwaysOpen() {
        let layout = NotchEarLayout.standard
        let available: Set<NotchItem> = [.system, .agentUsage]
        #expect(layout.ears(available: available, open: false).right.isEmpty)
        #expect(layout.ears(available: available, active: [.agentUsage], open: false).right == [.agentUsage])
        #expect(layout.ears(available: available, open: true).right == [.agentUsage])
    }

    @Test func eachVisibilityTheUserCanChooseWorks() {
        let available: Set<NotchItem> = [.agentUsage]
        let always = NotchEarLayout.standard.setting(.agentUsage, to: .always)
        #expect(always.ears(available: available, open: false).right == [.agentUsage])
        let whenOpen = NotchEarLayout.standard.setting(.agentUsage, to: .whenOpen)
        #expect(whenOpen.ears(available: available, active: [.agentUsage], open: false).right.isEmpty)
        #expect(whenOpen.ears(available: available, open: true).right == [.agentUsage])
        let never = NotchEarLayout.standard.setting(.agentUsage, to: .hidden)
        #expect(never.ears(available: available, active: [.agentUsage], open: true).right.isEmpty)
        // A visibility the item does not offer is ignored.
        #expect(NotchEarLayout.standard.setting(.agentUsage, to: .whileActive) == .standard)
    }

    @Test func theLimitPercentForTheIconsIsNotPartOfTheLayoutAndShowsOnlyForTheChoiceThatUsesIt() throws {
        // One source of truth: the layout holds how the item shows, Agent usage's settings hold the percent.
        let layout = NotchEarLayout.standard.setting(.agentUsage, to: .activeOrOpen)
        let json = String(decoding: try JSONEncoder().encode(layout), as: UTF8.self).lowercased()
        #expect(!json.contains("alert"))
        #expect(!json.contains("percent"))
        #expect(AgentUsageSettings.standard.alertPercent == 80)
        // The Notch page shows the percent only under the choice "when a limit runs high".
        for visibility in NotchItem.agentUsage.visibilities {
            #expect(visibility.usesAlertThreshold(for: .agentUsage) == (visibility == .activeOrOpen))
        }
    }
}

@Test func anItemBroughtBackFromNeverShowsAsItsFirstVisibleChoice() {
    #expect(NotchItem.switcher.shownVisibility == .always)
    #expect(NotchItem.stash.shownVisibility == NotchItem.stash.defaultVisibility)
    for item in NotchItem.allCases { #expect(item.shownVisibility != .hidden) }
}

@Suite struct NotchEarOverflowTests {
    private func icons(_ count: Int, width: CGFloat = 20) -> [NotchEarEntry] {
        (0..<count).map { NotchEarEntry(slot: .extensionItem("e\($0)"), width: width) }
    }
    private let arrow = NotchEarEntry(slot: .overflow, width: 20)

    @Test func threeOrFewerIconsHaveNoArrow() {
        let split = NotchGeometry.splitOverflow(icons(3), arrow: arrow)
        #expect(split.shown == icons(3) && split.hidden.isEmpty)
    }

    @Test func iconsBeyondThreeGoBehindTheArrowInOrder() {
        let all = icons(5)
        let split = NotchGeometry.splitOverflow(all, arrow: arrow)
        #expect(split.shown == Array(all.prefix(3)) + [arrow])
        #expect(split.hidden == Array(all.dropFirst(3)))
    }

    @Test func wideIconsLeaveRoomForTheArrow() {
        let wide = icons(4, width: 60)
        let split = NotchGeometry.splitOverflow(wide, arrow: arrow)
        #expect(NotchGeometry.earWidth(split.shown) <= NotchGeometry.earRoom)
        #expect(split.hidden.count == 4 - (split.shown.count - 1))
    }
}
