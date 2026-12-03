import Foundation

/// A speech model Dictation can use: where to download it, how big it is, and how well and how fast
/// it does. Error rates are word error rates in percent on the FLEURS test set, by language; speed is
/// how many times faster than real time it transcribes on the same machine, which only compares the
/// models with each other.
public struct DictationModel: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let file: String
    public let url: URL
    public let sha256: String
    public let bytes: Int64
    public let speed: Double
    public let errors: [String: Double]

    /// The error rate for `language`, a two-letter code; nil when it was not measured.
    public func error(for language: String) -> Double? { errors[language] }

    /// How well it hears `language`, from 1 to 5; nil when it was not measured.
    public func accuracy(for language: String) -> Int? {
        error(for: language).map(Self.accuracyLevel)
    }

    /// How fast it is, from 1 to 5, against the other models.
    public var speedLevel: Int {
        switch speed {
        case 10...: 5
        case 5..<10: 4
        case 2.5..<5: 3
        case 1.5..<2.5: 2
        default: 1
        }
    }

    /// Five for a word wrong in twenty-five or fewer, one for one in three or more.
    static func accuracyLevel(_ error: Double) -> Int {
        switch error {
        case ..<4: 5
        case ..<8: 4
        case ..<15: 3
        case ..<30: 2
        default: 1
        }
    }
}

/// The models on offer, the languages they are rated in, and the one to start with.
public enum DictationCatalog {
    private static let base = "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/"

    /// The languages a model's rating can be shown for, in the order the picker lists them, by code.
    public static let ratedLanguages = [
        "en", "tr", "de", "fr", "es", "it", "pt", "nl", "ru", "ja", "ko", "zh", "ar", "pl", "uk", "sv",
        "cs", "el", "he", "hi", "id", "vi", "th", "fa", "ro", "hu", "da", "fi", "ca",
    ]

    public static let models: [DictationModel] = [
        DictationModel(
            id: "whisper-small", name: "Whisper Small", file: "ggml-small-q8_0.bin",
            url: URL(string: base + "ggml-small-q8_0.bin")!,
            sha256: "49c8fb02b65e6049d5fa6c04f81f53b867b5ec9540406812c643f177317f779f", bytes: 264_464_607,
            speed: 11.7,
            errors: errors([6.51, 15.95, 9.86, 13.3, 5.92, 7.97, 7.65, 18.48, 11.9, 12.81, 7.7, 23.06, 32.15, 16.82, 20.42, 23.1,
                            40.57, 33.98, 46.06, 42.05, 18.02, 22.47, 22.55, 58.44, 33.88, 42.39, 35.52, 26.48, 14.19])
        ),
        DictationModel(
            id: "whisper-large-v3-turbo", name: "Whisper Large v3 Turbo", file: "ggml-large-v3-turbo-q8_0.bin",
            url: URL(string: base + "ggml-large-v3-turbo-q8_0.bin")!,
            sha256: "317eb69c11673c9de1e1f0d459b253999804ec71ac4c23c17ecf5fbe24e259a1", bytes: 874_188_075,
            speed: 3.1,
            errors: errors([4.38, 6.97, 4.54, 5.51, 3.12, 2.77, 4.17, 5.98, 5.93, 4.82, 5.24, 8.5, 15.48, 5.81, 7.31, 8.72,
                            11.81, 13.26, 29.71, 18.85, 7.2, 9.48, 13.15, 30.56, 10.9, 15.07, 13.6, 8.29, 5.42])
        ),
        DictationModel(
            id: "whisper-large-v3", name: "Whisper Large v3", file: "ggml-large-v3-q5_0.bin",
            url: URL(string: base + "ggml-large-v3-q5_0.bin")!,
            sha256: "d75795ecff3f83b5faa89d1900604ad8c780abd5739fae406de19f23ecd98ad1", bytes: 1_081_140_203,
            speed: 2.0,
            errors: errors([4.03, 6.51, 4.13, 5.39, 2.7, 2.54, 3.88, 5.42, 4.96, 4.81, 4.89, 7.98, 14.92, 4.69, 6.28, 7.8,
                            10.5, 11.53, 26.73, 17.06, 6.08, 8.74, 8.78, 30.11, 9.2, 13.4, 12.48, 7.73, 4.97])
        ),
    ]

    /// The model to offer first: the best balance of accuracy and speed across languages.
    public static let recommended = "whisper-large-v3-turbo"

    public static func model(id: String) -> DictationModel? { models.first { $0.id == id } }

    private static func errors(_ values: [Double]) -> [String: Double] {
        Dictionary(uniqueKeysWithValues: zip(ratedLanguages, values))
    }
}

/// What Dictation's shortcut is: modifiers held on their own, such as fn⇧, or a key with modifiers.
/// Flags are `NSEvent.ModifierFlags` raw values, as in `KeyShortcut`; fn is the function key's flag.
public struct DictationTrigger: Codable, Equatable, Sendable {
    public static let function: UInt = 1 << 23
    private static let shift: UInt = 1 << 17
    private static let control: UInt = 1 << 18
    private static let option: UInt = 1 << 19
    private static let command: UInt = 1 << 20
    static let modifierMask = function | shift | control | option | command

    /// fn and ⇧ held together.
    public static let standard = DictationTrigger(modifiers: function | shift)!

    public let modifiers: UInt
    /// The key pressed with them; nil when the modifiers alone are the shortcut.
    public let key: KeyShortcut?

    /// Modifiers alone, at least two of fn ⌃ ⌥ ⇧ ⌘, so that ordinary typing does not set it off.
    public init?(modifiers: UInt) {
        let held = modifiers & Self.modifierMask
        guard held.nonzeroBitCount >= 2 else { return nil }
        self.modifiers = held
        key = nil
    }

    /// A key with modifiers, registered as a hot key.
    public init(key: KeyShortcut) {
        modifiers = key.modifiers & Self.modifierMask
        self.key = key
    }

    /// Whether `flags`, the modifiers held now, hold this shortcut down: exactly its modifiers, so
    /// that fn⇧ does not go off while ⌘ is also held for something else.
    public func isHeld(flags: UInt) -> Bool {
        key == nil && flags & Self.modifierMask == modifiers
    }

    /// "fn⇧", or the key with its modifiers.
    public var display: String {
        if let key { return key.display }
        let symbols = KeyShortcut(keyCode: 0, modifiers: modifiers & ~Self.function, key: "").display
        return (modifiers & Self.function != 0 ? "fn" : "") + symbols
    }
}

/// Whether the shortcut records while it is held, or starts on one press and stops on the next.
public enum DictationMode: String, CaseIterable, Codable, Sendable {
    case hold, toggle
}

/// Tidies what the model heard into the text to type: no markers for silence or noise, single spaces,
/// no space at the start.
public enum DictationText {
    /// Whisper writes these, in brackets or parentheses, where nobody spoke.
    private static let marker = try! NSRegularExpression(
        pattern: #"\[[^\]]*\]|\((?:music|applause|laughter|silence|noise)[^)]*\)"#, options: [.caseInsensitive]
    )

    /// What the models are known to write, as all they write, when they hear no speech: the credits
    /// and sign-offs of the subtitles they learned from. Compared without case or punctuation.
    private static let phantoms: Set<String> = [
        "izlediginiz icin tesekkur ederim", "izlediginiz icin tesekkurler", "altyazi mk",
        "abone olmayi unutmayin", "thank you for watching", "thanks for watching",
        "subtitles by the amaraorg community", "vielen dank furs zuschauen", "untertitel im auftrag des zdf",
        "merci davoir regarde", "sous-titrage st 501", "gracias por ver el video", "продолжение следует",
    ]

    /// The text to type: tidied, and empty when it is only something the model writes on silence.
    public static func cleaned(_ text: String) -> String {
        let range = NSRange(text.startIndex..., in: text)
        let unmarked = marker.stringByReplacingMatches(in: text, range: range, withTemplate: " ")
        let tidy = unmarked.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return phantoms.contains(key(tidy)) ? "" : tidy
    }

    private static func key(_ text: String) -> String {
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en"))
            .replacingOccurrences(of: "ı", with: "i")
        return String(folded.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) || $0 == " " || $0 == "-" })
            .split(separator: " ").joined(separator: " ")
    }

    /// Below this, at its loudest, a recording holds no speech: the microphone heard a quiet room.
    static let silence: Float = 0.015

    /// Whether `samples` are too quiet to hold speech, which is not worth sending to a model that
    /// would make something up.
    public static func isSilent(_ samples: [Float]) -> Bool {
        samples.allSatisfy { abs($0) < silence }
    }
}
