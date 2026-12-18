import Foundation
import Testing
@testable import SysbarCore

@Suite struct ColorConversionTests {
    private let orange = ColorValue(red: 1, green: 136.0 / 255.0, blue: 0)

    @Test func hexAndRGBUseEightBitComponents() {
        #expect(orange.hexString == "#FF8800")
        #expect(orange.rgbString == "rgb(255, 136, 0)")
        #expect(ColorValue(red: 0, green: 0, blue: 0).hexString == "#000000")
        #expect(ColorValue(red: 1, green: 1, blue: 1).hexString == "#FFFFFF")
    }

    @Test func HSLHandlesPrimariesAndGrays() {
        #expect(ColorValue(red: 1, green: 0, blue: 0).hslString == "hsl(0, 100%, 50%)")
        #expect(ColorValue(red: 0, green: 1, blue: 0).hslString == "hsl(120, 100%, 50%)")
        #expect(ColorValue(red: 0, green: 0, blue: 1).hslString == "hsl(240, 100%, 50%)")
        #expect(ColorValue(red: 0.5, green: 0.5, blue: 0.5).hslString == "hsl(0, 0%, 50%)")
    }

    @Test func OKLCHOfRedMatchesTheKnownValue() {
        let value = ColorValue(red: 1, green: 0, blue: 0).oklch
        #expect(abs(value.lightness - 0.628) < 0.001)
        #expect(abs(value.chroma - 0.258) < 0.003)
        #expect(abs(value.hue - 29.2) < 0.5)
        #expect(ColorValue(red: 1, green: 0, blue: 0).oklchString == "oklch(0.628 0.258 29.2)")
    }

    @Test func displayP3ConvertsSRGBAndBack() {
        let p3 = ColorValue(red: 1, green: 0, blue: 0).displayP3
        #expect(abs(p3.red - 0.9175) < 0.002)
        #expect(abs(p3.green - 0.2003) < 0.002)
        #expect(abs(p3.blue - 0.1386) < 0.002)
        let white = ColorValue(red: 1, green: 1, blue: 1).displayP3
        #expect(abs(white.red - 1) < 1e-4 && abs(white.green - 1) < 1e-4 && abs(white.blue - 1) < 1e-4)
        // A pure P3 red round-trips through the extended sRGB storage.
        let parsed = ColorValue.parse("color(display-p3 1 0 0)")
        #expect(parsed != nil)
        #expect(parsed?.formatted(as: .displayP3) == "color(display-p3 1.000 0.000 0.000)")
        // And clips to red in the sRGB formats.
        #expect(parsed?.hexString == "#FF0000")
    }

    @Test func snippetsWrapTheColor() {
        #expect(orange.swiftSnippet == "Color(red: 1.000, green: 0.533, blue: 0.000)")
        #expect(orange.cssSnippet == "color: #FF8800;")
        #expect(orange.formatted(as: .hex) == "#FF8800")
        #expect(orange.formatted(as: .rgb) == "rgb(255, 136, 0)")
        #expect(orange.formatted(as: .hsl) == "hsl(32, 100%, 50%)")
        #expect(orange.formatted(as: .oklch).hasPrefix("oklch("))
        #expect(orange.formatted(as: .displayP3).hasPrefix("color(display-p3 "))
        #expect(orange.formatted(as: .swift).hasPrefix("Color(red: "))
        #expect(orange.formatted(as: .css) == "color: #FF8800;")
        #expect(ColorFormat.allCases.map(\.title) == ["HEX", "RGB", "HSL", "OKLCH", "Display P3", "Swift", "CSS"])
    }

    @Test func parsesHexInThreeSixAndEightDigits() {
        #expect(ColorValue.parse("#FF8800") == orange)
        #expect(ColorValue.parse("ff8800") == nil)
        #expect(ColorValue.parse("#F80")?.hexString == "#FF8800")
        #expect(ColorValue.parse("#FF8800FF") == orange)
        #expect(ColorValue.parse("0xFF8800") == orange)
        #expect(ColorValue.parse("#12") == nil)
        #expect(ColorValue.parse("#GG8800") == nil)
    }

    @Test func parsesRGBAndHSLInLegacyAndModernSyntax() {
        #expect(ColorValue.parse("rgb(255, 136, 0)") == orange)
        #expect(ColorValue.parse("rgba(255 136 0 / 50%)") == orange)
        #expect(ColorValue.parse("rgb(100% 0% 0%)")?.hexString == "#FF0000")
        #expect(ColorValue.parse("rgb(255, 0)") == nil)
        #expect(ColorValue.parse("hsl(120, 100%, 50%)")?.hexString == "#00FF00")
        #expect(ColorValue.parse("hsla(240 100% 50% / 50%)")?.hexString == "#0000FF")
        #expect(ColorValue.parse("hsl(0 0% 50%)")?.hexString == "#808080")
    }

    @Test func parsesOKLCHAndDisplayP3() throws {
        let red = try #require(ColorValue.parse("oklch(0.628 0.258 29.2)"))
        #expect(abs(red.red - 1) < 0.02)
        #expect(abs(red.green) < 0.02)
        #expect(abs(red.blue) < 0.02)
        #expect(ColorValue.parse("oklch(0.7 0.1)") == nil)
        let p3 = try #require(ColorValue.parse("display-p3(0.5 0.5 0.5)"))
        #expect(abs(p3.red - 0.5) < 0.002)
        #expect(ColorValue.parse("color(srgb 1 0 0)") == nil)
    }

    @Test func parsesNamesAndFindsTheNearestOne() throws {
        #expect(ColorValue.parse("red")?.hexString == "#FF0000")
        #expect(ColorValue.parse("RebeccaPurple")?.hexString == "#663399")
        #expect(ColorValue.parse("Light Blue")?.hexString == "#ADD8E6")
        #expect(ColorValue.parse("definitely not a color") == nil)
        #expect(ColorNames.nearest(to: ColorValue(red: 1, green: 0.01, blue: 0))?.name == "Red")
        #expect(ColorNames.all.allSatisfy { !$0.name.isEmpty })
    }

    @Test func colorValuesSurviveCodingAndClamping() throws {
        let color = ColorValue(red: 1.2, green: -0.1, blue: 0.333333333)
        let loaded = try JSONDecoder().decode(ColorValue.self, from: JSONEncoder().encode(color))
        #expect(loaded == color)
        #expect(ColorValue(red: 1.2, green: -0.1, blue: 0.333333333).clamped.hexString == "#FF0055")
    }
}

@Suite struct ColorHistoryTests {
    private let red = ColorValue(red: 1, green: 0, blue: 0)
    private let green = ColorValue(red: 0, green: 1, blue: 0)
    private let blue = ColorValue(red: 0, green: 0, blue: 1)

    @Test func newColorsComeFirstAndRepeatsMoveUpKeepingTheirDetails() {
        var history = ColorHistory()
        let first = history.add(red, at: Date(timeIntervalSince1970: 1))
        history.add(green, at: Date(timeIntervalSince1970: 2))
        #expect(history.entries.map(\.color) == [green, red])
        let group = history.addGroup("Brand")
        history.setGroup(group?.id, for: first.id)
        history.toggleFavourite(first.id)
        let again = history.add(red, at: Date(timeIntervalSince1970: 3))
        #expect(history.entries.map(\.color) == [red, green])
        #expect(again.id == first.id)
        #expect(again.isFavourite)
        #expect(again.groupID == group?.id)
        #expect(again.date == Date(timeIntervalSince1970: 3))
    }

    @Test func historyStaysShortButKeepsFavorites() {
        var history = ColorHistory()
        let favorite = history.add(ColorValue(red: 0.25, green: 0.25, blue: 0.25), at: Date(timeIntervalSince1970: 0))
        history.toggleFavourite(favorite.id)
        for index in 0..<(ColorHistory.limit + 10) {
            let value = Double(index) / Double(ColorHistory.limit + 10)
            history.add(ColorValue(red: value, green: 0, blue: 0), at: Date(timeIntervalSince1970: Double(index + 1)))
        }
        #expect(history.entries.count == ColorHistory.limit)
        #expect(history.entries.contains { $0.id == favorite.id })
        #expect(history.favourites.map(\.id) == [favorite.id])
    }

    @Test func groupsCanBeAddedRenamedAndRemoved() throws {
        var history = ColorHistory()
        let entry = history.add(red)
        let blank = history.addGroup("  ")
        #expect(blank == nil)
        let added = history.addGroup(" Brand ")
        let group = try #require(added)
        #expect(group.name == "Brand")
        let duplicate = history.addGroup("brand")
        #expect(duplicate == nil)
        history.setGroup(group.id, for: entry.id)
        #expect(history.entries.first?.groupID == group.id)
        history.renameGroup(group.id, to: "Work")
        #expect(history.groups.first?.name == "Work")
        history.removeGroup(group.id)
        #expect(history.groups.isEmpty)
        #expect(history.entries.first?.groupID == nil)
        #expect(history.entries.first?.id == entry.id)
    }

    @Test func removingAndClearingDropTheRightEntries() {
        var history = ColorHistory()
        let first = history.add(red)
        history.add(green)
        history.remove(first.id)
        #expect(history.entries.map(\.color) == [green])
        history.clear()
        #expect(history.entries.isEmpty)
        #expect(history.groups.isEmpty)
    }

    @Test func historyAndGroupsSurviveCoding() throws {
        var history = ColorHistory()
        let entry = history.add(red, at: Date(timeIntervalSince1970: 5))
        let added = history.addGroup("Brand")
        let group = try #require(added)
        history.setGroup(group.id, for: entry.id)
        history.toggleFavourite(entry.id)
        let loaded = try JSONDecoder().decode(ColorHistory.self, from: JSONEncoder().encode(history))
        #expect(loaded == history)
    }
}
