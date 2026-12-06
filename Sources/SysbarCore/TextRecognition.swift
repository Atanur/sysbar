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
    /// table or a chat bubble). Rows are separated by a newline.
    static func assemble(_ lines: [Line]) -> String {
        let ordered = lines.sorted { $0.box.midY > $1.box.midY }
        var rows: [[Line]] = []
        for line in ordered {
            if let last = rows.last?.first, abs(last.box.midY - line.box.midY) < max(last.box.height, line.box.height) / 2 {
                rows[rows.count - 1].append(line)
            } else {
                rows.append([line])
            }
        }
        return rows
            .map { $0.sorted { $0.box.minX < $1.box.minX }.map(\.text).joined(separator: " ") }
            .joined(separator: "\n")
    }
}
