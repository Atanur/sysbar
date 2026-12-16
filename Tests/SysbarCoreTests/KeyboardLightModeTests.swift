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

    @Test func glowsWhileKeysArePressedAndForAMomentAfter() {
        let glow = TypingGlow(restingPercent: 10, typingPercent: 100)
        #expect(glow.isGlowing(secondsSinceKey: 0))
        #expect(glow.isGlowing(secondsSinceKey: glow.holdSeconds - 0.01))
        #expect(!glow.isGlowing(secondsSinceKey: glow.holdSeconds))
        #expect(!glow.isGlowing(secondsSinceKey: 60))
    }

    @Test func givesExactlyTheTwoLevelsAndNothingBetween() {
        let glow = TypingGlow(restingPercent: 0, typingPercent: 100)
        #expect(glow.level(isGlowing: true) == 1.0)
        #expect(glow.level(isGlowing: false) == 0.0)
    }

    @Test func holdsLongerThanTheGapBetweenKeysOfAnAverageTypist() {
        // 60 words a minute is about 5 keys a second, 200 ms apart; the light must not dip between them.
        let glow = TypingGlow(restingPercent: 10, typingPercent: 80)
        #expect(glow.holdSeconds >= 0.3)
        #expect(glow.isGlowing(secondsSinceKey: 0.2))
    }

    @Test func dimsWithinHalfASecondOfTheLastKey() {
        let glow = TypingGlow(restingPercent: 10, typingPercent: 80)
        #expect(glow.holdSeconds <= 0.5)
    }
}
