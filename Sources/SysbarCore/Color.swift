import Foundation

/// An sRGB color, in the extended sRGB space: components are usually 0...1, but a Display P3
/// color converted to sRGB may fall a little outside the gamut.
public struct ColorValue: Codable, Equatable, Hashable, Sendable {
    public var red: Double
    public var green: Double
    public var blue: Double

    public init(red: Double, green: Double, blue: Double) {
        self.red = Self.stored(red)
        self.green = Self.stored(green)
        self.blue = Self.stored(blue)
    }

    /// A color from Display P3 components, converted to sRGB.
    public init(displayP3Red: Double, green: Double, blue: Double) {
        let linear = Self.p3ToSRGB(Self.srgbToLinear(displayP3Red), Self.srgbToLinear(green), Self.srgbToLinear(blue))
        self.init(
            red: Self.linearToSRGB(linear.0),
            green: Self.linearToSRGB(linear.1),
            blue: Self.linearToSRGB(linear.2)
        )
    }

    /// Keeps stored values stable through a save and a load, without losing practical precision.
    private static func stored(_ value: Double) -> Double {
        guard value.isFinite else { return 0 }
        let rounded = (value * 1_000_000).rounded() / 1_000_000
        return rounded == 0 ? 0 : rounded
    }

    /// The color with each component held to 0...1, as standard formats need it.
    public var clamped: ColorValue {
        ColorValue(red: Self.clamp(red), green: Self.clamp(green), blue: Self.clamp(blue))
    }

    private static func clamp(_ value: Double) -> Double {
        guard value.isFinite else { return 0 }
        return min(max(value, 0), 1)
    }

    private var red8: Int { Int((Self.clamp(red) * 255).rounded()) }
    private var green8: Int { Int((Self.clamp(green) * 255).rounded()) }
    private var blue8: Int { Int((Self.clamp(blue) * 255).rounded()) }

    /// "#FF8800".
    public var hexString: String {
        Self.format("#%02X%02X%02X", red8, green8, blue8)
    }

    /// "rgb(255, 136, 0)".
    public var rgbString: String {
        "rgb(\(red8), \(green8), \(blue8))"
    }

    /// Hue in degrees 0..<360, saturation and lightness in 0...1.
    public var hsl: (hue: Double, saturation: Double, lightness: Double) {
        let color = clamped
        let r = color.red, g = color.green, b = color.blue
        let maximum = max(r, g, b)
        let minimum = min(r, g, b)
        let delta = maximum - minimum
        let lightness = (maximum + minimum) / 2
        guard delta > 1e-9 else { return (0, 0, lightness) }
        let saturation = delta / (1 - abs(2 * lightness - 1))
        var hue: Double
        if maximum == r {
            hue = ((g - b) / delta).truncatingRemainder(dividingBy: 6)
        } else if maximum == g {
            hue = (b - r) / delta + 2
        } else {
            hue = (r - g) / delta + 4
        }
        hue *= 60
        if hue < 0 { hue += 360 }
        return (hue, saturation, lightness)
    }

    /// "hsl(30, 100%, 50%)", with whole degrees and percentages.
    public var hslString: String {
        let value = hsl
        let hue = Int(value.hue.rounded()) % 360
        let saturation = Int((value.saturation * 100).rounded())
        let lightness = Int((value.lightness * 100).rounded())
        return "hsl(\(hue), \(saturation)%, \(lightness)%)"
    }

    /// Perceptual OKLCH: lightness 0...1, chroma, hue in degrees 0..<360.
    public var oklch: (lightness: Double, chroma: Double, hue: Double) {
        let color = clamped
        let r = Self.srgbToLinear(color.red)
        let g = Self.srgbToLinear(color.green)
        let b = Self.srgbToLinear(color.blue)
        let l = 0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b
        let m = 0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b
        let s = 0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b
        let lRoot = cbrt(l), mRoot = cbrt(m), sRoot = cbrt(s)
        let lightness = 0.2104542553 * lRoot + 0.7936177850 * mRoot - 0.0040720468 * sRoot
        let a = 1.9779984951 * lRoot - 2.4285922050 * mRoot + 0.4505937099 * sRoot
        let bValue = 0.0259040371 * lRoot + 0.7827717662 * mRoot - 0.8086757660 * sRoot
        let chroma = sqrt(a * a + bValue * bValue)
        var hue = atan2(bValue, a) * 180 / .pi
        if hue < 0 { hue += 360 }
        if chroma < 1e-9 { hue = 0 }
        return (lightness, chroma, hue)
    }

    /// "oklch(0.628 0.258 29.2)".
    public var oklchString: String {
        let value = oklch
        return Self.format("oklch(%.3f %.3f %.1f)", value.lightness, value.chroma, value.hue)
    }

    /// Display P3 components, clamped to the P3 gamut.
    public var displayP3: (red: Double, green: Double, blue: Double) {
        let linear = Self.srgbToP3(Self.srgbToLinear(red), Self.srgbToLinear(green), Self.srgbToLinear(blue))
        return (
            Self.clamp(Self.linearToSRGB(linear.0)),
            Self.clamp(Self.linearToSRGB(linear.1)),
            Self.clamp(Self.linearToSRGB(linear.2))
        )
    }

    /// "color(display-p3 1.000 0.533 0.000)".
    public var displayP3String: String {
        let value = displayP3
        return Self.format("color(display-p3 %.3f %.3f %.3f)", value.red, value.green, value.blue)
    }

    /// A SwiftUI color literal.
    public var swiftSnippet: String {
        let color = clamped
        return Self.format("Color(red: %.3f, green: %.3f, blue: %.3f)", color.red, color.green, color.blue)
    }

    /// A CSS declaration.
    public var cssSnippet: String {
        "color: \(hexString);"
    }

    /// The color in one output format.
    public func formatted(as format: ColorFormat) -> String {
        switch format {
        case .hex: hexString
        case .rgb: rgbString
        case .hsl: hslString
        case .oklch: oklchString
        case .displayP3: displayP3String
        case .swift: swiftSnippet
        case .css: cssSnippet
        }
    }

    // MARK: Parsing

    /// Reads a hex, rgb(), hsl(), oklch(), display-p3 or a common color name. Nil for anything else.
    public static func parse(_ text: String) -> ColorValue? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.hasPrefix("#") { return parseHex(String(trimmed.dropFirst())) }
        if trimmed.lowercased().hasPrefix("0x") { return parseHex(String(trimmed.dropFirst(2))) }
        if let parenthesized = parseFunction(trimmed) { return parenthesized }
        return ColorNames.lookup(trimmed)
    }

    private static func parseFunction(_ text: String) -> ColorValue? {
        guard let open = text.firstIndex(of: "("), text.hasSuffix(")") else { return nil }
        let name = text[..<open].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let inside = String(text[text.index(after: open)..<text.index(before: text.endIndex)])
        let parts = tokens(inside)
        switch name {
        case "rgb", "rgba":
            guard parts.count >= 3 else { return nil }
            guard let r = rgbComponent(parts[0]), let g = rgbComponent(parts[1]), let b = rgbComponent(parts[2]) else { return nil }
            return ColorValue(red: r / 255, green: g / 255, blue: b / 255)
        case "hsl", "hsla":
            guard parts.count >= 3, let hue = angle(parts[0]), let sat = percentage(parts[1]), let light = percentage(parts[2]) else { return nil }
            return ColorValue.fromHSL(hue: hue, saturation: sat, lightness: light)
        case "oklch":
            guard parts.count >= 3, let lightness = numberOrPercent(parts[0]), let chroma = number(parts[1]), let hue = angle(parts[2]) else { return nil }
            return ColorValue.fromOKLCH(lightness: lightness, chroma: chroma, hue: hue)
        case "color":
            guard parts.count >= 4, parts[0].lowercased() == "display-p3",
                  let r = unitComponent(parts[1]), let g = unitComponent(parts[2]), let b = unitComponent(parts[3]) else { return nil }
            return ColorValue(displayP3Red: r, green: g, blue: b)
        case "display-p3":
            guard parts.count >= 3, let r = unitComponent(parts[0]), let g = unitComponent(parts[1]), let b = unitComponent(parts[2]) else { return nil }
            return ColorValue(displayP3Red: r, green: g, blue: b)
        default:
            return nil
        }
    }

    /// Splits commas, slashes and spaces, so both legacy and modern CSS syntaxes read the same.
    private static func tokens(_ inside: String) -> [String] {
        inside
            .replacingOccurrences(of: ",", with: " ")
            .replacingOccurrences(of: "/", with: " ")
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
    }

    private static func parseHex(_ digits: String) -> ColorValue? {
        let hex = digits.trimmingCharacters(in: .whitespacesAndNewlines)
        guard [3, 4, 6, 8].contains(hex.count), hex.allSatisfy(\.isHexDigit) else { return nil }
        let characters = Array(hex)
        func component(_ index: Int, length: Int) -> Double {
            let start = index * length
            let chunk: String
            if length == 1 {
                chunk = String(repeating: characters[start], count: 2)
            } else {
                chunk = String(characters[start..<(start + 2)])
            }
            guard let value = UInt8(chunk, radix: 16) else { return 0 }
            return Double(value) / 255
        }
        if hex.count <= 4 {
            return ColorValue(red: component(0, length: 1), green: component(1, length: 1), blue: component(2, length: 1))
        }
        return ColorValue(red: component(0, length: 2), green: component(1, length: 2), blue: component(2, length: 2))
    }

    private static func number(_ token: String) -> Double? {
        Double(token.trimmingCharacters(in: .whitespaces))
    }

    private static func numberOrPercent(_ token: String) -> Double? {
        let trimmed = token.trimmingCharacters(in: .whitespaces)
        if trimmed.hasSuffix("%") {
            return Double(trimmed.dropLast()).map { $0 / 100 }
        }
        return Double(trimmed)
    }

    private static func rgbComponent(_ token: String) -> Double? {
        let trimmed = token.trimmingCharacters(in: .whitespaces)
        if trimmed.hasSuffix("%") {
            return Double(trimmed.dropLast()).map { Self.clamp($0 / 100) * 255 }
        }
        return Double(trimmed).map { Self.clamp($0 / 255) * 255 }
    }

    private static func unitComponent(_ token: String) -> Double? {
        let trimmed = token.trimmingCharacters(in: .whitespaces)
        if trimmed.hasSuffix("%") {
            return Double(trimmed.dropLast()).map { $0 / 100 }
        }
        return Double(trimmed)
    }

    private static func percentage(_ token: String) -> Double? {
        let trimmed = token.trimmingCharacters(in: .whitespaces)
        if trimmed.hasSuffix("%") {
            return Double(trimmed.dropLast()).map { $0 / 100 }
        }
        guard let value = Double(trimmed) else { return nil }
        return value > 1 ? value / 100 : value
    }

    private static func angle(_ token: String) -> Double? {
        let trimmed = token.trimmingCharacters(in: .whitespaces).lowercased()
        if trimmed.hasSuffix("deg") { return Double(trimmed.dropLast(3)) }
        return Double(trimmed)
    }

    private static func fromHSL(hue: Double, saturation: Double, lightness: Double) -> ColorValue {
        let h = ((hue.truncatingRemainder(dividingBy: 360)) + 360).truncatingRemainder(dividingBy: 360)
        let s = clamp(saturation), l = clamp(lightness)
        let c = (1 - abs(2 * l - 1)) * s
        let x = c * (1 - abs((h / 60).truncatingRemainder(dividingBy: 2) - 1))
        let m = l - c / 2
        let rgb: (Double, Double, Double)
        switch h {
        case ..<60: rgb = (c, x, 0)
        case ..<120: rgb = (x, c, 0)
        case ..<180: rgb = (0, c, x)
        case ..<240: rgb = (0, x, c)
        case ..<300: rgb = (x, 0, c)
        default: rgb = (c, 0, x)
        }
        return ColorValue(red: rgb.0 + m, green: rgb.1 + m, blue: rgb.2 + m)
    }

    private static func fromOKLCH(lightness: Double, chroma: Double, hue: Double) -> ColorValue {
        let radians = hue * .pi / 180
        let a = chroma * cos(radians)
        let b = chroma * sin(radians)
        let lRoot = lightness + 0.3963377774 * a + 0.2158037573 * b
        let mRoot = lightness - 0.1055613458 * a - 0.0638541728 * b
        let sRoot = lightness - 0.0894841775 * a - 1.2914855480 * b
        let l = lRoot * lRoot * lRoot
        let m = mRoot * mRoot * mRoot
        let s = sRoot * sRoot * sRoot
        let red = +4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s
        let green = -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s
        let blue = -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s
        return ColorValue(red: linearToSRGB(red), green: linearToSRGB(green), blue: linearToSRGB(blue))
    }

    // MARK: Color space math

    private static func srgbToLinear(_ component: Double) -> Double {
        let magnitude = abs(component)
        let linear = magnitude <= 0.04045 ? magnitude / 12.92 : pow((magnitude + 0.055) / 1.055, 2.4)
        return component < 0 ? -linear : linear
    }

    private static func linearToSRGB(_ component: Double) -> Double {
        let magnitude = abs(component)
        let encoded = magnitude <= 0.0031308 ? 12.92 * magnitude : 1.055 * pow(magnitude, 1.0 / 2.4) - 0.055
        return component < 0 ? -encoded : encoded
    }

    private static let srgbToXYZ: [[Double]] = [
        [0.4124564, 0.3575761, 0.1804375],
        [0.2126729, 0.7151522, 0.0721750],
        [0.0193339, 0.1191920, 0.9503041],
    ]
    private static let xyzToSRGB: [[Double]] = [
        [3.2404542, -1.5371385, -0.4985314],
        [-0.9692660, 1.8760108, 0.0415560],
        [0.0556434, -0.2040259, 1.0572252],
    ]
    private static let p3ToXYZ: [[Double]] = [
        [0.4865709486482162, 0.26566769316909306, 0.1982172852343625],
        [0.2289745640697488, 0.6917385218365064, 0.079286914093745],
        [0.0, 0.04511338185890264, 1.043944368900976],
    ]
    private static let xyzToP3: [[Double]] = [
        [2.493496911941425, -0.9313836179191239, -0.40271078445071684],
        [-0.8294889695615747, 1.7626640603183463, 0.023624685841943577],
        [0.03584583024378447, -0.07617238926804182, 0.9568845240076872],
    ]

    private static func multiply(_ matrix: [[Double]], _ r: Double, _ g: Double, _ b: Double) -> (Double, Double, Double) {
        (
            matrix[0][0] * r + matrix[0][1] * g + matrix[0][2] * b,
            matrix[1][0] * r + matrix[1][1] * g + matrix[1][2] * b,
            matrix[2][0] * r + matrix[2][1] * g + matrix[2][2] * b
        )
    }

    private static func srgbToP3(_ r: Double, _ g: Double, _ b: Double) -> (Double, Double, Double) {
        let xyz = multiply(srgbToXYZ, r, g, b)
        return multiply(xyzToP3, xyz.0, xyz.1, xyz.2)
    }

    private static func p3ToSRGB(_ r: Double, _ g: Double, _ b: Double) -> (Double, Double, Double) {
        let xyz = multiply(p3ToXYZ, r, g, b)
        return multiply(xyzToSRGB, xyz.0, xyz.1, xyz.2)
    }

    /// Linear-light sRGB, for comparing colors.
    func linearComponents() -> (Double, Double, Double) {
        let color = clamped
        return (Self.srgbToLinear(color.red), Self.srgbToLinear(color.green), Self.srgbToLinear(color.blue))
    }

    static func format(_ format: String, _ arguments: CVarArg...) -> String {
        String(format: format, locale: Locale(identifier: "en_US_POSIX"), arguments: arguments)
    }
}

/// The formats a color can be copied in.
public enum ColorFormat: String, CaseIterable, Codable, Identifiable, Sendable {
    case hex, rgb, hsl, oklch, displayP3, swift, css

    public var id: String { rawValue }

    /// The short name shown in menus and rows.
    public var title: String {
        switch self {
        case .hex: "HEX"
        case .rgb: "RGB"
        case .hsl: "HSL"
        case .oklch: "OKLCH"
        case .displayP3: "Display P3"
        case .swift: "Swift"
        case .css: "CSS"
        }
    }

    public func format(_ color: ColorValue) -> String {
        color.formatted(as: self)
    }
}
