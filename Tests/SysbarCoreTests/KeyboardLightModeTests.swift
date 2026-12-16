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

    @Test func glowIsAtTypingLevelWhileTypingAndFadesBackToResting() {
        let glow = TypingGlow(restingPercent: 10, typingPercent: 80)
        #expect(glow.target(secondsSinceKey: 0) == 0.8)
        #expect(glow.target(secondsSinceKey: glow.holdSeconds) == 0.8)
        let middle = glow.target(secondsSinceKey: glow.holdSeconds + glow.fallSeconds / 2)
        #expect(abs(middle - 0.45) < 0.001)
        #expect(glow.target(secondsSinceKey: 60) == 0.1)
    }

    @Test func stepRisesQuicklyButNeverPastTheTarget() {
        let frame = 1.0 / 60
        let first = TypingGlow.step(current: 0.1, target: 0.8, dt: frame)
        #expect(first > 0.1 && first < 0.8)
        #expect(abs(first - (0.1 + Float(frame) * 25)) < 0.0001)
        #expect(TypingGlow.step(current: 0.79, target: 0.8, dt: frame) == 0.8)
        #expect(TypingGlow.step(current: 0.8, target: 0.1, dt: 0.5) == 0.1)
    }

    @Test func aFullRiseTakesAboutThirtyMilliseconds() {
        var level: Float = 0.1
        var frames = 0
        while level < 0.8, frames < 100 { level = TypingGlow.step(current: level, target: 0.8, dt: 1.0 / 60); frames += 1 }
        #expect(frames <= 3)
    }

    @Test func holdsLongerThanTheGapBetweenKeysOfAnAverageTypist() {
        // 60 words a minute is about 5 keys a second, 200 ms apart; the light must not dip between them.
        let glow = TypingGlow(restingPercent: 10, typingPercent: 80)
        #expect(glow.holdSeconds >= 0.3)
        #expect(glow.target(secondsSinceKey: 0.2) == 0.8)
    }

    @Test func dimsWithinAQuarterSecondOnceTheHoldIsOver() {
        let glow = TypingGlow(restingPercent: 10, typingPercent: 80)
        #expect(glow.holdSeconds + glow.fallSeconds <= 0.7)
        #expect(glow.target(secondsSinceKey: glow.holdSeconds + glow.fallSeconds) == 0.1)
    }
}
