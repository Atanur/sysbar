import CoreGraphics
import CoreText
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import SysbarCore

struct TextRecognitionTests {
    private let supported = ["en-US", "tr-TR", "de-DE", "pt-BR", "zh-Hans", "zh-Hant", "ja-JP"]

    @Test func chosenLanguagesKeepTheirOrderAndDropUnsupportedOnes() {
        let result = TextRecognition.languages(chosen: ["tr-TR", "he-IL", "en-US", "tr-TR"], supported: supported)
        #expect(result == ["tr-TR", "en-US"])
    }

    @Test func aChoiceOfDroppedLanguagesFallsBackToDetection() {
        #expect(TextRecognition.languages(chosen: ["he-IL"], supported: supported).isEmpty)
        #expect(TextRecognition.languages(chosen: [], supported: supported).isEmpty)
    }

    @Test func suggestionsFollowPreferredLanguagesThenEnglish() {
        let result = TextRecognition.suggestedLanguages(preferred: ["tr-TR", "de-DE"], supported: supported)
        #expect(result == ["tr-TR", "de-DE", "en-US"])
    }

    @Test func suggestionsMatchByLanguageAndScript() {
        #expect(TextRecognition.suggestedLanguages(preferred: ["pt-PT"], supported: supported) == ["pt-BR", "en-US"])
        #expect(TextRecognition.suggestedLanguages(preferred: ["zh-Hans-CN"], supported: supported) == ["zh-Hans", "en-US"])
        #expect(TextRecognition.suggestedLanguages(preferred: ["zh-Hant-TW"], supported: supported) == ["zh-Hant", "en-US"])
    }

    @Test func suggestionsSkipUnsupportedAndRepeats() {
        let result = TextRecognition.suggestedLanguages(preferred: ["he-IL", "en-GB", "en-US"], supported: supported)
        #expect(result == ["en-US"])
    }

    @Test func linesAreReadTopToBottom() {
        let lines = [
            TextRecognition.Line(text: "second", box: CGRect(x: 0, y: 0.5, width: 0.5, height: 0.1)),
            TextRecognition.Line(text: "first", box: CGRect(x: 0, y: 0.8, width: 0.5, height: 0.1)),
            TextRecognition.Line(text: "third", box: CGRect(x: 0, y: 0.2, width: 0.5, height: 0.1)),
        ]
        #expect(TextRecognition.assemble(lines) == "first\nsecond\nthird")
    }

    @Test func piecesOnTheSameRowAreJoinedLeftToRight() {
        let lines = [
            TextRecognition.Line(text: "world", box: CGRect(x: 0.5, y: 0.801, width: 0.3, height: 0.1)),
            TextRecognition.Line(text: "hello", box: CGRect(x: 0.1, y: 0.8, width: 0.3, height: 0.1)),
            TextRecognition.Line(text: "below", box: CGRect(x: 0.1, y: 0.5, width: 0.3, height: 0.1)),
        ]
        #expect(TextRecognition.assemble(lines) == "hello world\nbelow")
    }

    /// A line of `text` at `top`, `width` wide from the left margin, in a text 0.04 tall per line.
    private func line(_ text: String, top: CGFloat, width: CGFloat) -> TextRecognition.Line {
        TextRecognition.Line(text: text, box: CGRect(x: 0.1, y: top - 0.04, width: width, height: 0.04))
    }

    @Test func linesWrappedWithinAParagraphAreJoinedWithASpace() {
        // The first two lines stop where the next word would not have fitted.
        let lines = [
            line("the quick brown fox jumps", top: 0.9, width: 0.8),
            line("over the lazy dog and", top: 0.85, width: 0.672),
            line("elephants, then", top: 0.8, width: 0.4),
        ]
        #expect(TextRecognition.assemble(lines) == "the quick brown fox jumps over the lazy dog and elephants, then")
    }

    @Test func aShortLineThatCouldHaveTakenTheNextWordKeepsItsBreak() {
        let lines = [
            line("Dear Ali,", top: 0.9, width: 0.2),
            line("This is a long line that fills the whole width", top: 0.85, width: 0.8),
        ]
        #expect(TextRecognition.assemble(lines) == "Dear Ali,\nThis is a long line that fills the whole width")
    }

    @Test func listItemsKeepTheirBreaksEvenAfterAFullLine() {
        let lines = [
            line("a line that runs right up to the margin", top: 0.9, width: 0.8),
            line("- first item", top: 0.85, width: 0.2),
            line("2. second item", top: 0.8, width: 0.2),
        ]
        #expect(TextRecognition.assemble(lines) == "a line that runs right up to the margin\n- first item\n2. second item")
    }

    @Test func aGapBetweenParagraphsKeepsTheBreak() {
        let lines = [
            line("one paragraph that fills the whole width of it", top: 0.9, width: 0.8),
            line("another that starts after a gap", top: 0.7, width: 0.5),
        ]
        #expect(TextRecognition.assemble(lines) == "one paragraph that fills the whole width of it\nanother that starts after a gap")
    }

    @Test func piecesOfARowInColumnsAreNeverJoinedToTheRowBelow() {
        let lines = [
            TextRecognition.Line(text: "Name", box: CGRect(x: 0.1, y: 0.86, width: 0.3, height: 0.04)),
            TextRecognition.Line(text: "Size", box: CGRect(x: 0.6, y: 0.86, width: 0.3, height: 0.04)),
            line("Report.pdf", top: 0.85, width: 0.3),
        ]
        #expect(TextRecognition.assemble(lines) == "Name Size\nReport.pdf")
    }

    @Test func noLinesGiveAnEmptyString() {
        #expect(TextRecognition.assemble([]).isEmpty)
    }
}

struct TextRecognitionImageTests {
    /// Draws `lines` in black on white, large enough for Vision to read.
    private func image(_ lines: [String]) -> CGImage {
        let width = 900, height = 120 * lines.count + 40
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let font = CTFontCreateWithName("Helvetica" as CFString, 72, nil)
        for (index, text) in lines.enumerated() {
            let attributes: [CFString: Any] = [kCTFontAttributeName: font, kCTForegroundColorFromContextAttributeName: true]
            let line = CTLineCreateWithAttributedString(CFAttributedStringCreate(nil, text as CFString, attributes as CFDictionary))
            context.setFillColor(CGColor(gray: 0, alpha: 1))
            context.textPosition = CGPoint(x: 20, y: CGFloat(height - 100 - index * 120))
            CTLineDraw(line, context)
        }
        return context.makeImage()!
    }

    @Test func readsTurkishLinesInOrder() async throws {
        let text = try await TextRecognition.read(image(["Merhaba", "Şükrü ığdır"]), languages: ["tr-TR"])
        // Vision may put both on one line or on two, depending on the Mac; the order must hold.
        let merhaba = try #require(text.range(of: "Merhaba"))
        let second = try #require(text.range(of: "ığdır") ?? text.range(of: "Şükrü"))
        #expect(merhaba.lowerBound < second.lowerBound)
    }

    @Test func detectsLanguageWhenNoneIsChosen() async throws {
        let text = try await TextRecognition.read(image(["Hello world"]), languages: [])
        #expect(text.lowercased().contains("hello"))
    }

    /// The picture `screencapture` writes is deleted as soon as it has been loaded, and an image that
    /// decodes lazily then reads as empty.
    @Test func aPictureStillReadsAfterItsFileIsDeleted() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("sysbar-ocr-test-\(UUID().uuidString).png")
        let destination = try #require(CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image(["Hello world"]), nil)
        #expect(CGImageDestinationFinalize(destination))
        let loaded = try #require(TextRecognition.image(contentsOf: url))
        try FileManager.default.removeItem(at: url)
        let text = try await TextRecognition.read(loaded, languages: [])
        #expect(text.lowercased().contains("hello"))
    }

    @Test func aMissingPictureGivesNoImage() {
        #expect(TextRecognition.image(contentsOf: URL(fileURLWithPath: "/nonexistent/sysbar.png")) == nil)
    }

    @Test func aBlankImageGivesNoText() async throws {
        let text = try await TextRecognition.read(image([""]), languages: [])
        #expect(text.isEmpty)
    }
}
