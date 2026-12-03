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
        #expect(levels == [5, 5, 3, 3, 3, 2])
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

    @Test func fixesReplaceWholeWordsWhateverTheirCase() {
        let fixes = [
            DictationReplacement(heard: "sis bar", written: "Sysbar"),
            DictationReplacement(heard: "seçilimetin", written: "seçili metin"),
            DictationReplacement(heard: "", written: "ignored"),
        ]
        #expect(DictationText.applying(fixes, to: "Sis bar ile seçilimetin alanı") == "Sysbar ile seçili metin alanı")
        // Part of a longer word is left alone.
        #expect(DictationText.applying([DictationReplacement(heard: "bar", written: "X")], to: "barlar bar") == "barlar X")
        // What is written is taken as it is, even with a dollar sign.
        #expect(DictationText.applying([DictationReplacement(heard: "price", written: "$5")], to: "the price") == "the $5")
    }

    @Test func wordsBecomeOneSentenceNotAList() {
        #expect(DictationText.prompt(for: []) == nil)
        #expect(DictationText.prompt(for: [" Sysbar ", "", "Atanur", "sysbar"]) == "Words that may come up: Sysbar, Atanur.")
        let many = Array(0..<200).map { "Kubernetes\($0)" }
        #expect((DictationText.prompt(for: many)?.count ?? 0) <= 401)
    }

    @Test func aQuietRoomIsSilence() {
        #expect(DictationText.isSilent([0.001, -0.004, 0.009]))
        #expect(!DictationText.isSilent([0.001, 0.2, -0.05]))
        #expect(DictationText.isSilent([]))
    }
}

@Suite struct DictationQuietTests {
    @Test func loweringKeepsAFifthAndMutingSilences() {
        #expect(DictationQuiet.off.volume(from: 0.8) == nil)
        #expect(abs((DictationQuiet.lower.volume(from: 0.5) ?? 0) - 0.1) < 0.0001)
        #expect(DictationQuiet.mute.volume(from: 0.5) == 0)
    }
}

@Suite struct DictationStyleTests {
    private let sentence = "İyi akşamlar. Yarın öğle yemeğine müsait misin? Haber ver."

    @Test func formalLeavesTheTextAsWritten() {
        #expect(DictationStyle.formal.apply(to: sentence, language: "tr") == sentence)
    }

    @Test func casualDropsOnlyTheLastFullStop() {
        #expect(DictationStyle.casual.apply(to: sentence, language: "tr") == "İyi akşamlar. Yarın öğle yemeğine müsait misin? Haber ver")
        #expect(DictationStyle.casual.apply(to: "Wait...", language: "en") == "Wait...")
    }

    @Test func veryCasualLowersWithTheLanguagesOwnLetters() {
        #expect(DictationStyle.veryCasual.apply(to: "İzmir'e Iğdır'dan.", language: "tr") == "izmir'e ığdır'dan")
        #expect(DictationStyle.veryCasual.apply(to: "See You.", language: "en") == "see you")
    }

    @Test func excitedEndsWithAnExclamationUnlessItAsks() {
        #expect(DictationStyle.excited.apply(to: "We shipped it.", language: "en") == "We shipped it!")
        #expect(DictationStyle.excited.apply(to: "Are you in?", language: "en") == "Are you in?")
        #expect(DictationStyle.excited.apply(to: "Great", language: "en") == "Great!")
    }
}
