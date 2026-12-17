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

    func settings(idle: Int = 30, resting: Int = 0, typing: Int = 100, low: Int = 10, high: Int = 80, breath: Int = 4) -> KeyboardLightModeSettings {
        KeyboardLightModeSettings(idleSeconds: idle, restingPercent: resting, typingPercent: typing, breathLowPercent: low, breathHighPercent: high, breathSeconds: breath)
    }

    func glow(resting: Int = 0, typing: Int = 100) {
        engine.configure(mode: .typingGlow, settings: settings(resting: resting, typing: typing))
    }

    func idle(seconds: Int = 30) {
        engine.configure(mode: .offWhenIdle, settings: settings(idle: seconds))
    }

    @discardableResult
    func tick(idleFor: Double = 0, key: Bool = false, presses: Int = 0, now: Double = 0) -> Bool {
        engine.tick(secondsSinceInput: { idleFor }, keys: { KeyActivity(anyKeyDown: key, presses: presses) }, now: now)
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

    // MARK: Breathing

    @Test func breathingFollowsASmoothCurveBetweenItsTwoLevels() {
        let rig = Rig()
        rig.engine.configure(mode: .breathing, settings: rig.settings(low: 10, high: 80, breath: 4))
        for now in stride(from: 0.0, to: 4.0, by: 0.05) { rig.tick(now: now) }
        let levels = rig.light.fades.map(\.level)
        #expect(levels.first == 0.8)
        #expect(levels.contains { abs($0 - 0.1) < 0.02 })
        #expect(levels.allSatisfy { $0 >= 0.1 - 0.001 && $0 <= 0.8 + 0.001 })
        #expect(rig.light.fades.allSatisfy { $0.ms == Breathing.stepFadeMilliseconds })
        // Smooth: no step jumps more than a fifth of the range.
        for (a, b) in zip(levels, levels.dropFirst()) { #expect(abs(a - b) < 0.15) }
        rig.engine.stop()
        #expect(rig.light.level == 0.7)
    }

    @Test func breathingFallsAndRisesInTheSameTime() {
        let breath = Breathing(lowPercent: 10, highPercent: 80, seconds: 4)
        #expect(abs(breath.level(at: 1) - breath.level(at: 3)) < 0.001)
        #expect(abs(breath.level(at: 0) - breath.level(at: 4)) < 0.001)
    }

    // MARK: Typing speed

    @Test func typingFasterMakesTheLightBrighterAndStoppingLetsItFall() {
        let rig = Rig()
        rig.engine.configure(mode: .typingSpeed, settings: rig.settings(resting: 0, typing: 100))
        var now = 0.0
        func type(keysPerSecond: Double, seconds: Double) -> Float {
            var due = 0.0
            let end = now + seconds
            while now < end {
                due += keysPerSecond / 60
                let presses = Int(due)
                due -= Double(presses)
                rig.tick(presses: presses, now: now)
                now += 1.0 / 60
            }
            return rig.light.level
        }
        let slow = type(keysPerSecond: 2, seconds: 3)
        let fast = type(keysPerSecond: 7, seconds: 3)
        let stopped = type(keysPerSecond: 0, seconds: 4)
        #expect(slow > 0.1 && slow < 0.6)
        #expect(fast > 0.85)
        #expect(stopped == 0)
    }

    @Test func typingSpeedDoesNotFloodTheKeyboardWithLevels() {
        let rig = Rig()
        rig.engine.configure(mode: .typingSpeed, settings: rig.settings())
        var due = 0.0
        for frame in 0..<600 {
            due += 5.0 / 60
            let presses = Int(due)
            due -= Double(presses)
            rig.tick(presses: presses, now: Double(frame) / 60)
        }
        // Ten seconds of steady typing: far fewer than one level per frame.
        #expect(rig.light.fades.count < 130)
    }

    // MARK: Signals

    @Test func aFlashBlinksThenPutsTheUsersLevelBackInManualMode() {
        let rig = Rig()
        rig.engine.flash(count: 2, now: 0)
        #expect(rig.engine.tickInterval != nil)
        for now in stride(from: 0.0, to: 2.0, by: 1.0 / 60) { rig.tick(now: now) }
        #expect(rig.light.fades.map(\.level) == [1, 0, 1, 0])
        #expect(rig.light.level == 0.7)
        #expect(rig.store.baseLevel == nil)
        #expect(rig.engine.tickInterval == nil)
    }

    @Test func aFlashDuringTypingGlowHandsTheLightBackToTheMode() {
        let rig = Rig()
        rig.glow(resting: 20)
        rig.tick(now: 0)
        rig.engine.flash(count: 1, now: 1)
        for now in stride(from: 1.0, to: 2.0, by: 1.0 / 60) { rig.tick(now: now) }
        #expect(rig.light.level == 0.2)
        rig.engine.stop()
        #expect(rig.light.level == 0.7)
    }

    @Test func recordingHoldsTheLightDimUntilItEnds() {
        let rig = Rig()
        rig.engine.setSignal(.recording, active: true)
        rig.tick(now: 0)
        rig.tick(now: 5)
        #expect(rig.light.fades.count == 1)
        #expect(rig.light.level == KeyboardLightSignals.recordingLevel)
        rig.engine.setSignal(.recording, active: false)
        rig.tick(now: 6)
        #expect(rig.light.level == 0.7)
    }

    @Test func heatPulsesAndAFlashTakesPrecedenceOverIt() {
        let rig = Rig()
        rig.engine.setSignal(.heat, active: true)
        for now in stride(from: 0.0, to: 3.0, by: 0.05) { rig.tick(now: now) }
        let pulses = rig.light.fades.count
        #expect(pulses >= 4)
        rig.engine.flash(count: 1, now: 3)
        rig.tick(now: 3.01)
        #expect(rig.light.fades.last?.level == 1)
        #expect(rig.light.fades.last?.ms == KeyboardLightSignals.flashFadeMilliseconds)
    }

    @Test func turningTheExtensionOffEndsEverySignal() {
        let rig = Rig()
        rig.engine.setSignal(.heat, active: true)
        rig.tick(now: 0)
        rig.engine.clearSignals()
        rig.engine.stop()
        #expect(rig.light.level == 0.7)
        #expect(rig.engine.tickInterval == nil)
    }

    @Test func theModesThatSetTheBrightnessThemselvesAreMarked() {
        #expect(KeyboardLightMode.allCases.filter(\.setsBrightnessItself) == [.typingGlow, .breathing, .typingSpeed])
    }

    // MARK: Signals respect what the user chose

    @Test func heatPulsesAFewTimesThenGivesTheLightBackEvenIfTheMacStaysHot() {
        let rig = Rig()
        rig.engine.setSignal(.heat, active: true)
        for now in stride(from: 0.0, to: 20.0, by: 0.05) { rig.tick(now: now) }
        #expect(rig.light.fades.count == KeyboardLightSignals.heatPulses * 2)
        #expect(rig.light.level == 0.7)
        #expect(rig.store.baseLevel == nil)
        #expect(rig.engine.tickInterval == nil)
    }

    @Test func heatPulsesAgainOnlyAfterTheMacHasCooledAndHeatedAgain() {
        let rig = Rig()
        rig.engine.setSignal(.heat, active: true)
        for now in stride(from: 0.0, to: 10.0, by: 0.05) { rig.tick(now: now) }
        let first = rig.light.fades.count
        rig.engine.setSignal(.heat, active: false)
        rig.engine.setSignal(.heat, active: true)
        for now in stride(from: 10.0, to: 20.0, by: 0.05) { rig.tick(now: now) }
        #expect(rig.light.fades.count == first * 2)
    }

    @Test func heatAndRecordingLeaveAKeyboardTheUserTurnedOffDark() {
        let rig = Rig()
        rig.light.level = 0
        rig.engine.setSignal(.heat, active: true)
        rig.engine.setSignal(.recording, active: true)
        for now in stride(from: 0.0, to: 3.0, by: 0.05) { rig.tick(now: now) }
        #expect(rig.light.fades.isEmpty)
        #expect(rig.light.level == 0)
    }

    @Test func recordingNeverMakesTheLightBrighter() {
        let rig = Rig()
        rig.light.level = 0.1
        rig.engine.setSignal(.recording, active: true)
        rig.tick(now: 0)
        #expect(rig.light.fades.isEmpty)
        #expect(rig.light.level == 0.1)
    }

    @Test func recordingDoesNotTakeTheLightFromAModeThatFollowsTyping() {
        let rig = Rig()
        rig.glow(resting: 0)
        rig.tick(now: 0)
        rig.engine.setSignal(.recording, active: true)
        rig.tick(key: true, now: 1)
        #expect(rig.light.level == 1)
    }

    @Test func aFlashStillShowsOnADarkKeyboardAndLeavesItDark() {
        let rig = Rig()
        rig.light.level = 0
        rig.engine.flash(count: 1, now: 0)
        for now in stride(from: 0.0, to: 1.0, by: 1.0 / 60) { rig.tick(now: now) }
        #expect(rig.light.fades.map(\.level) == [1, 0])
        #expect(rig.light.level == 0)
    }

    @Test func aLevelTheUserSetsDuringASignalIsTheOneThatComesBack() {
        let rig = Rig()
        rig.engine.setSignal(.recording, active: true)
        rig.tick(now: 0)
        rig.light.level = 0.9
        rig.engine.userChangedLevel()
        rig.engine.setSignal(.recording, active: false)
        rig.tick(now: 1)
        #expect(rig.light.level == 0.9)
    }

    @Test func aHandChangeThatTheClosedLidSwallowedDoesNotForgetTheSavedLevel() {
        let rig = Rig()
        rig.glow()
        rig.tick()
        rig.light.isSuppressed = true
        rig.engine.stop()
        rig.engine.userChangedLevel()
        rig.light.isSuppressed = false
        #expect(rig.engine.restoreBase())
        #expect(rig.light.level == 0.7)
    }

    @Test func keysTypedWhileASignalHasTheLightDoNotBurstOutAfterwards() {
        let rig = Rig()
        rig.engine.configure(mode: .typingSpeed, settings: rig.settings(resting: 0, typing: 100))
        rig.tick(now: 0)
        rig.engine.flash(count: 3, now: 0.1)
        var now = 0.1
        // Typing all through the flash, which ends at 1.3 s, and not after it.
        while now < 1.25 { rig.tick(presses: 1, now: now); now += 1.0 / 60 }
        for _ in 0..<30 { rig.tick(now: now); now += 1.0 / 60 }
        #expect(rig.light.level < 0.3)
    }

    @Test func idleBringsBackTheUsersLevelNotAnEarlierModesAfterAClosedLid() {
        let rig = Rig()
        rig.glow(resting: 10)
        rig.tick()
        rig.light.isSuppressed = true
        rig.idle(seconds: 30)
        rig.light.isSuppressed = false
        rig.tick(idleFor: 60)
        rig.tick(idleFor: 0.1)
        #expect(rig.light.level == 0.7)
    }

    @Test func idleComingBackFromASignalDoesNotGoDarkWhenTheUserIsThere() {
        let rig = Rig()
        rig.idle(seconds: 30)
        rig.tick(idleFor: 60)
        rig.engine.flash(count: 1, now: 100)
        for now in stride(from: 100.0, to: 101.0, by: 1.0 / 60) { rig.tick(idleFor: 0.5, now: now) }
        #expect(rig.light.level == 0.7)
    }
}
