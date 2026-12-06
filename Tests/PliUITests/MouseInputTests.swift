import CoreGraphics
import PliTerminal
@testable import PliUI
import Testing

@Suite struct GridMapperTests {
    private let mapper = GridMapper(
        grid: CGRect(x: 2, y: 17.5, width: 80, height: 62), cell: CellPixels(width: 16, height: 31, scale: 2),
        columns: 10, rows: 4)

    @Test func pointsBecomePixelsFromTheGridsTopLeft() {
        let pixels = mapper.pixels(CGPoint(x: 10, y: 17.5))
        #expect(pixels.x == 16)
        #expect(pixels.y == 0)
    }

    @Test func pointsBecomeCellsClampedToTheGrid() {
        #expect(mapper.cell(CGPoint(x: 2, y: 17.5)) == GridPoint(column: 0, row: 0))
        #expect(mapper.cell(CGPoint(x: 10.1, y: 33.1)) == GridPoint(column: 1, row: 1))
        #expect(mapper.cell(CGPoint(x: -50, y: -50)) == GridPoint(column: 0, row: 0))
        #expect(mapper.cell(CGPoint(x: 900, y: 900)) == GridPoint(column: 9, row: 3))
    }

    @Test func theEncoderGeometryIsTheGridInPixels() {
        #expect(mapper.geometry == MouseGeometry(screenWidth: 160, screenHeight: 124, cellWidth: 16, cellHeight: 31))
        let empty = GridMapper(grid: .zero, cell: CellPixels(width: 16, height: 31, scale: 2), columns: 0, rows: 0)
        #expect(empty.geometry == nil)
        #expect(empty.cell(CGPoint(x: 5, y: 5)) == nil)
    }

    @Test func theCursorRectCoversItsCell() {
        #expect(mapper.rect(column: 1, row: 2) == CGRect(x: 10, y: 48.5, width: 8, height: 15.5))
    }
}

@Suite struct ScrollAccumulatorTests {
    @Test func preciseDeltasBuildUpToWholeRows() {
        var scroll = ScrollAccumulator()
        #expect(scroll.rows(delta: 6, precise: true, rowHeight: 15.5) == 0)
        #expect(scroll.rows(delta: 6, precise: true, rowHeight: 15.5) == 0)
        #expect(scroll.rows(delta: 6, precise: true, rowHeight: 15.5) == 1)
        #expect(scroll.rows(delta: -40, precise: true, rowHeight: 15.5) == -2)
    }

    @Test func aWheelNotchScrollsAtLeastOneRow() {
        var scroll = ScrollAccumulator()
        #expect(scroll.rows(delta: 0.1, precise: false, rowHeight: 15.5) == 1)
        #expect(scroll.rows(delta: -3, precise: false, rowHeight: 15.5) == -3)
        #expect(scroll.rows(delta: 0, precise: false, rowHeight: 15.5) == 0)
    }

    @Test func aReversalDropsWhatWasPending() {
        var scroll = ScrollAccumulator()
        _ = scroll.rows(delta: 10, precise: true, rowHeight: 15.5)
        #expect(scroll.rows(delta: -10, precise: true, rowHeight: 15.5) == 0)
        #expect(scroll.rows(delta: -10, precise: true, rowHeight: 15.5) == -1)
    }

    @Test func badInputScrollsNothing() {
        var scroll = ScrollAccumulator()
        #expect(scroll.rows(delta: .nan, precise: true, rowHeight: 15.5) == 0)
        #expect(scroll.rows(delta: 100, precise: true, rowHeight: 0) == 0)
        #expect(scroll.rows(delta: .infinity, precise: false, rowHeight: 15.5) == 0)
    }
}
