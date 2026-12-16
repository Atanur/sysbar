import Testing
@testable import SysbarCore

private final class FakeBacklight: KeyboardBacklight {
    var isPresent = true
    var level: Float = 0
    var isSuppressed = false
    /// A backlight that ignores what it is told, like one held off by the system.
    var ignoresWrites = false
    private(set) var writes: [Float] = []

    func setLevel(_ level: Float) {
        writes.append(level)
        if !ignoresWrites { self.level = level }
    }
}

@Suite struct KeyboardLightTests {
    @Test func turnsOffAndRestoresTheLevelItHad() {
        let light = FakeBacklight()
        light.level = 0.75
        let keyboard = KeyboardLightSwitch(backlight: light)
        #expect(keyboard.setOn(false))
        #expect(light.level == 0)
        #expect(keyboard.setOn(true))
        #expect(light.level == 0.75)
    }

    @Test func turnsOnAtTheDefaultLevelWhenItWasNeverSeenOn() {
        let light = FakeBacklight()
        let keyboard = KeyboardLightSwitch(backlight: light)
        #expect(keyboard.toggle())
        #expect(light.level == KeyboardLightSwitch.defaultLevel)
        #expect(keyboard.isOn)
    }

    @Test func aSavedLevelThatWouldBeOffFallsBackToTheDefault() {
        let light = FakeBacklight()
        let keyboard = KeyboardLightSwitch(backlight: light, lastOnLevel: 0)
        #expect(keyboard.lastOnLevel == KeyboardLightSwitch.defaultLevel)
        _ = keyboard.setOn(true)
        #expect(light.level == KeyboardLightSwitch.defaultLevel)
    }

    @Test func doesNotWriteWhenAlreadyAsAsked() {
        let light = FakeBacklight()
        light.level = 0.3
        let keyboard = KeyboardLightSwitch(backlight: light)
        #expect(keyboard.setOn(true))
        #expect(light.writes.isEmpty)
        light.level = 0
        #expect(keyboard.setOn(false))
        #expect(light.writes.isEmpty)
    }

    @Test func doesNothingWhileMacOSHoldsTheLightOff() {
        let light = FakeBacklight()
        light.isSuppressed = true
        let keyboard = KeyboardLightSwitch(backlight: light)
        #expect(!keyboard.canSwitch)
        #expect(!keyboard.setOn(true))
        #expect(light.writes.isEmpty)
    }

    @Test func doesNothingOnAMacWithoutABacklight() {
        let light = FakeBacklight()
        light.isPresent = false
        let keyboard = KeyboardLightSwitch(backlight: light)
        #expect(!keyboard.isPresent)
        #expect(!keyboard.toggle())
        #expect(light.writes.isEmpty)
    }

    @Test func reportsFailureWhenTheReadBackDisagrees() {
        let light = FakeBacklight()
        light.ignoresWrites = true
        let keyboard = KeyboardLightSwitch(backlight: light)
        #expect(!keyboard.setOn(true))
        #expect(light.writes == [KeyboardLightSwitch.defaultLevel])
    }

    @Test func setsAnExactLevelAndReturnsToItAfterOff() {
        let light = FakeBacklight()
        let keyboard = KeyboardLightSwitch(backlight: light)
        #expect(keyboard.setLevel(0.4))
        #expect(light.level == 0.4)
        #expect(keyboard.setOn(false))
        #expect(keyboard.setOn(true))
        #expect(light.level == 0.4)
    }

    @Test func clampsALevelOutsideZeroToOne() {
        let light = FakeBacklight()
        let keyboard = KeyboardLightSwitch(backlight: light)
        #expect(keyboard.setLevel(3))
        #expect(light.level == 1)
        #expect(keyboard.setLevel(-2))
        #expect(light.level == 0)
    }

    @Test func settingZeroKeepsThePreviousLevelForTurningOn() {
        let light = FakeBacklight()
        let keyboard = KeyboardLightSwitch(backlight: light)
        _ = keyboard.setLevel(0.7)
        _ = keyboard.setLevel(0)
        #expect(!keyboard.isOn)
        #expect(keyboard.lastOnLevel == 0.7)
    }

    @Test func settingALevelReportsFailureWhenTheLidIsClosed() {
        let light = FakeBacklight()
        light.isSuppressed = true
        let keyboard = KeyboardLightSwitch(backlight: light)
        #expect(!keyboard.setLevel(0.5))
        #expect(light.writes.isEmpty)
    }

    @Test func remembersTheLevelAcrossAnExternalChange() {
        let light = FakeBacklight()
        light.level = 0.9
        let keyboard = KeyboardLightSwitch(backlight: light)
        _ = keyboard.setOn(false)
        #expect(keyboard.lastOnLevel == 0.9)
        light.level = 0.2
        _ = keyboard.setOn(false)
        #expect(light.level == 0)
        _ = keyboard.setOn(true)
        #expect(light.level == 0.2)
    }
}
