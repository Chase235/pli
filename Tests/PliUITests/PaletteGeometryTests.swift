import CoreGraphics
import PliDesign
@testable import PliUI
import Testing

@Suite struct PaletteGeometryTests {
    typealias Metric = Metrics.CommandPalette

    @Test func theCardHangsFivePercentDownAndCentersAtMostFiveHundredWide() {
        let frame = PaletteGeometry.cardFrame(in: CGSize(width: 1800, height: 1131), matches: 5)
        #expect(frame.width == 500)
        #expect(frame.midX == 900)
        #expect(frame.minY == (1131 * 0.05).rounded())
        #expect(PaletteGeometry.cardFrame(in: CGSize(width: 420, height: 800), matches: 1).width == 420 - 2 * Metrics.inset)
        #expect(PaletteGeometry.cardFrame(in: CGSize(width: 10, height: 800), matches: 1).width == 0)
    }

    @Test func theHeaderThenTheFieldThenTheRowsRunDownTheCardWithoutGaps() {
        let geometry = PaletteGeometry(width: 500, matches: 3)
        #expect(geometry.headerRect.minY == Metric.padding)
        #expect(geometry.fieldRect.minY == geometry.headerRect.maxY)
        #expect(geometry.fieldRect.height == Metric.fieldHeight)
        #expect(geometry.listRect.minY == geometry.fieldRect.maxY)
        #expect(geometry.height == geometry.listRect.maxY)
        #expect(geometry.separatorRect.maxY == geometry.fieldRect.maxY)
    }

    @Test func rowsAreThirtyTwoHighAndFourApartInsideTheListsInset() {
        let geometry = PaletteGeometry(width: 500, matches: 4)
        let rows = (0..<4).map(geometry.rowRect)
        #expect(rows.allSatisfy { $0.height == Metric.rowHeight && $0.minX == Metric.listInset && $0.width == 500 - 2 * Metric.listInset })
        #expect(zip(rows, rows.dropFirst()).allSatisfy { $1.minY - $0.maxY == Metric.rowGap })
        #expect(rows[0].minY == Metric.listInset)
        #expect(geometry.listHeight == rows[3].maxY + Metric.listInset)
    }

    @Test func theListStopsAtTheCapAndHoldsOneLineWhenEmpty() {
        #expect(PaletteGeometry(width: 500, matches: 40).rowCount == Metric.maxRows)
        #expect(PaletteGeometry(width: 500, matches: 0).rowCount == 1)
        #expect(PaletteGeometry(width: 500, matches: 0).height < PaletteGeometry(width: 500, matches: 2).height)
    }

    @Test func aPointFindsItsRowAndTheGapBelongsToTheRowAbove() {
        let geometry = PaletteGeometry(width: 500, matches: 3)
        #expect(geometry.row(at: CGPoint(x: 250, y: 2)) == nil, "above the first row")
        #expect(geometry.row(at: CGPoint(x: 250, y: geometry.rowRect(0).midY)) == 0)
        #expect(geometry.row(at: CGPoint(x: 250, y: geometry.rowRect(0).maxY + 2)) == 0)
        #expect(geometry.row(at: CGPoint(x: 250, y: geometry.rowRect(2).midY)) == 2)
        #expect(geometry.row(at: CGPoint(x: 250, y: geometry.rowRect(2).maxY + Metric.listInset - 1)) == nil)
        #expect(geometry.row(at: CGPoint(x: 600, y: geometry.rowRect(1).midY)) == nil)
    }
}
