import Foundation

/// The last Translate source → target pair, kept for the one-click quick pick. Source may be "auto".
public struct TranslatePair: Codable, Equatable, Sendable {
    public var source: String
    public var target: String

    public init(source: String, target: String) {
        self.source = source
        self.target = target
    }
}

/// The two languages used most recently in Translate, and the last pair, kept between launches.
public struct TranslateRecents: Codable, Equatable, Sendable {
    /// How many distinct languages the Recent menus keep.
    public static let limit = 2

    /// Distinct Google language codes, newest first; never includes "auto".
    public private(set) var languages: [String]
    /// The last source → target pair that was translated or swapped to.
    public private(set) var lastPair: TranslatePair?

    public init(languages: [String] = [], lastPair: TranslatePair? = nil) {
        self.languages = Array(Self.normalized(languages).prefix(Self.limit))
        self.lastPair = lastPair.flatMap(Self.normalizedPair)
    }

    public var isEmpty: Bool { languages.isEmpty }

    private static func normalized(_ codes: [String]) -> [String] {
        var result: [String] = []
        for code in codes where code != "auto" && GoogleTranslate.languages.contains(code) {
            if !result.contains(code) { result.append(code) }
        }
        return result
    }

    private static func normalizedPair(_ pair: TranslatePair) -> TranslatePair? {
        guard GoogleTranslate.languages.contains(pair.target) else { return nil }
        guard pair.source == "auto" || GoogleTranslate.languages.contains(pair.source) else { return nil }
        guard pair.source != pair.target else { return nil }
        return pair
    }

    /// Moves a newly chosen language to the front, keeping only two distinct languages.
    public func recording(language code: String) -> TranslateRecents {
        guard code != "auto", GoogleTranslate.languages.contains(code) else { return self }
        let next = [code] + languages.filter { $0 != code }
        return TranslateRecents(languages: next, lastPair: lastPair)
    }

    /// Records a used pair: its resolved source and target become the recent languages, and the pair
    /// is kept for the quick pick. Same-language pairs are ignored.
    public func recording(source: String, target: String, detected: String? = nil) -> TranslateRecents {
        guard GoogleTranslate.languages.contains(target) else { return self }
        let resolvedSource: String?
        if source == "auto" {
            if let detected, detected == target { return self }
            resolvedSource = detected.flatMap { GoogleTranslate.languages.contains($0) ? $0 : nil }
        } else {
            guard GoogleTranslate.languages.contains(source), source != target else { return self }
            resolvedSource = source
        }
        var next: [String] = []
        if let resolvedSource, GoogleTranslate.languages.contains(resolvedSource), resolvedSource != target {
            next.append(resolvedSource)
        }
        next.append(target)
        next.append(contentsOf: languages)
        return TranslateRecents(languages: next, lastPair: TranslatePair(source: source, target: target))
    }

    /// The language to turn to when an auto-detected source already matches the target: the other
    /// language of the recent pair, else the first preferred language that differs, else any Google
    /// language that differs. Never returns `detected`, `target` or one already attempted.
    public func fallbackTarget(
        detected: String, current target: String, preferred: [String], excluding attempted: Set<String> = []
    ) -> String? {
        let candidates = languages + preferred + ["en"] + GoogleTranslate.languages
        return candidates.first { code in
            code != "auto" && code != detected && code != target && !attempted.contains(code)
                && GoogleTranslate.languages.contains(code)
        }
    }
}

/// The languages after a selection or swap, and whether the text and result trade sides.
public struct TranslateChoice: Equatable, Sendable {
    public var source: String
    public var target: String
    /// True when the text and result should swap places after the languages did.
    public var swapsText: Bool

    public init(source: String, target: String, swapsText: Bool = false) {
        self.source = source
        self.target = target
        self.swapsText = swapsText
    }
}

/// The language rules of Translate: same-language selections swap, auto-detection never copies,
/// and a swapped pair always holds two different languages.
public enum TranslateDirection {
    /// The explicit swap button: old target becomes source and the old source (or detected language)
    /// becomes target. Does nothing when there is no known source to swap with.
    public static func swapped(
        source: String, target: String, detected: String?, recents: TranslateRecents, preferred: [String]
    ) -> TranslateChoice {
        guard GoogleTranslate.languages.contains(target) else {
            return TranslateChoice(source: source, target: target)
        }
        guard source != "auto" || detected != nil else {
            return TranslateChoice(source: source, target: target)
        }
        return swap(source: source, target: target, detected: detected, recents: recents, preferred: preferred)
    }

    /// Picking a language for the source side. Picking the target language means swap.
    public static func selectingSource(
        _ code: String, source: String, target: String, detected: String?, recents: TranslateRecents, preferred: [String]
    ) -> TranslateChoice {
        guard code == "auto" || GoogleTranslate.languages.contains(code) else {
            return TranslateChoice(source: source, target: target)
        }
        guard code != source else { return TranslateChoice(source: source, target: target) }
        if code != "auto", code == target {
            return swap(source: source, target: target, detected: detected, recents: recents, preferred: preferred)
        }
        return TranslateChoice(source: code, target: target)
    }

    /// Picking a language for the target side. Picking the source language means swap, and with an
    /// auto source, picking the detected language turns to the other language instead of copying.
    public static func selectingTarget(
        _ code: String, source: String, target: String, detected: String?, recents: TranslateRecents, preferred: [String]
    ) -> TranslateChoice {
        guard code != "auto", GoogleTranslate.languages.contains(code) else {
            return TranslateChoice(source: source, target: target)
        }
        guard code != target else { return TranslateChoice(source: source, target: target) }
        if source != "auto", code == source {
            return swap(source: source, target: target, detected: detected, recents: recents, preferred: preferred)
        }
        if source == "auto", let detected, code == detected {
            let other = recents.fallbackTarget(detected: detected, current: code, preferred: preferred)
                ?? GoogleTranslate.languages.first { $0 != code } ?? code
            return TranslateChoice(source: source, target: other)
        }
        return TranslateChoice(source: source, target: code)
    }

    /// The target to retry with when an auto source was detected as the target language; nil when
    /// the response was a real translation (or no different language is left to try).
    public static func autoFallback(
        detected: String, target: String, recents: TranslateRecents, preferred: [String],
        excluding attempted: Set<String> = []
    ) -> String? {
        guard detected == target else { return nil }
        return recents.fallbackTarget(detected: detected, current: target, preferred: preferred, excluding: attempted)
    }

    /// Whether a result is a translation between two different languages rather than a copy.
    public static func isRealTranslation(source: String, target: String, detected: String?) -> Bool {
        guard target != "auto", GoogleTranslate.languages.contains(target) else { return false }
        if source == "auto" {
            guard let detected else { return true }
            return detected != target
        }
        return GoogleTranslate.languages.contains(source) && source != target
    }

    private static func swap(
        source: String, target: String, detected: String?, recents: TranslateRecents, preferred: [String]
    ) -> TranslateChoice {
        let newSource = target
        let candidate = source == "auto" ? detected : source
        let newTarget: String
        if let candidate, candidate != "auto", candidate != newSource, GoogleTranslate.languages.contains(candidate) {
            newTarget = candidate
        } else {
            newTarget = recents.fallbackTarget(detected: newSource, current: newSource, preferred: preferred)
                ?? GoogleTranslate.languages.first { $0 != newSource } ?? newSource
        }
        return TranslateChoice(source: newSource, target: newTarget, swapsText: true)
    }
}
