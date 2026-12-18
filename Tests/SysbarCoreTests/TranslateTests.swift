import Foundation
import Testing
@testable import SysbarCore

@Suite struct TranslateRecentsTests {
    @Test func keepsTwoDistinctLanguagesMostRecentFirst() {
        var recents = TranslateRecents()
        recents = recents.recording(language: "en")
        recents = recents.recording(language: "tr")
        #expect(recents.languages == ["tr", "en"])
        // Picking the older one again moves it first without duplicating it.
        recents = recents.recording(language: "en")
        #expect(recents.languages == ["en", "tr"])
        // A third distinct language drops the oldest, keeping the cap at two.
        recents = recents.recording(language: "de")
        #expect(recents.languages == ["de", "en"])
        #expect(Set(recents.languages).count == 2)
    }

    @Test func ignoresAutoAndUnknownLanguages() {
        let recents = TranslateRecents(languages: ["auto", "xx", "tr"])
            .recording(language: "auto")
            .recording(language: "xx")
        #expect(recents.languages == ["tr"])
        #expect(recents.lastPair == nil)
    }

    @Test func recordsTheResolvedPairAndAutoSource() {
        let recents = TranslateRecents().recording(source: "auto", target: "tr", detected: "en")
        #expect(recents.languages == ["en", "tr"])
        #expect(recents.lastPair == TranslatePair(source: "auto", target: "tr"))
        let next = recents.recording(source: "tr", target: "en")
        #expect(next.languages == ["tr", "en"])
        #expect(next.lastPair == TranslatePair(source: "tr", target: "en"))
    }

    @Test func ignoresSameLanguagePairs() {
        let recents = TranslateRecents(languages: ["en", "tr"], lastPair: TranslatePair(source: "en", target: "tr"))
        #expect(recents.recording(source: "en", target: "en") == recents)
        #expect(recents.recording(source: "auto", target: "en", detected: "en") == recents)
        #expect(TranslateRecents(lastPair: TranslatePair(source: "tr", target: "tr")).lastPair == nil)
    }

    @Test func survivesEncodingAndStoringInPreferences() throws {
        let recents = TranslateRecents(languages: ["tr", "en"], lastPair: TranslatePair(source: "en", target: "tr"))
        let name = "TranslateRecentsTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(try JSONEncoder().encode(recents), forKey: "commandBarTranslateRecent")
        let loaded = defaults.data(forKey: "commandBarTranslateRecent")
            .flatMap { try? JSONDecoder().decode(TranslateRecents.self, from: $0) }
        #expect(loaded == recents)
    }

    @Test func prefersTheOtherRecentLanguageThenTheNextPreferred() {
        let recents = TranslateRecents(languages: ["en", "tr"], lastPair: TranslatePair(source: "tr", target: "en"))
        #expect(recents.fallbackTarget(detected: "en", current: "en", preferred: ["de", "fr"]) == "tr")
        #expect(TranslateRecents().fallbackTarget(detected: "en", current: "en", preferred: ["fr", "de"]) == "fr")
        // Never falls back to the same language or one already attempted.
        let excluded = recents.fallbackTarget(detected: "en", current: "en", preferred: ["fr"], excluding: ["tr"])
        #expect(excluded == "fr")
        let other = recents.fallbackTarget(detected: "en", current: "en", preferred: [], excluding: ["tr"])
        #expect(other != "en" && other != "tr")
        #expect(other != nil)
    }
}

@Suite struct TranslateDirectionTests {
    private let empty = TranslateRecents()
    private let preferred = ["en", "de"]

    @Test func pickingTheSameLanguageOnEitherSideSwaps() {
        let target = TranslateDirection.selectingTarget(
            "tr", source: "tr", target: "en", detected: nil, recents: empty, preferred: preferred
        )
        #expect(target == TranslateChoice(source: "en", target: "tr", swapsText: true))

        let source = TranslateDirection.selectingSource(
            "en", source: "tr", target: "en", detected: nil, recents: empty, preferred: preferred
        )
        #expect(source == TranslateChoice(source: "en", target: "tr", swapsText: true))

        // Swapping keeps two different languages even when the detected language matches.
        let noHistory = TranslateDirection.swapped(
            source: "auto", target: "tr", detected: "tr", recents: empty, preferred: preferred
        )
        #expect(noHistory.source != noHistory.target)
        #expect(noHistory.swapsText)
    }

    @Test func theSwapButtonAlwaysLeavesTwoDifferentLanguages() {
        let swapped = TranslateDirection.swapped(
            source: "auto", target: "tr", detected: "en", recents: empty, preferred: preferred
        )
        #expect(swapped == TranslateChoice(source: "tr", target: "en", swapsText: true))

        // With auto and no detected language there is nothing to swap with.
        let unknown = TranslateDirection.swapped(
            source: "auto", target: "tr", detected: nil, recents: empty, preferred: preferred
        )
        #expect(!unknown.swapsText)
        #expect(unknown.target == "tr")

        // Selecting the source equal to the target when the old source was auto still resolves to
        // another language rather than leaving a same-language pair.
        let fromAuto = TranslateDirection.selectingSource(
            "tr", source: "auto", target: "tr", detected: nil, recents: empty, preferred: preferred
        )
        #expect(fromAuto.source == "tr")
        #expect(fromAuto.target != "tr")
        #expect(fromAuto.swapsText)
    }

    @Test func autoDetectedTargetFallsBackToTheOtherRecentLanguage() {
        let recents = TranslateRecents(languages: ["en", "tr"], lastPair: TranslatePair(source: "tr", target: "en"))
        let choice = TranslateDirection.selectingTarget(
            "en", source: "auto", target: "tr", detected: "en", recents: recents, preferred: ["de"]
        )
        #expect(choice == TranslateChoice(source: "auto", target: "tr"))
        // If the current target already differs, a real request is kept.
        let keep = TranslateDirection.selectingTarget(
            "tr", source: "auto", target: "tr", detected: "en", recents: recents, preferred: ["de"]
        )
        #expect(keep.source == "auto" && keep.target == "tr")
    }

    @Test func autoDetectedSameAsTargetResolvesWithoutLooping() {
        let recents = TranslateRecents(languages: ["en", "tr"])
        let first = TranslateDirection.autoFallback(
            detected: "en", target: "en", recents: recents, preferred: ["de"]
        )
        #expect(first == "tr")
        // A real translation response (detected != target) is never retried.
        #expect(TranslateDirection.autoFallback(detected: "en", target: "tr", recents: recents, preferred: ["de"]) == nil)
        // If detection somehow matches again, the previously tried target is not picked again.
        let retried = TranslateDirection.autoFallback(
            detected: "tr", target: "tr", recents: recents, preferred: ["de"], excluding: ["tr", "en"]
        )
        #expect(retried == "de")
        #expect(retried != "tr")
    }

    @Test func onlyTranslationsFromOneLanguageToAnotherAreReal() {
        #expect(TranslateDirection.isRealTranslation(source: "en", target: "tr", detected: "en"))
        #expect(!TranslateDirection.isRealTranslation(source: "en", target: "en", detected: "en"))
        #expect(TranslateDirection.isRealTranslation(source: "auto", target: "tr", detected: "en"))
        #expect(!TranslateDirection.isRealTranslation(source: "auto", target: "en", detected: "en"))
        #expect(!TranslateDirection.isRealTranslation(source: "auto", target: "auto", detected: "en"))
    }
}
