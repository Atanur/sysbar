import CoreGraphics

/// How the Fans tab's cards share height in the wide panel: paired cards in a row are as tall as
/// the taller one, sensor tiles are all the same height, and the sensor grid and the Fans card end
/// at the same bottom edge. Plain functions, so the rules are tested and the views only draw them.
public enum FansLayout {
    /// Between the two columns under the notch.
    public static let columnSpacing: CGFloat = 10
    /// Between stacked rows of cards, and between stacked cards in the narrow layout.
    public static let rowSpacing: CGFloat = 10
    /// Between sensor tiles.
    public static let sensorSpacing: CGFloat = 6
    /// The least height of a sensor tile, so every tile stays the same even when its text is short.
    public static let sensorMinimumHeight: CGFloat = 68
    /// The least height of the summary and graph cards in the top row.
    public static let summaryMinimumHeight: CGFloat = 96

    /// The columns sensor tiles take: two by two under the notch, up to four in a row otherwise.
    public static func sensorColumns(sourceCount: Int, isWide: Bool) -> Int {
        max(min(sourceCount, isWide ? 2 : 4), 1)
    }

    /// The width of one of `count` equal columns with `spacing` between them.
    public static func columnWidth(totalWidth: CGFloat, count: Int, spacing: CGFloat = columnSpacing) -> CGFloat {
        guard count > 0 else { return 0 }
        return max((totalWidth - spacing * CGFloat(count - 1)) / CGFloat(count), 0)
    }

    /// The height cards in a row share: the tallest of their natural heights, at least `minimum`.
    public static func rowHeight(naturalHeights: [CGFloat], minimum: CGFloat = 0) -> CGFloat {
        max(naturalHeights.max() ?? 0, minimum)
    }

    /// How many sensor rows `count` tiles make in `columns` columns.
    public static func sensorRowCount(count: Int, columns: Int) -> Int {
        guard count > 0 else { return 0 }
        let columns = max(columns, 1)
        return (count + columns - 1) / columns
    }

    /// The height every sensor tile shares: the tallest natural tile, at least the minimum.
    public static func sensorTileHeight(naturalHeights: [CGFloat], minimum: CGFloat = sensorMinimumHeight) -> CGFloat {
        max(naturalHeights.max() ?? 0, minimum)
    }

    /// The natural height of the sensor grid: its rows of equal tiles and the gaps between them.
    public static func sensorGridHeight(count: Int, columns: Int, tileHeight: CGFloat, spacing: CGFloat = sensorSpacing) -> CGFloat {
        let rows = sensorRowCount(count: count, columns: columns)
        guard rows > 0 else { return 0 }
        return CGFloat(rows) * tileHeight + CGFloat(rows - 1) * spacing
    }

    /// The height of each sensor row when the grid fills `totalHeight`: the rows share any extra
    /// height equally, so all tiles stay the same height and the last row reaches the bottom edge.
    public static func filledSensorRowHeight(totalHeight: CGFloat, rows: Int, tileHeight: CGFloat, spacing: CGFloat = sensorSpacing) -> CGFloat {
        guard rows > 0 else { return tileHeight }
        let fitted = (totalHeight - CGFloat(rows - 1) * spacing) / CGFloat(rows)
        return max(tileHeight, fitted)
    }

    /// The height a column of stacked rows comes to, with `spacing` between them.
    public static func columnHeight(rowHeights: [CGFloat], spacing: CGFloat = rowSpacing) -> CGFloat {
        guard !rowHeights.isEmpty else { return 0 }
        return rowHeights.reduce(0, +) + CGFloat(rowHeights.count - 1) * spacing
    }

    /// The bottom edges of two columns of paired rows, from the natural height of each card in the
    /// top and bottom row: both rows take the taller card's height, so both columns end together.
    public static func pairedColumnHeights(
        leftTop: CGFloat, rightTop: CGFloat, leftBottom: CGFloat, rightBottom: CGFloat,
        spacing: CGFloat = rowSpacing
    ) -> (left: CGFloat, right: CGFloat) {
        let top = rowHeight(naturalHeights: [leftTop, rightTop], minimum: summaryMinimumHeight)
        let bottom = rowHeight(naturalHeights: [leftBottom, rightBottom])
        let height = columnHeight(rowHeights: [top, bottom], spacing: spacing)
        return (height, height)
    }
}
