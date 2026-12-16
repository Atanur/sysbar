import Testing
@testable import SysbarCore

@Suite struct KeyboardLightModeTests {
    @Test func putsTheLightOutOnlyAfterTheThresholdWhileItIsLit() {
        #expect(KeyboardLightIdle.action(idleSeconds: 29, threshold: 30, isDimmed: false, isLit: true) == .none)
        #expect(KeyboardLightIdle.action(idleSeconds: 30, threshold: 30, isDimmed: false, isLit: true) == .dim)
        #expect(KeyboardLightIdle.action(idleSeconds: 90, threshold: 30, isDimmed: true, isLit: false) == .none)
    }

    @Test func bringsTheLightBackWhenInputReturns() {
        #expect(KeyboardLightIdle.action(idleSeconds: 0.2, threshold: 30, isDimmed: true, isLit: false) == .restore)
    }

    @Test func leavesALightThatWasOffAlone() {
        #expect(KeyboardLightIdle.action(idleSeconds: 120, threshold: 30, isDimmed: false, isLit: false) == .none)
        #expect(KeyboardLightIdle.action(idleSeconds: 1, threshold: 30, isDimmed: false, isLit: false) == .none)
    }

    @Test func settingsStayInTheirRanges() {
        #expect(KeyboardLightSettings.idleSeconds(1) == 5)
        #expect(KeyboardLightSettings.idleSeconds(9999) == 600)
        #expect(KeyboardLightSettings.idleSeconds(45) == 45)
        let range = KeyboardLightSettings.glowRange(resting: 90, typing: 10)
        #expect(range.resting == 50)
        #expect(range.typing == 55)
        let normal = KeyboardLightSettings.glowRange(resting: 10, typing: 80)
        #expect(normal.resting == 10 && normal.typing == 80)
    }

    @Test func typingStartsTheMomentAKeyIsDown() {
        var tracker = TypingTracker()
        let typing1 = tracker.isTyping(anyKeyDown: false, now: 10, hold: 0.4)
        #expect(!typing1)
        let typing2 = tracker.isTyping(anyKeyDown: true, now: 10.01, hold: 0.4)
        #expect(typing2)
    }

    @Test func typingLastsForTheHoldAfterTheLastKeyIsReleased() {
        var tracker = TypingTracker()
        _ = tracker.isTyping(anyKeyDown: true, now: 5, hold: 0.4)
        let typing3 = tracker.isTyping(anyKeyDown: false, now: 5.39, hold: 0.4)
        #expect(typing3)
        let typing4 = tracker.isTyping(anyKeyDown: false, now: 5.41, hold: 0.4)
        #expect(!typing4)
    }

    @Test func aHeldKeyKeepsTypingAndTheHoldCountsFromItsRelease() {
        var tracker = TypingTracker()
        _ = tracker.isTyping(anyKeyDown: true, now: 1, hold: 0.4)
        let typing5 = tracker.isTyping(anyKeyDown: true, now: 4, hold: 0.4)
        #expect(typing5)
        let typing6 = tracker.isTyping(anyKeyDown: false, now: 4.3, hold: 0.4)
        #expect(typing6)
        let typing7 = tracker.isTyping(anyKeyDown: false, now: 4.5, hold: 0.4)
        #expect(!typing7)
    }

    @Test func keysTwoHundredMillisecondsApartNeverDropOutOfTyping() {
        var tracker = TypingTracker()
        var now = 0.0
        var dropped = false
        for step in 0..<600 {
            now = Double(step) / 60
            // a 50 ms tap every 200 ms
            let down = now.truncatingRemainder(dividingBy: 0.2) < 0.05
            let typing = tracker.isTyping(anyKeyDown: down, now: now, hold: 0.4)
            if step > 0, !typing { dropped = true }
        }
        #expect(!dropped)
    }

    @Test func modifierKeysCountAsKeysAndOnlyCapsLockIsNotAskedAbout() {
        // Command, Shift, Option, Control and fn, either side, are keys like any other.
        for code in [54, 55, 56, 58, 59, 60, 61, 62, 63, 0, 36, 49, 51, 123] { #expect(TypingKeys.isPolled(UInt16(code))) }
        // Caps Lock latches, so "is it down" would stay true.
        #expect(!TypingKeys.isPolled(TypingKeys.capsLock))
    }

    @Test func aSystemKeyEventSaysWhichKeyAndWhetherItWentDown() {
        // Volume up is key 0, volume down 1, mute 7; state 0xA is down and 0xB up, bit 0 marks a repeat.
        let down = SystemKeyEvent(data1: (0 << 16) | (0xA << 8))
        #expect(down.key == 0 && down.isDown && !down.isRepeat)
        let up = SystemKeyEvent(data1: (0 << 16) | (0xB << 8))
        #expect(up.key == 0 && !up.isDown)
        let heldMute = SystemKeyEvent(data1: (7 << 16) | (0xA << 8) | 1)
        #expect(heldMute.key == 7 && heldMute.isDown && heldMute.isRepeat)
    }

    @Test func aModifierGoingDownIsAPressAndComingUpIsNot() {
        #expect(ModifierChange.isPress(heldBefore: 0, heldNow: 1, capsLockToggled: false))
        #expect(ModifierChange.isPress(heldBefore: 1, heldNow: 2, capsLockToggled: false))
        #expect(!ModifierChange.isPress(heldBefore: 2, heldNow: 1, capsLockToggled: false))
        #expect(!ModifierChange.isPress(heldBefore: 1, heldNow: 0, capsLockToggled: false))
        #expect(ModifierChange.isPress(heldBefore: 0, heldNow: 0, capsLockToggled: true))
    }

    @Test func givesExactlyTheTwoLevelsAndNothingBetween() {
        let glow = TypingGlow(restingPercent: 0, typingPercent: 100)
        #expect(glow.level(isGlowing: true) == 1.0)
        #expect(glow.level(isGlowing: false) == 0.0)
    }

    @Test func risesMuchFasterThanItFallsAndBothAreShort() {
        let glow = TypingGlow(restingPercent: 0, typingPercent: 100)
        #expect(glow.fadeMilliseconds(isGlowing: true) <= 50)
        #expect(glow.fadeMilliseconds(isGlowing: false) <= 300)
        #expect(glow.fadeMilliseconds(isGlowing: true) < glow.fadeMilliseconds(isGlowing: false))
    }

    @Test func holdsLongerThanTheGapBetweenKeysOfAnAverageTypist() {
        #expect(TypingGlow(restingPercent: 10, typingPercent: 80).holdSeconds >= 0.3)
        #expect(TypingGlow(restingPercent: 10, typingPercent: 80).holdSeconds <= 0.5)
    }
}
