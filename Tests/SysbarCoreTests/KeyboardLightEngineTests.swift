import Testing
@testable import SysbarCore

private final class Light: KeyboardBacklight {
    var isPresent = true
    var level: Float = 0.7
    var isSuppressed = false
    private(set) var fades: [(level: Float, ms: Int)] = []

    func setLevel(_ level: Float) { self.level = level }
    func writeLevel(_ level: Float, fadeMilliseconds: Int) {
        fades.append((level, fadeMilliseconds))
        self.level = level
    }
}

private final class Store: KeyboardLightBaseStore {
    var baseLevel: Float?
}

private struct Rig {
    let light = Light()
    let store = Store()
    let engine: KeyboardLightModeEngine

    init() {
        engine = KeyboardLightModeEngine(backlight: light, keyboard: KeyboardLightSwitch(backlight: light), store: store)
    }

    func glow(resting: Int = 0, typing: Int = 100) {
        engine.configure(mode: .typingGlow, idleSeconds: 30, restingPercent: resting, typingPercent: typing)
    }

    func idle(seconds: Int = 30) {
        engine.configure(mode: .offWhenIdle, idleSeconds: seconds, restingPercent: 0, typingPercent: 100)
    }

    @discardableResult
    func tick(idleFor: Double = 0, key: Bool = false, now: Double = 0) -> Bool {
        engine.tick(secondsSinceInput: { idleFor }, anyKeyDown: { key }, now: now)
    }
}

@Suite struct KeyboardLightEngineTests {
    @Test func glowRestsThenLightsAtAKeyWithAFastFadeAndFallsWithASlowerOne() {
        let rig = Rig()
        rig.glow()
        rig.tick(now: 0)
        rig.tick(key: true, now: 1)
        rig.tick(now: 1.2)
        rig.tick(now: 1.5)
        #expect(rig.light.fades.map(\.level) == [0, 1, 0])
        #expect(rig.light.fades[1].ms < rig.light.fades[2].ms)
    }

    @Test func glowSavesTheUsersLevelAndStopPutsItBack() {
        let rig = Rig()
        rig.glow()
        rig.tick()
        #expect(rig.store.baseLevel == 0.7)
        rig.engine.stop()
        #expect(rig.light.level == 0.7)
        #expect(rig.store.baseLevel == nil)
    }

    @Test func aLevelSavedEarlierIsNeverOverwrittenByAModesOwnLevel() {
        let rig = Rig()
        rig.store.baseLevel = 0.7
        rig.light.level = 0
        rig.light.isSuppressed = true
        rig.glow()
        rig.tick()
        rig.light.isSuppressed = false
        rig.tick()
        #expect(rig.store.baseLevel == 0.7)
        rig.engine.stop()
        #expect(rig.light.level == 0.7)
    }

    @Test func stoppingWithTheLidClosedKeepsTheLevelAndRestoresItOnceItOpens() {
        let rig = Rig()
        rig.glow()
        rig.tick()
        rig.light.isSuppressed = true
        rig.engine.stop()
        #expect(rig.engine.hasPendingRestore)
        #expect(rig.store.baseLevel == 0.7)
        rig.light.isSuppressed = false
        #expect(rig.engine.restoreBase())
        #expect(rig.light.level == 0.7)
        #expect(!rig.engine.hasPendingRestore)
    }

    @Test func switchingModesWithTheLidClosedDoesNotLoseTheLevel() {
        let rig = Rig()
        rig.glow(resting: 10)
        rig.tick()
        rig.light.isSuppressed = true
        rig.idle()
        rig.light.isSuppressed = false
        rig.tick(idleFor: 1)
        rig.engine.stop()
        #expect(rig.light.level == 0.7)
    }

    @Test func glowSendsItsLevelAgainAfterTheLidReopens() {
        let rig = Rig()
        rig.glow()
        rig.tick()
        rig.light.isSuppressed = true
        rig.tick()
        rig.light.isSuppressed = false
        rig.tick()
        #expect(rig.light.fades.count == 2)
    }

    @Test func glowSendsChangedLevelsWithoutWaitingForAKey() {
        let rig = Rig()
        rig.glow(resting: 0)
        rig.tick()
        rig.glow(resting: 20)
        rig.tick()
        #expect(rig.light.fades.last?.level == 0.2)
    }

    @Test func idlePutsTheLightOutAndBringsBackTheLevelItHad() {
        let rig = Rig()
        rig.idle(seconds: 30)
        #expect(!rig.tick(idleFor: 10))
        #expect(rig.tick(idleFor: 31))
        #expect(rig.light.level == 0)
        #expect(rig.tick(idleFor: 0.2))
        #expect(rig.light.level == 0.7)
        #expect(rig.store.baseLevel == nil)
    }

    @Test func idleDoesNotUndoABrightnessTheUserSetWhileItRan() {
        let rig = Rig()
        rig.idle()
        rig.tick(idleFor: 1)
        rig.light.level = 1
        rig.engine.userChangedLevel()
        rig.engine.stop()
        #expect(rig.light.level == 1)
    }

    @Test func stoppingWhileIdleHasTheLightOutBringsItBack() {
        let rig = Rig()
        rig.idle()
        rig.tick(idleFor: 60)
        rig.engine.stop()
        #expect(rig.light.level == 0.7)
    }

    @Test func aLevelTheUserSetsWhileTheLightIsOutWins() {
        let rig = Rig()
        rig.idle()
        rig.tick(idleFor: 60)
        rig.light.level = 0.2
        rig.engine.userChangedLevel()
        rig.tick(idleFor: 0.1)
        #expect(rig.light.level == 0.2)
        rig.engine.stop()
        #expect(rig.light.level == 0.2)
    }

    @Test func manualModeNeverTouchesTheLight() {
        let rig = Rig()
        #expect(!rig.tick(idleFor: 999, key: true))
        #expect(rig.light.fades.isEmpty)
        #expect(rig.light.level == 0.7)
    }
}
