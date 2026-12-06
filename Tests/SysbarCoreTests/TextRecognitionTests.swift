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

    @Test func readsTurkishLinesInOrder() throws {
        let text = try TextRecognition.recognize(in: image(["Merhaba dünya", "Şükrü ığdır"]), languages: ["tr-TR"])
        #expect(text.contains("Merhaba"))
        let lines = text.split(separator: "\n")
        #expect(lines.count == 2)
        #expect(lines.last?.contains("ığdır") == true || lines.last?.contains("Şükrü") == true)
    }

    @Test func detectsLanguageWhenNoneIsChosen() throws {
        let text = try TextRecognition.recognize(in: image(["Hello world"]), languages: [])
        #expect(text.lowercased().contains("hello"))
    }

    /// The picture `screencapture` writes is deleted as soon as it has been loaded, and an image that
    /// decodes lazily then reads as empty.
    @Test func aPictureStillReadsAfterItsFileIsDeleted() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("sysbar-ocr-test-\(UUID().uuidString).png")
        let destination = try #require(CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image(["Hello world"]), nil)
        #expect(CGImageDestinationFinalize(destination))
        let loaded = try #require(TextRecognition.image(contentsOf: url))
        try FileManager.default.removeItem(at: url)
        let text = try TextRecognition.recognize(in: loaded, languages: [])
        #expect(text.lowercased().contains("hello"))
    }

    @Test func aMissingPictureGivesNoImage() {
        #expect(TextRecognition.image(contentsOf: URL(fileURLWithPath: "/nonexistent/sysbar.png")) == nil)
    }

    @Test func aBlankImageGivesNoText() throws {
        #expect(try TextRecognition.recognize(in: image([""]), languages: []).isEmpty)
    }
}
