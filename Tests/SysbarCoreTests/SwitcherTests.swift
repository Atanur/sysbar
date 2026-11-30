import Testing
@testable import SysbarCore

@Suite struct SwitcherTests {
    private func window(_ id: UInt32, pid: Int32 = 1, app: String = "App", title: String = "") -> SwitcherItem {
        SwitcherItem(window: id, pid: pid, appName: app, title: title)
    }

    @Test func recentWindowsComeFirstAndTheRestKeepTheirOrder() {
        let items = [window(1), window(2), window(3), window(4)]
        let sorted = SwitcherOrder.arranged(items, recent: [3, 9, 1])
        #expect(sorted.map(\.window) == [3, 1, 2, 4])
    }

    @Test func appsWithoutWindowsGoLast() {
        let bare = SwitcherItem(window: nil, pid: 7, appName: "Bare", title: "")
        let sorted = SwitcherOrder.arranged([bare, window(1), window(2)], recent: [2])
        #expect(sorted.map(\.pid) == [1, 1, 7])
        #expect(sorted.first?.window == 2)
    }

    @Test func anAppThatAlwaysRunsShowsOnlyWithAWindow() {
        let finderWindow = window(5, pid: 9, app: "Finder", title: "Downloads")
        let bareFinder = SwitcherItem(window: nil, pid: 9, appName: "Finder", title: "")
        let bareNotes = SwitcherItem(window: nil, pid: 3, appName: "Notes", title: "")
        #expect(SwitcherOrder.withoutIdle([bareFinder, bareNotes], alwaysRunning: [9]).map(\.pid) == [3])
        #expect(SwitcherOrder.withoutIdle([finderWindow, bareNotes], alwaysRunning: [9]).map(\.pid) == [9, 3])
    }

    @Test func theSelectionStartsOnTheSecondItemAndWraps() {
        var selection = SwitcherSelection(count: 3)
        #expect(selection.index == 1)
        selection.step(1)
        #expect(selection.index == 2)
        selection.step(1)
        #expect(selection.index == 0)
        selection.step(-1)
        #expect(selection.index == 2)
    }

    @Test func numberKeysCountFromOneAndZeroIsTheTenth() {
        #expect(SwitcherSelection.position(ofDigit: "1") == 0)
        #expect(SwitcherSelection.position(ofDigit: "9") == 8)
        #expect(SwitcherSelection.position(ofDigit: "0") == 9)
        #expect(SwitcherSelection.position(ofDigit: "a") == nil)
        #expect(SwitcherSelection.position(ofDigit: "12") == nil)
    }

    @Test func aSingleItemIsChosenAsItIs() {
        #expect(SwitcherSelection(count: 1).index == 0)
        var empty = SwitcherSelection(count: 0)
        empty.step(1)
        #expect(empty.index == 0)
    }

    @Test func searchMatchesTheAppOrTheTitleIgnoringCaseAndAccents() {
        let items = [
            window(1, app: "Safari", title: "Apple"),
            window(2, app: "Notes", title: "Şirket planı"),
            window(3, app: "Terminal", title: "zsh"),
        ]
        #expect(SwitcherOrder.matching("saf", in: items).map(\.window) == [1])
        #expect(SwitcherOrder.matching("sirket", in: items).map(\.window) == [2])
        #expect(SwitcherOrder.matching("  ", in: items).count == 3)
    }

    @Test func commandTabIsTheDefaultAndStepsBackWithShift() {
        let shortcut = KeyShortcut.commandTab
        #expect(shortcut.display == "⌘⇥")
        #expect(shortcut.usesCommandTab)
        #expect(shortcut.heldModifiers == 1 << 20)
        #expect(shortcut.backward == KeyShortcut(keyCode: 48, modifiers: 1 << 20 | 1 << 17, key: "⇥"))
        #expect(!shortcut.usesOnlyCommandShiftTab)
        #expect(shortcut.backward?.usesOnlyCommandShiftTab == true)
    }

    @Test func otherShortcutsLeaveTheSystemsCommandTabAlone() {
        let optionTab = KeyShortcut(keyCode: 48, modifiers: 1 << 19, key: "⇥")
        #expect(!optionTab.usesCommandTab)
        #expect(!KeyShortcut(keyCode: 48, modifiers: 1 << 20 | 1 << 19, key: "⇥").usesCommandTab)
        // With ⇧ already in it there is no backward shortcut, and ⇧ need not stay down.
        let shifted = KeyShortcut(keyCode: 50, modifiers: 1 << 19 | 1 << 17, key: "`")
        #expect(shifted.backward == nil)
        #expect(shifted.heldModifiers == 1 << 19)
    }

    @Test func theLabelFallsBackToTheAppName() {
        #expect(window(1, app: "Finder", title: "").label == "Finder")
        #expect(window(1, app: "Finder", title: "Downloads").label == "Downloads")
    }
}

@Suite struct SwitcherStripTests {
    @Test func aRowThatFitsIsCentred() {
        #expect(SwitcherStrip.width(count: 3, tile: 60, gap: 10) == 200)
        #expect(SwitcherStrip.offset(selected: 2, count: 3, tile: 60, gap: 10, viewport: 400) == 100)
    }

    @Test func aLongRowKeepsTheChosenIconInTheMiddle() {
        // Ten tiles, 690 wide, in 300: the fifth (centre 310) is moved to 150.
        #expect(SwitcherStrip.offset(selected: 4, count: 10, tile: 60, gap: 10, viewport: 300) == -160)
    }

    @Test func aLongRowNeverShowsEmptyRoomAtItsEnds() {
        #expect(SwitcherStrip.offset(selected: 0, count: 10, tile: 60, gap: 10, viewport: 300) == 0)
        #expect(SwitcherStrip.offset(selected: 9, count: 10, tile: 60, gap: 10, viewport: 300) == -390)
    }
}
