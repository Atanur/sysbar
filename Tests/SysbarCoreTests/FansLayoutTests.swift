import CoreGraphics
import Testing
@testable import SysbarCore

@Suite struct FansLayoutTests {
    @Test func sensorTilesUseTwoColumnsWideAndFourNarrow() {
        #expect(FansLayout.sensorColumns(sourceCount: 4, isWide: true) == 2)
        #expect(FansLayout.sensorColumns(sourceCount: 3, isWide: true) == 2)
        #expect(FansLayout.sensorColumns(sourceCount: 2, isWide: true) == 2)
        #expect(FansLayout.sensorColumns(sourceCount: 1, isWide: true) == 1)
        #expect(FansLayout.sensorColumns(sourceCount: 4, isWide: false) == 4)
        #expect(FansLayout.sensorColumns(sourceCount: 2, isWide: false) == 2)
        // No readings still give a valid single-column grid with no tiles.
        #expect(FansLayout.sensorColumns(sourceCount: 0, isWide: true) == 1)
        #expect(FansLayout.sensorColumns(sourceCount: 0, isWide: false) == 1)
    }

    @Test func columnsShareTheWidthEvenlyWithGapsBetween() {
        // The wide panel's page is 546 points wide; two columns with a 10 point gap are 268 each.
        #expect(FansLayout.columnWidth(totalWidth: 546, count: 2) == 268)
        #expect(FansLayout.columnWidth(totalWidth: 316, count: 4, spacing: 6) == 74.5)
        #expect(FansLayout.columnWidth(totalWidth: 546, count: 0) == 0)
        #expect(FansLayout.columnWidth(totalWidth: 4, count: 2, spacing: 10) == 0)
    }

    @Test func pairedCardsShareTheHeightOfTheTallerOne() {
        #expect(FansLayout.rowHeight(naturalHeights: [88, 102]) == 102)
        #expect(FansLayout.rowHeight(naturalHeights: [140, 102]) == 140)
        #expect(FansLayout.rowHeight(naturalHeights: []) == 0)
        // The top row keeps at least its minimum height.
        #expect(FansLayout.rowHeight(naturalHeights: [40, 50], minimum: FansLayout.summaryMinimumHeight) == FansLayout.summaryMinimumHeight)
        #expect(FansLayout.rowHeight(naturalHeights: [140, 102], minimum: FansLayout.summaryMinimumHeight) == 140)
    }

    @Test func sensorRowsTheSameTileHeightInEveryRow() {
        #expect(FansLayout.sensorRowCount(count: 0, columns: 2) == 0)
        #expect(FansLayout.sensorRowCount(count: 1, columns: 2) == 1)
        #expect(FansLayout.sensorRowCount(count: 2, columns: 2) == 1)
        #expect(FansLayout.sensorRowCount(count: 3, columns: 2) == 2)
        #expect(FansLayout.sensorRowCount(count: 4, columns: 2) == 2)
        #expect(FansLayout.sensorRowCount(count: 4, columns: 4) == 1)
        // Zero columns are treated as one rather than dividing by zero.
        #expect(FansLayout.sensorRowCount(count: 2, columns: 0) == 2)
    }

    @Test func everyVisibleSensorTileIsAtLeastTheMinimumHeight() {
        #expect(FansLayout.sensorMinimumHeight == 68)
        // A short tile is stretched to the minimum; a taller one sets the height for all.
        #expect(FansLayout.sensorTileHeight(naturalHeights: [60, 64, 62, 61]) == FansLayout.sensorMinimumHeight)
        #expect(FansLayout.sensorTileHeight(naturalHeights: [60, 78]) == 78)
        #expect(FansLayout.sensorTileHeight(naturalHeights: []) == FansLayout.sensorMinimumHeight)
    }

    @Test func theSensorGridIsItsEqualRowsAndTheGapsBetween() {
        let tile = FansLayout.sensorMinimumHeight
        #expect(FansLayout.sensorGridHeight(count: 0, columns: 2, tileHeight: tile) == 0)
        #expect(FansLayout.sensorGridHeight(count: 2, columns: 2, tileHeight: tile) == tile)
        #expect(FansLayout.sensorGridHeight(count: 3, columns: 2, tileHeight: tile) == 2 * tile + FansLayout.sensorSpacing)
        #expect(FansLayout.sensorGridHeight(count: 4, columns: 2, tileHeight: tile) == 2 * tile + FansLayout.sensorSpacing)
        #expect(FansLayout.sensorGridHeight(count: 4, columns: 4, tileHeight: tile) == tile)
    }

    @Test func aTallerBottomRowStretchesTheSensorRowsEvenlyToTheSameBottomEdge() {
        let tile = FansLayout.sensorMinimumHeight
        let natural = FansLayout.sensorGridHeight(count: 4, columns: 2, tileHeight: tile)
        // At its natural height nothing changes.
        #expect(FansLayout.filledSensorRowHeight(totalHeight: natural, rows: 2, tileHeight: tile) == tile)
        // A taller Fans card gives each of the two rows the same share, so all four tiles stay equal
        // and the last row ends at the card's bottom.
        let taller = natural + 34
        let row = FansLayout.filledSensorRowHeight(totalHeight: taller, rows: 2, tileHeight: tile)
        #expect(row == tile + 17)
        #expect(2 * row + FansLayout.sensorSpacing == taller)
        // A shorter proposal never shrinks the tiles below their own height.
        #expect(FansLayout.filledSensorRowHeight(totalHeight: 40, rows: 2, tileHeight: tile) == tile)
        #expect(FansLayout.filledSensorRowHeight(totalHeight: 100, rows: 0, tileHeight: tile) == tile)
    }

    @Test func bothColumnsEndAtTheSameBottomEdge() {
        let columns = FansLayout.pairedColumnHeights(
            leftTop: 88, rightTop: 102, leftBottom: 142, rightBottom: 184
        )
        let top = FansLayout.rowHeight(naturalHeights: [88, 102], minimum: FansLayout.summaryMinimumHeight)
        let bottom = FansLayout.rowHeight(naturalHeights: [142, 184])
        #expect(columns.left == columns.right)
        #expect(columns.left == top + FansLayout.rowSpacing + bottom)
        #expect(columns.left == 102 + FansLayout.rowSpacing + 184)
    }

    @Test func stackedRowsAddTheirGapsAndAnEmptyColumnHasNoHeight() {
        #expect(FansLayout.columnHeight(rowHeights: []) == 0)
        #expect(FansLayout.columnHeight(rowHeights: [100]) == 100)
        #expect(FansLayout.columnHeight(rowHeights: [100, 142]) == 100 + FansLayout.rowSpacing + 142)
    }
}
