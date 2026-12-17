import CoreGraphics
import Foundation
import ImageIO
import Vision

/// Which languages the text reader looks for, and how it reads an image. Everything runs on this
/// Mac through the system's Vision framework; nothing is sent anywhere.
public enum TextRecognition {
    /// Languages Vision can read at its accurate level, as BCP 47 codes ("en-US", "zh-Hans"). The
    /// list belongs to the macOS version, so it is asked for rather than written down.
    public static func supportedLanguages() -> [String] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        return (try? request.supportedRecognitionLanguages()) ?? []
    }

    /// The languages to read for a stored choice: the chosen ones Vision still supports, in the
    /// order chosen. Empty means "detect the language", which is also what a choice made of languages
    /// a later macOS dropped falls back to.
    public static func languages(chosen: [String], supported: [String]) -> [String] {
        var seen = Set<String>()
        return chosen.filter { supported.contains($0) && seen.insert($0).inserted }
    }

    /// Languages to offer first time: those in the user's preferred languages that Vision reads,
    /// then English, without repeats. Matches by exact code, then by language and script
    /// ("pt-PT" finds "pt-BR"; "zh-Hans-CN" finds "zh-Hans").
    public static func suggestedLanguages(preferred: [String], supported: [String]) -> [String] {
        var result: [String] = []
        func add(_ code: String) { if !result.contains(code) { result.append(code) } }
        for tag in preferred {
            if supported.contains(tag) { add(tag); continue }
            let parts = tag.split(separator: "-").map(String.init)
            guard let language = parts.first else { continue }
            let script = parts.dropFirst().first { $0.count == 4 }
            let match = supported.first { candidate in
                let c = candidate.split(separator: "-").map(String.init)
                guard c.first == language else { return false }
                if let script { return c.dropFirst().contains(script) }
                return true
            }
            if let match { add(match) }
        }
        if let english = supported.first(where: { $0.hasPrefix("en") }) { add(english) }
        return result
    }

    /// The picture in a file, fully decoded and held in memory, so the file can be deleted at once.
    /// An image made straight from a file decodes only when it is first drawn or read, and by then a
    /// deleted file leaves it empty.
    public static func image(contentsOf url: URL) -> CGImage? {
        guard let data = try? Data(contentsOf: url),
              let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
    }

    /// Where Vision runs. Its `perform` blocks while Vision itself waits on Swift's shared threads, so
    /// it must not run on one of them: with every shared thread blocked the same way, nothing goes on.
    private static let queue = DispatchQueue(label: "com.atanur.sysbar.text-recognition", qos: .userInitiated)

    /// Reads the text in `image` off Swift's shared threads, as `recognize(in:languages:)` does.
    public static func read(_ image: CGImage, languages: [String]) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                continuation.resume(with: Result { try recognize(in: image, languages: languages) })
            }
        }
    }

    /// Reads the text in `image`, top to bottom, one line per row. `languages` empty lets Vision
    /// detect the language. Throws if Vision fails; returns an empty string when it sees no text.
    public static func recognize(in image: CGImage, languages: [String]) throws -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        if languages.isEmpty {
            request.automaticallyDetectsLanguage = true
        } else {
            request.recognitionLanguages = languages
            request.automaticallyDetectsLanguage = false
        }
        try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        let lines = (request.results ?? []).compactMap { observation -> Line? in
            observation.topCandidates(1).first.map { Line(text: $0.string, box: observation.boundingBox) }
        }
        return assemble(lines)
    }

    /// One recognised line and where it sits: Vision's boxes are normalised with the origin at the
    /// bottom left.
    struct Line: Equatable {
        var text: String
        var box: CGRect
    }

    /// Puts lines in reading order and joins them. Lines whose vertical centres fall within half a
    /// line height of each other are one row, read left to right (for text split into columns of a
    /// table or a chat bubble). A row that was only wrapped is joined to the next with a space, so a
    /// paragraph comes out as one line; every other row ends in a newline.
    static func assemble(_ lines: [Line]) -> String {
        let ordered = lines.sorted { $0.box.midY > $1.box.midY }
        var grouped: [[Line]] = []
        for line in ordered {
            if let last = grouped.last?.first, abs(last.box.midY - line.box.midY) < max(last.box.height, line.box.height) / 2 {
                grouped[grouped.count - 1].append(line)
            } else {
                grouped.append([line])
            }
        }
        let rows = grouped.map { Row(pieces: $0.sorted { $0.box.minX < $1.box.minX }) }
        // The margin the text wraps at: the right edge of its longest line.
        let margin = rows.map(\.box.maxX).max() ?? 0
        var output = ""
        for (index, row) in rows.enumerated() {
            if index > 0 { output += separator(after: rows[index - 1], before: row, margin: margin) }
            output += row.text
        }
        return output
    }

    /// A row of one or more pieces read left to right.
    private struct Row {
        let pieces: [Line]
        var text: String { pieces.map(\.text).joined(separator: " ") }
        var box: CGRect { pieces.dropFirst().reduce(pieces[0].box) { $0.union($1.box) } }
    }

    /// How close lines must be, in line heights, to belong to one paragraph.
    private static let paragraphGap: CGFloat = 0.8
    /// Room beyond the next word's estimated width that still counts as "it would not have fitted":
    /// letters differ in width, so the estimate from the line's average is loose.
    private static let wrapTolerance: CGFloat = 1.25

    /// What goes between two rows: a space when the upper only wrapped to the lower (it is close,
    /// neither is a column or a list item, and the upper left no room for the lower's first word), or
    /// nothing after a hyphen that split a word; otherwise a newline.
    private static func separator(after upper: Row, before lower: Row, margin: CGFloat) -> String {
        let height = max(upper.box.height, lower.box.height)
        guard upper.pieces.count == 1, lower.pieces.count == 1,
              upper.box.minY - lower.box.maxY < height * paragraphGap,
              !startsListItem(lower.text) else { return "\n" }
        let firstWord = lower.text.prefix { !$0.isWhitespace }
        let characterWidth = upper.box.width / CGFloat(max(upper.text.count, 1))
        let room = margin - upper.box.maxX
        guard room < CGFloat(firstWord.count + 1) * characterWidth * wrapTolerance else { return "\n" }
        return upper.text.hasSuffix("-") ? "" : " "
    }

    /// Whether a line opens with a bullet or a number, so it starts an item rather than continuing text.
    private static func startsListItem(_ text: String) -> Bool {
        text.range(of: #"^\s*([-•*–·]|\d{1,3}[.)])\s"#, options: .regularExpression) != nil
    }
}
