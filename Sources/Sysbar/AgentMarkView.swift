import SwiftUI
import SysbarCore

/// A coding tool's own mark, drawn from its bundled outline: one ink, any size, always crisp.
struct AgentMarkShape: Shape {
    let mark: AgentMark

    /// Each outline is read once.
    private static let paths: [AgentMark: CGPath] = Dictionary(
        uniqueKeysWithValues: AgentMark.allCases.compactMap { mark in SVGPathData.cgPath(mark.pathData).map { (mark, $0) } }
    )

    func path(in rect: CGRect) -> Path {
        guard let outline = Self.paths[mark] else { return Path() }
        // The outlines are drawn in a 24 by 24 box: scaled to fit and centred.
        let side = min(rect.width, rect.height)
        let scale = side / 24
        let transform = CGAffineTransform(translationX: rect.midX - side / 2, y: rect.midY - side / 2).scaledBy(x: scale, y: scale)
        return Path(outline).applying(transform)
    }
}

struct AgentMarkView: View {
    let agent: AgentID
    var size: CGFloat = 16

    var body: some View {
        AgentMarkShape(mark: agent.mark)
            .fill()
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

extension AgentLevel {
    /// The ink for a ring or a bar that is this full.
    var color: Color {
        switch self {
        case .normal: .accentColor
        case .high: .orange
        case .critical: .red
        }
    }
}

/// What the island shows for one tool: its mark, and how much of its most used limit is gone.
struct AgentIslandIcon: Equatable {
    let agent: AgentID
    let used: Double
    let level: AgentLevel
}

/// The tools' marks side by side on the island, each in a ring that fills with its most used limit and
/// turns orange, then red, as it runs out. Its width is measured the way it is drawn, so the island
/// makes room for exactly it.
struct AgentIslandIcons: View {
    let icons: [AgentIslandIcon]
    let side: CGFloat
    let monochrome: Bool

    static func gap(side: CGFloat) -> CGFloat { (side * 0.15).rounded() }

    static func width(count: Int, side: CGFloat) -> CGFloat {
        CGFloat(count) * side + CGFloat(max(count - 1, 0)) * gap(side: side)
    }

    var body: some View {
        HStack(spacing: Self.gap(side: side)) {
            ForEach(icons, id: \.agent) { icon in
                ZStack {
                    AgentRing(fraction: icon.used, color: monochrome ? .primary : icon.level.color, lineWidth: max(1.5, side * 0.09))
                        .frame(width: side * 0.9, height: side * 0.9)
                    AgentMarkView(agent: icon.agent, size: side * 0.46)
                        .foregroundStyle(.primary)
                }
                .frame(width: side, height: side)
            }
        }
    }
}

/// A thin ring that fills clockwise from the top.
struct AgentRing: View {
    let fraction: Double
    let color: Color
    var lineWidth: CGFloat = 2

    var body: some View {
        ZStack {
            Circle().stroke(Color.primary.opacity(0.22), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: min(max(fraction, 0.015), 1))
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
    }
}
