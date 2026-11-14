import BrowserCore
import Testing

/// At the accessibility text sizes the start page, Bookmarks and All Tabs kept six and four columns,
/// and every title under a tile was cut to a few letters (stage 7 audit, T1 and T5). DESIGN.md's
/// Accessibility section drops a column count per cell kind instead; these hold the counts to it and
/// check that the wider cells still fit the screen.
@Suite struct GridCellTests {
    /// The width between the safe area's sides: 1760 pt.
    private static let content = SpacingToken.canvasWidth.value - 2 * SpacingToken.safeSide.value

    @Test func theDefaultSizesKeepTheLayoutTable() {
        #expect(GridCell.siteTile.columns(accessibilitySize: false) == 6)
        #expect(GridCell.pageCard.columns(accessibilitySize: false) == 4)
        #expect(GridCell.textCell.columns(accessibilitySize: false) == 3)
        // The cells keep DESIGN.md's sizes: tiles 260, cards 410, text cells 560.
        #expect(GridCell.siteTile.width(accessibilitySize: false) == 260)
        #expect(GridCell.pageCard.width(accessibilitySize: false) == 410)
        #expect(GridCell.textCell.width(accessibilitySize: false) == 560)
    }

    @Test func theAccessibilitySizesDropAColumn() {
        #expect(GridCell.siteTile.columns(accessibilitySize: true) == 4)
        #expect(GridCell.pageCard.columns(accessibilitySize: true) == 3)
        #expect(GridCell.textCell.columns(accessibilitySize: true) == 2)
        for cell in GridCell.allCases {
            // Fewer columns only help if each cell gets the room they gave up.
            #expect(cell.width(accessibilitySize: true) > cell.width(accessibilitySize: false))
        }
    }

    @Test func everyRowFitsBetweenTheSafeAreasSides() {
        for cell in GridCell.allCases {
            for large in [false, true] {
                let columns = Double(cell.columns(accessibilitySize: large))
                let row = columns * cell.width(accessibilitySize: large) + (columns - 1) * SpacingToken.gutter.value
                #expect(row <= Self.content, "\(cell) at accessibility size \(large): \(row) pt")
            }
        }
    }
}
