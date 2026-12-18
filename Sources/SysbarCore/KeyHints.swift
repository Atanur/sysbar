import Foundation

/// A footer hint such as "↩ Quit · ⌘↩ Force Kill" read as separate key and label pairs, so each
/// shortcut can be drawn as a key cap beside its label.
public enum KeyHints {
    public struct Hint: Equatable, Sendable {
        public let keys: String
        public let title: String

        public init(keys: String, title: String) {
            self.keys = keys
            self.title = title
        }
    }

    private static let keyStarts: Set<Character> = ["↩", "⌘", "⌥", "⇧", "⌃", "⎋", "⇥", "⌫", "←", "→", "↑", "↓"]

    /// Nil when any part does not start with a key symbol, so a sentence stays plain text.
    public static func parse(_ text: String) -> [Hint]? {
        var hints: [Hint] = []
        for part in text.components(separatedBy: " · ") {
            let trimmed = part.trimmingCharacters(in: .whitespaces)
            guard let first = trimmed.first, keyStarts.contains(first) else { return nil }
            let words = trimmed.split(separator: " ", maxSplits: 1).map(String.init)
            hints.append(Hint(keys: words[0], title: words.count > 1 ? words[1] : ""))
        }
        return hints.isEmpty ? nil : hints
    }
}
