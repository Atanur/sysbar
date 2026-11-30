import SwiftUI
import SysbarCore

/// The sizes of a `PanelRail` and its rows.
enum RailMetrics {
    static let width: CGFloat = 150
    static let rowHeight: CGFloat = 30
    static let spacing: CGFloat = 4
}

/// A page's choices down its left side, in the island's wide panel: the timers' modes, or the stashes.
/// It is as tall as its rows, up to `room`, and scrolls beyond that.
struct PanelRail<Content: View>: View {
    let rows: Int
    let room: CGFloat
    @ViewBuilder let content: () -> Content

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: RailMetrics.spacing) { content() }
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(
            width: RailMetrics.width,
            height: PageHeight.list(rows: rows, rowHeight: RailMetrics.rowHeight, spacing: RailMetrics.spacing, room: room)
        )
    }
}

extension View {
    /// One row of a `PanelRail`: full width, tinted while chosen, lit under the pointer or a drop.
    func railRow(selected: Bool, tint: Color, highlighted: Bool = false) -> some View {
        modifier(RailRow(selected: selected, tint: tint, highlighted: highlighted))
    }
}

private struct RailRow: ViewModifier {
    let selected: Bool
    let tint: Color
    let highlighted: Bool
    @State private var hovering = false

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        let fill = selected ? tint.opacity(0.16) : Color.primary.opacity(highlighted ? 0.14 : hovering ? 0.08 : 0.04)
        let border = selected ? tint.opacity(0.45) : Color.primary.opacity(highlighted ? 0.45 : 0)
        content
            .padding(.horizontal, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: RailMetrics.rowHeight)
            .background(shape.fill(fill))
            .overlay(shape.strokeBorder(border, lineWidth: 1))
            .contentShape(shape)
            .onHover { hovering = $0 }
    }
}
