import CoreGraphics
import Testing
@testable import SysbarCore

@Suite struct ArrangePlacementTests {
    /// A 1200 × 800 visible area starting at (0, 0), in AppKit's coordinates (y grows upward).
    private let screen = CGRect(x: 0, y: 0, width: 1200, height: 800)
    private let window = CGRect(x: 100, y: 100, width: 500, height: 400)

    @Test func halvesTakeHalfTheScreen() {
        #expect(ArrangePlacement.leftHalf.frame(for: window, in: screen) == CGRect(x: 0, y: 0, width: 600, height: 800))
        #expect(ArrangePlacement.rightHalf.frame(for: window, in: screen) == CGRect(x: 600, y: 0, width: 600, height: 800))
        // The top half is the upper one, which in AppKit's coordinates has the larger y.
        #expect(ArrangePlacement.topHalf.frame(for: window, in: screen) == CGRect(x: 0, y: 400, width: 1200, height: 400))
        #expect(ArrangePlacement.bottomHalf.frame(for: window, in: screen) == CGRect(x: 0, y: 0, width: 1200, height: 400))
    }

    @Test func pressingAHalfAgainCyclesThroughTwoThirdsAndOneThird() throws {
        let half = try #require(ArrangePlacement.leftHalf.frame(for: window, in: screen))
        let twoThirds = try #require(ArrangePlacement.leftHalf.frame(for: half, in: screen))
        #expect(twoThirds == CGRect(x: 0, y: 0, width: 800, height: 800))
        let third = try #require(ArrangePlacement.leftHalf.frame(for: twoThirds, in: screen))
        #expect(third == CGRect(x: 0, y: 0, width: 400, height: 800))
        #expect(ArrangePlacement.leftHalf.frame(for: third, in: screen) == half)
        // On the right, the window keeps to the right edge.
        let rightHalf = try #require(ArrangePlacement.rightHalf.frame(for: window, in: screen))
        #expect(ArrangePlacement.rightHalf.frame(for: rightHalf, in: screen) == CGRect(x: 400, y: 0, width: 800, height: 800))
    }

    @Test func quartersTakeACorner() {
        #expect(ArrangePlacement.topLeft.frame(for: window, in: screen) == CGRect(x: 0, y: 400, width: 600, height: 400))
        #expect(ArrangePlacement.bottomRight.frame(for: window, in: screen) == CGRect(x: 600, y: 0, width: 600, height: 400))
    }

    @Test func thirdsRunAcrossAWideScreenAndDownATallOne() {
        #expect(ArrangePlacement.centerThird.frame(for: window, in: screen) == CGRect(x: 400, y: 0, width: 400, height: 800))
        #expect(ArrangePlacement.lastTwoThirds.frame(for: window, in: screen) == CGRect(x: 400, y: 0, width: 800, height: 800))
        let tall = CGRect(x: 0, y: 0, width: 600, height: 900)
        // The first third of a tall screen is its top.
        #expect(ArrangePlacement.firstThird.frame(for: window, in: tall) == CGRect(x: 0, y: 600, width: 600, height: 300))
    }

    @Test func maximizeFillsAndCenterKeepsTheSize() {
        #expect(ArrangePlacement.maximize.frame(for: window, in: screen) == screen)
        #expect(ArrangePlacement.center.frame(for: window, in: screen) == CGRect(x: 350, y: 200, width: 500, height: 400))
        // A window bigger than the screen is made to fit before it is centred.
        let big = CGRect(x: 0, y: 0, width: 1500, height: 300)
        #expect(ArrangePlacement.center.frame(for: big, in: screen) == CGRect(x: 0, y: 250, width: 1200, height: 300))
    }

    @Test func movingToAnotherScreenKeepsTheSamePlaceAndShare() {
        let other = CGRect(x: 1200, y: 0, width: 600, height: 400)
        let moved = ArrangePlacement.moved(window, from: screen, to: other)
        #expect(moved == CGRect(x: 1250, y: 50, width: 250, height: 200))
    }

    @Test func displaysAreTakenInOrderFromLeftToRightAndWrap() {
        let screens = [CGRect(x: 1200, y: 0, width: 600, height: 400), CGRect(x: -800, y: 0, width: 800, height: 600), screen]
        #expect(ArrangePlacement.neighbour(of: screen, among: screens, step: 1) == screens[0])
        #expect(ArrangePlacement.neighbour(of: screens[0], among: screens, step: 1) == screens[1])
        #expect(ArrangePlacement.neighbour(of: screens[1], among: screens, step: -1) == screens[0])
        #expect(ArrangePlacement.neighbour(of: screen, among: [screen], step: 1) == nil)
    }
}

@Suite struct ArrangeTransitionTests {
    private let start = CGRect(x: -400, y: 80, width: 400, height: 200)
    private let target = CGRect(x: 400, y: -80, width: 800, height: 600)

    @Test func startsAndLandsAtTheExactFrames() {
        let slide = ArrangeTransition(from: start, to: target)
        #expect(slide.frame(at: -0.1) == start)
        #expect(slide.frame(at: 0) == start)
        #expect(slide.frame(at: 1) == target)
        #expect(slide.frame(at: 1.1) == target)
    }

    @Test func movesAndResizesTogetherThenSlowsDown() {
        let slide = ArrangeTransition(from: start, to: target)
        let halfway = slide.frame(at: 0.5)
        #expect(halfway == CGRect(x: 300, y: -60, width: 750, height: 550))
        #expect(slide.frame(at: 0.75).minX > halfway.minX)
        #expect(slide.frame(at: 0.75).maxY < target.maxY)
    }

    @Test func movingWithoutResizingKeepsTheWindowSize() {
        let destination = start.offsetBy(dx: 200, dy: -100)
        let slide = ArrangeTransition(from: start, to: destination)
        #expect(slide.frame(at: 0.5).size == start.size)
    }
}

@Suite struct ArrangeModifiersTests {
    private let control: UInt = 1 << 18, option: UInt = 1 << 19, command: UInt = 1 << 20, shift: UInt = 1 << 17

    @Test func controlOptionIsTheDefaultAndTheDisplaysAddCommand() {
        #expect(ArrangeModifiers.standard.flags == control | option)
        #expect(ArrangePlacement.leftHalf.defaultShortcut().modifiers == control | option)
        #expect(ArrangePlacement.nextDisplay.defaultShortcut().modifiers == control | option | command)
    }

    @Test func recordedKeysMoveEveryShortcutAndTheDisplaysTakeAKeyTheyLack() throws {
        let optionCommand = try #require(ArrangeModifiers(flags: option | command))
        let half = ArrangePlacement.leftHalf.defaultShortcut(base: optionCommand)
        #expect(half.modifiers == option | command)
        #expect(half.display == "⌥⌘←")
        // With ⌘ already held, the displays add ⇧; with ⌘ and ⇧, ⌥.
        #expect(ArrangePlacement.nextDisplay.defaultShortcut(base: optionCommand).modifiers == option | command | shift)
        let shiftCommandControl = try #require(ArrangeModifiers(flags: control | shift | command))
        #expect(ArrangePlacement.nextDisplay.defaultShortcut(base: shiftCommandControl).modifiers == control | shift | command | option)
    }

    @Test func twoOrThreeModifiersAreAcceptedAndNothingElseCounts() {
        #expect(ArrangeModifiers(flags: command) == nil)
        #expect(ArrangeModifiers(flags: control | option | command | shift) == nil)
        // Other flags, such as Caps Lock, are left out.
        #expect(ArrangeModifiers(flags: control | option | 1 << 16)?.flags == control | option)
        #expect(ArrangeModifiers(flags: control | shift)?.display == "⌃⇧")
    }
}
