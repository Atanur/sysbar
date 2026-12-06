import CoreGraphics
import Foundation

/// Path data as an SVG writes it, read into a path. Only what the bundled marks use is understood:
/// the absolute commands `M L H V C Q Z`, with the numbers written the way SVG does (`-1.5.5` is two
/// numbers, `1e1` is ten). Anything else, or a command short of numbers, is not a path at all.
public enum SVGPathData {
    public static func cgPath(_ data: String) -> CGPath? {
        var scanner = Scanner(Array(data.unicodeScalars))
        let path = CGMutablePath()
        var current = CGPoint.zero
        var start = CGPoint.zero
        var command: Character?
        var hasMoved = false

        while true {
            scanner.skipSeparators()
            guard let next = scanner.peek else { break }
            if next.properties.isAlphabetic {
                scanner.advance()
                command = Character(next)
                if command == "Z" {
                    guard hasMoved else { return nil }
                    path.closeSubpath()
                    current = start
                    command = nil
                }
                continue
            }
            // Numbers without a letter repeat the last command; after a move they are lines.
            guard let active = command else { return nil }
            switch active {
            case "M", "L":
                guard let x = scanner.number(), let y = scanner.number() else { return nil }
                current = CGPoint(x: x, y: y)
                if active == "M" {
                    path.move(to: current)
                    start = current
                    hasMoved = true
                    command = "L"
                } else {
                    guard hasMoved else { return nil }
                    path.addLine(to: current)
                }
            case "H":
                guard hasMoved, let x = scanner.number() else { return nil }
                current.x = x
                path.addLine(to: current)
            case "V":
                guard hasMoved, let y = scanner.number() else { return nil }
                current.y = y
                path.addLine(to: current)
            case "C":
                guard hasMoved, let x1 = scanner.number(), let y1 = scanner.number(), let x2 = scanner.number(),
                      let y2 = scanner.number(), let x = scanner.number(), let y = scanner.number() else { return nil }
                path.addCurve(to: CGPoint(x: x, y: y), control1: CGPoint(x: x1, y: y1), control2: CGPoint(x: x2, y: y2))
                current = CGPoint(x: x, y: y)
            case "Q":
                guard hasMoved, let x1 = scanner.number(), let y1 = scanner.number(), let x = scanner.number(),
                      let y = scanner.number() else { return nil }
                path.addQuadCurve(to: CGPoint(x: x, y: y), control: CGPoint(x: x1, y: y1))
                current = CGPoint(x: x, y: y)
            default:
                return nil
            }
        }
        return hasMoved ? path : nil
    }

    /// A cursor over the characters, reading numbers the way SVG writes them.
    private struct Scanner {
        let scalars: [Unicode.Scalar]
        var index = 0

        init(_ scalars: [Unicode.Scalar]) { self.scalars = scalars }

        var peek: Unicode.Scalar? { index < scalars.count ? scalars[index] : nil }

        mutating func advance() { index += 1 }

        mutating func skipSeparators() {
            while let scalar = peek, scalar == " " || scalar == "," || scalar == "\n" || scalar == "\t" { index += 1 }
        }

        private func isDigit(_ scalar: Unicode.Scalar?) -> Bool { scalar.map { $0.value >= 48 && $0.value <= 57 } ?? false }

        /// The next number; nil when there is not one (a letter, the end, or a stray sign).
        mutating func number() -> CGFloat? {
            skipSeparators()
            let begin = index
            if let sign = peek, sign == "-" || sign == "+" { index += 1 }
            var digits = 0
            while isDigit(peek) { index += 1; digits += 1 }
            if peek == "." {
                index += 1
                while isDigit(peek) { index += 1; digits += 1 }
            }
            guard digits > 0 else { index = begin; return nil }
            if let mark = peek, mark == "e" || mark == "E" {
                var look = index + 1
                if look < scalars.count, scalars[look] == "-" || scalars[look] == "+" { look += 1 }
                if look < scalars.count, isDigit(scalars[look]) {
                    index = look
                    while isDigit(peek) { index += 1 }
                }
            }
            let text = String(String.UnicodeScalarView(scalars[begin..<index]))
            return Double(text).map { CGFloat($0) }
        }
    }
}
