import CoreGraphics

/// The short slide between two Arrange frames, with no overshoot.
public struct ArrangeTransition {
    public let start: CGRect
    public let target: CGRect

    public init(from start: CGRect, to target: CGRect) {
        self.start = start
        self.target = target
    }

    public func frame(at progress: Double) -> CGRect {
        if progress <= 0 { return start }
        if progress >= 1 { return target }

        let remaining = CGFloat(1 - progress)
        let fraction = 1 - remaining * remaining * remaining
        func interpolate(_ from: CGFloat, _ to: CGFloat) -> CGFloat {
            from + (to - from) * fraction
        }

        return CGRect(
            x: interpolate(start.minX, target.minX),
            y: interpolate(start.minY, target.minY),
            width: interpolate(start.width, target.width),
            height: interpolate(start.height, target.height)
        )
    }
}
