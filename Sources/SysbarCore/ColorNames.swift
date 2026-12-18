import Foundation

/// A common color with its name.
public struct ColorNamed: Equatable, Identifiable, Sendable {
    public let name: String
    public let color: ColorValue

    public var id: String { name }

    public init(name: String, hex: UInt32) {
        self.name = name
        self.color = ColorValue(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}

/// A list of familiar color names, for picking one by name or seeing what a color is called.
public enum ColorNames {
    public static let all: [ColorNamed] = [
        ColorNamed(name: "Amber", hex: 0xFFBF00),
        ColorNamed(name: "Aqua", hex: 0x00FFFF),
        ColorNamed(name: "Aquamarine", hex: 0x7FFFD4),
        ColorNamed(name: "Beige", hex: 0xF5F5DC),
        ColorNamed(name: "Black", hex: 0x000000),
        ColorNamed(name: "Blue", hex: 0x0000FF),
        ColorNamed(name: "Blue Violet", hex: 0x8A2BE2),
        ColorNamed(name: "Brown", hex: 0xA52A2A),
        ColorNamed(name: "Chartreuse", hex: 0x7FFF00),
        ColorNamed(name: "Chocolate", hex: 0xD2691E),
        ColorNamed(name: "Coral", hex: 0xFF7F50),
        ColorNamed(name: "Cornflower Blue", hex: 0x6495ED),
        ColorNamed(name: "Cream", hex: 0xFFFDD0),
        ColorNamed(name: "Crimson", hex: 0xDC143C),
        ColorNamed(name: "Cyan", hex: 0x00FFFF),
        ColorNamed(name: "Dark Green", hex: 0x006400),
        ColorNamed(name: "Dark Orange", hex: 0xFF8C00),
        ColorNamed(name: "Dark Red", hex: 0x8B0000),
        ColorNamed(name: "Dark Slate Gray", hex: 0x2F4F4F),
        ColorNamed(name: "Dark Violet", hex: 0x9400D3),
        ColorNamed(name: "Deep Pink", hex: 0xFF1493),
        ColorNamed(name: "Deep Sky Blue", hex: 0x00BFFF),
        ColorNamed(name: "Dim Gray", hex: 0x696969),
        ColorNamed(name: "Dodger Blue", hex: 0x1E90FF),
        ColorNamed(name: "Firebrick", hex: 0xB22222),
        ColorNamed(name: "Forest Green", hex: 0x228B22),
        ColorNamed(name: "Fuchsia", hex: 0xFF00FF),
        ColorNamed(name: "Gold", hex: 0xFFD700),
        ColorNamed(name: "Gray", hex: 0x808080),
        ColorNamed(name: "Green", hex: 0x008000),
        ColorNamed(name: "Honeydew", hex: 0xF0FFF0),
        ColorNamed(name: "Hot Pink", hex: 0xFF69B4),
        ColorNamed(name: "Indian Red", hex: 0xCD5C5C),
        ColorNamed(name: "Indigo", hex: 0x4B0082),
        ColorNamed(name: "Ivory", hex: 0xFFFFF0),
        ColorNamed(name: "Khaki", hex: 0xF0E68C),
        ColorNamed(name: "Lavender", hex: 0xE6E6FA),
        ColorNamed(name: "Lemon Chiffon", hex: 0xFFFACD),
        ColorNamed(name: "Light Blue", hex: 0xADD8E6),
        ColorNamed(name: "Light Gray", hex: 0xD3D3D3),
        ColorNamed(name: "Light Pink", hex: 0xFFB6C1),
        ColorNamed(name: "Lime", hex: 0x00FF00),
        ColorNamed(name: "Lime Green", hex: 0x32CD32),
        ColorNamed(name: "Linen", hex: 0xFAF0E6),
        ColorNamed(name: "Magenta", hex: 0xFF00FF),
        ColorNamed(name: "Maroon", hex: 0x800000),
        ColorNamed(name: "Medium Purple", hex: 0x9370DB),
        ColorNamed(name: "Midnight Blue", hex: 0x191970),
        ColorNamed(name: "Mint Cream", hex: 0xF5FFFA),
        ColorNamed(name: "Misty Rose", hex: 0xFFE4E1),
        ColorNamed(name: "Navy", hex: 0x000080),
        ColorNamed(name: "Olive", hex: 0x808000),
        ColorNamed(name: "Olive Drab", hex: 0x6B8E23),
        ColorNamed(name: "Orange", hex: 0xFFA500),
        ColorNamed(name: "Orange Red", hex: 0xFF4500),
        ColorNamed(name: "Orchid", hex: 0xDA70D6),
        ColorNamed(name: "Pale Green", hex: 0x98FB98),
        ColorNamed(name: "Peru", hex: 0xCD853F),
        ColorNamed(name: "Pink", hex: 0xFFC0CB),
        ColorNamed(name: "Plum", hex: 0xDDA0DD),
        ColorNamed(name: "Purple", hex: 0x800080),
        ColorNamed(name: "Rebecca Purple", hex: 0x663399),
        ColorNamed(name: "Red", hex: 0xFF0000),
        ColorNamed(name: "Rose", hex: 0xFF007F),
        ColorNamed(name: "Royal Blue", hex: 0x4169E1),
        ColorNamed(name: "Salmon", hex: 0xFA8072),
        ColorNamed(name: "Sandy Brown", hex: 0xF4A460),
        ColorNamed(name: "Sea Green", hex: 0x2E8B57),
        ColorNamed(name: "Seashell", hex: 0xFFF5EE),
        ColorNamed(name: "Sienna", hex: 0xA0522D),
        ColorNamed(name: "Silver", hex: 0xC0C0C0),
        ColorNamed(name: "Sky Blue", hex: 0x87CEEB),
        ColorNamed(name: "Slate Blue", hex: 0x6A5ACD),
        ColorNamed(name: "Slate Gray", hex: 0x708090),
        ColorNamed(name: "Snow", hex: 0xFFFAFA),
        ColorNamed(name: "Spring Green", hex: 0x00FF7F),
        ColorNamed(name: "Steel Blue", hex: 0x4682B4),
        ColorNamed(name: "Tan", hex: 0xD2B48C),
        ColorNamed(name: "Teal", hex: 0x008080),
        ColorNamed(name: "Tomato", hex: 0xFF6347),
        ColorNamed(name: "Turquoise", hex: 0x40E0D0),
        ColorNamed(name: "Violet", hex: 0xEE82EE),
        ColorNamed(name: "Wheat", hex: 0xF5DEB3),
        ColorNamed(name: "White", hex: 0xFFFFFF),
        ColorNamed(name: "Yellow", hex: 0xFFFF00),
        ColorNamed(name: "Yellow Green", hex: 0x9ACD32),
    ].sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }

    private static let byName: [String: ColorNamed] = Dictionary(
        all.map { (normalized($0.name), $0) }, uniquingKeysWith: { first, _ in first }
    )

    private static func normalized(_ name: String) -> String {
        String(name.lowercased().filter { $0.isLetter || $0.isNumber })
    }

    /// The named color for a name, ignoring case and spaces.
    public static func named(_ name: String) -> ColorNamed? {
        byName[normalized(name)]
    }

    /// The color a name stands for.
    public static func lookup(_ name: String) -> ColorValue? {
        named(name)?.color
    }

    /// The named color closest to `color`.
    public static func nearest(to color: ColorValue) -> ColorNamed? {
        let target = color.linearComponents()
        var best: (ColorNamed, Double)?
        for candidate in all {
            let value = candidate.color.linearComponents()
            let dr = value.0 - target.0
            let dg = value.1 - target.1
            let db = value.2 - target.2
            let distance = dr * dr + dg * dg + db * db
            if best == nil || distance < best!.1 {
                best = (candidate, distance)
            }
        }
        return best?.0
    }
}
