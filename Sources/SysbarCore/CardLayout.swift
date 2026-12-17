/// How the popover arranges its cards, chosen in the settings.
public enum CardLayoutMode: String, CaseIterable, Sendable {
    /// Two columns for an even number of cards, one for an odd number, so the last card is never
    /// left alone beside an empty slot.
    case automatic
    /// A single column: a list of wide cards.
    case oneColumn
    /// Always two columns; an odd last card sits on its own.
    case twoColumns
}

public enum CardLayout {
    public static func columns(forCount count: Int, mode: CardLayoutMode = .automatic) -> Int {
        switch mode {
        case .automatic: count > 0 && count.isMultiple(of: 2) ? 2 : 1
        case .oneColumn: 1
        case .twoColumns: count > 1 ? 2 : 1
        }
    }

    /// Columns for a panel: the wide one under the notch uses `wideColumns`, the popover follows `mode`.
    public static func columns(forCount count: Int, mode: CardLayoutMode, isWide: Bool) -> Int {
        isWide ? wideColumns(forCount: count) : columns(forCount: count, mode: mode)
    }

    /// The wide panel under the notch: up to three cards side by side, four in two rows of two, more in
    /// rows of three, so no card gets too narrow for its figures.
    public static func wideColumns(forCount count: Int) -> Int {
        count == 4 ? 2 : min(max(count, 1), 3)
    }
}
