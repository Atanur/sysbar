import Testing
@testable import SysbarCore

@Suite struct DictationCatalogTests {
    @Test func everyModelIsRatedInEveryListedLanguage() {
        for model in DictationCatalog.models {
            #expect(model.errors.count == DictationCatalog.ratedLanguages.count, "\(model.id)")
            #expect(model.sha256.count == 64)
        }
        #expect(DictationCatalog.model(id: DictationCatalog.recommended) != nil)
    }

    @Test func turkishRatingsFollowTheMeasuredErrors() throws {
        let small = try #require(DictationCatalog.model(id: "whisper-small"))
        let turbo = try #require(DictationCatalog.model(id: "whisper-large-v3-turbo"))
        #expect(small.error(for: "tr") == 15.95)
        #expect(small.accuracy(for: "tr") == 2)
        #expect(turbo.accuracy(for: "tr") == 4)
        #expect(turbo.accuracy(for: "xx") == nil)
    }

    @Test func theSmallModelIsTheFastest() throws {
        let levels = DictationCatalog.models.map(\.speedLevel)
        #expect(levels == [5, 3, 2])
    }
}

@Suite struct DictationTriggerTests {
    private let function: UInt = 1 << 23, shift: UInt = 1 << 17, command: UInt = 1 << 20, capsLock: UInt = 1 << 16

    @Test func fnShiftIsTheDefaultAndNeedsExactlyThoseKeys() {
        let trigger = DictationTrigger.standard
        #expect(trigger.display == "fn⇧")
        #expect(trigger.isHeld(flags: function | shift))
        #expect(trigger.isHeld(flags: function | shift | capsLock))
        #expect(!trigger.isHeld(flags: function))
        #expect(!trigger.isHeld(flags: function | shift | command))
    }

    @Test func aSingleModifierIsNotEnough() {
        #expect(DictationTrigger(modifiers: function) == nil)
        #expect(DictationTrigger(modifiers: shift | capsLock) == nil)
    }

    @Test func aKeyShortcutIsNeverHeldByModifiersAlone() {
        let trigger = DictationTrigger(key: KeyShortcut(keyCode: 49, modifiers: (1 << 19), key: "Space"))
        #expect(!trigger.isHeld(flags: 1 << 19))
        #expect(trigger.display == "⌥Space")
    }
}

@Suite struct DictationTextTests {
    @Test func markersAndExtraSpacesAreDropped() {
        #expect(DictationText.cleaned(" Merhaba,  dünya. [BLANK_AUDIO]") == "Merhaba, dünya.")
        #expect(DictationText.cleaned("(Music) Hello there") == "Hello there")
        #expect(DictationText.cleaned("[ Silence ]") == "")
    }

    @Test func whatTheModelWritesOnSilenceIsDropped() {
        #expect(DictationText.cleaned("İzlediğiniz için teşekkür ederim.") == "")
        #expect(DictationText.cleaned(" Altyazı M.K.") == "")
        #expect(DictationText.cleaned("Thank you for watching!") == "")
        // Said as part of something longer, it stays.
        #expect(DictationText.cleaned("Thank you for watching the demo") == "Thank you for watching the demo")
    }

    @Test func aQuietRoomIsSilence() {
        #expect(DictationText.isSilent([0.001, -0.004, 0.009]))
        #expect(!DictationText.isSilent([0.001, 0.2, -0.05]))
        #expect(DictationText.isSilent([]))
    }
}
