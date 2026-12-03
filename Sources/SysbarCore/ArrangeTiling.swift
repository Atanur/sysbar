import CoreGraphics

/// The room Arrange leaves around windows: the whole gap at the screen's edges, and half on each side
/// where two windows meet, so the space between them is a whole gap too.
public enum ArrangeGap {
    public static let range = 0...40

    public static func clamped(_ gap: Int) -> Int { min(max(gap, range.lowerBound), range.upperBound) }

    /// `frame`, a part of `visible`, drawn in by `gap`: fully on a side along the screen's edge, by half elsewhere.
    public static func apply(_ gap: CGFloat, to frame: CGRect, in visible: CGRect) -> CGRect {
        guard gap > 0 else { return frame }
        func inset(_ edge: CGFloat, _ screenEdge: CGFloat) -> CGFloat {
            abs(edge - screenEdge) <= ArrangePlacement.tolerance ? gap : gap / 2
        }
        let left = inset(frame.minX, visible.minX)
        let right = inset(frame.maxX, visible.maxX)
        let bottom = inset(frame.minY, visible.minY)
        let top = inset(frame.maxY, visible.maxY)
        return ArrangePlacement.rounded(CGRect(
            x: frame.minX + left, y: frame.minY + bottom,
            width: max(frame.width - left - right, 1), height: max(frame.height - top - bottom, 1)
        ))
    }
}

/// Where every window on a screen goes when they are arranged together, the front window first. Frames
/// are in AppKit's screen coordinates, as in `ArrangePlacement`.
public enum ArrangeTiling {
    /// How far each window of a cascade sits below and right of the one before, and how much of the
    /// screen each takes.
    static let cascadeStep: CGFloat = 32
    static let cascadeShare: CGFloat = 2 / 3

    /// A grid about as many columns as rows, filled row by row from the top left; a last row with
    /// fewer windows shares its width among them.
    public static func grid(count: Int, in visible: CGRect, gap: CGFloat = 0) -> [CGRect] {
        guard count > 0 else { return [] }
        let columns = Int(Double(count).squareRoot().rounded(.up))
        let rows = (count + columns - 1) / columns
        let height = visible.height / CGFloat(rows)
        return (0..<count).map { index in
            let row = index / columns
            let inRow = row == rows - 1 ? count - row * columns : columns
            let width = visible.width / CGFloat(inRow)
            let cell = CGRect(
                x: visible.minX + CGFloat(index % columns) * width, y: visible.maxY - CGFloat(row + 1) * height,
                width: width, height: height
            )
            return ArrangeGap.apply(gap, to: ArrangePlacement.rounded(cell), in: visible)
        }
    }

    /// Side by side, each as tall as the screen.
    public static func columns(count: Int, in visible: CGRect, gap: CGFloat = 0) -> [CGRect] {
        guard count > 0 else { return [] }
        let width = visible.width / CGFloat(count)
        return (0..<count).map { index in
            let cell = CGRect(x: visible.minX + CGFloat(index) * width, y: visible.minY, width: width, height: visible.height)
            return ArrangeGap.apply(gap, to: ArrangePlacement.rounded(cell), in: visible)
        }
    }

    /// One above the other, each as wide as the screen.
    public static func rows(count: Int, in visible: CGRect, gap: CGFloat = 0) -> [CGRect] {
        guard count > 0 else { return [] }
        let height = visible.height / CGFloat(count)
        return (0..<count).map { index in
            let cell = CGRect(x: visible.minX, y: visible.maxY - CGFloat(index + 1) * height, width: visible.width, height: height)
            return ArrangeGap.apply(gap, to: ArrangePlacement.rounded(cell), in: visible)
        }
    }

    /// Overlapping, each a step below and right of the one behind it, starting again at the top left
    /// when the next would leave the screen. The front window, first, sits furthest down, on top.
    public static func cascade(count: Int, in visible: CGRect, gap: CGFloat = 0) -> [CGRect] {
        guard count > 0 else { return [] }
        let area = visible.insetBy(dx: gap, dy: gap)
        let size = CGSize(width: (area.width * cascadeShare).rounded(), height: (area.height * cascadeShare).rounded())
        let fits = max(Int(min(area.width - size.width, area.height - size.height) / cascadeStep) + 1, 1)
        return (0..<count).map { index in
            let step = CGFloat((count - 1 - index) % fits) * cascadeStep
            return ArrangePlacement.rounded(CGRect(
                x: area.minX + step, y: area.maxY - size.height - step, width: size.width, height: size.height
            ))
        }
    }
}

/// One window of a saved layout: its app, its title then, and where it was.
public struct SavedWindow: Codable, Equatable, Sendable {
    public let app: String
    public let title: String
    public let frame: CGRect

    public init(app: String, title: String, frame: CGRect) {
        self.app = app
        self.title = title
        self.frame = frame
    }
}

/// Where the windows were when a layout was saved, for one set of displays.
public struct SavedLayout: Codable, Equatable, Sendable {
    public let displays: String
    public let windows: [SavedWindow]

    public init(displays: String, windows: [SavedWindow]) {
        self.displays = displays
        self.windows = windows
    }

    /// Names a set of displays by their frames, the same whichever order they are listed in.
    public static func key(for screens: [CGRect]) -> String {
        screens.map { "\(Int($0.minX)),\(Int($0.minY)),\(Int($0.width)),\(Int($0.height))" }.sorted().joined(separator: ";")
    }

    /// Which saved place each open window goes to, by its index in `open`: a window of the same app
    /// with the same title first, then the app's other windows in order. Windows it does not know stay.
    public func placements(for open: [(app: String, title: String)]) -> [Int: CGRect] {
        var unused = Array(windows.indices)
        var result: [Int: CGRect] = [:]
        for (index, window) in open.enumerated() where !window.title.isEmpty {
            if let match = unused.firstIndex(where: { windows[$0].app == window.app && windows[$0].title == window.title }) {
                result[index] = windows[unused.remove(at: match)].frame
            }
        }
        for (index, window) in open.enumerated() where result[index] == nil {
            if let match = unused.firstIndex(where: { windows[$0].app == window.app }) {
                result[index] = windows[unused.remove(at: match)].frame
            }
        }
        return result
    }
}
