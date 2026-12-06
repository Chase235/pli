import CoreGraphics
import PliTerminal

/// Maps points in a leaf, whose origin is its top left, onto its grid of cells.
struct GridMapper: Equatable, Sendable {
    var grid: CGRect
    var cell: CellPixels
    var columns: Int
    var rows: Int

    func pixels(_ point: CGPoint) -> (x: Double, y: Double) {
        (Double((point.x - grid.minX) * cell.scale), Double((point.y - grid.minY) * cell.scale))
    }

    /// The cell under a point, clamped to the grid, or nil for a grid with no cells.
    func cell(_ point: CGPoint) -> GridPoint? {
        guard columns > 0, rows > 0, cell.width > 0, cell.height > 0 else { return nil }
        let (x, y) = pixels(point)
        guard x.isFinite, y.isFinite else { return nil }
        let column = Int((x / Double(cell.width)).rounded(.down))
        let row = Int((y / Double(cell.height)).rounded(.down))
        return GridPoint(column: min(max(column, 0), columns - 1), row: min(max(row, 0), rows - 1))
    }

    var geometry: MouseGeometry? {
        guard columns > 0, rows > 0, cell.width > 0, cell.height > 0 else { return nil }
        return MouseGeometry(
            screenWidth: columns * cell.width, screenHeight: rows * cell.height, cellWidth: cell.width,
            cellHeight: cell.height)
    }

    func rect(column: Int, row: Int) -> CGRect {
        let width = CGFloat(cell.width) / cell.scale, height = CGFloat(cell.height) / cell.scale
        return CGRect(x: grid.minX + CGFloat(column) * width, y: grid.minY + CGFloat(row) * height, width: width, height: height)
    }
}

/// Turns scroll deltas into whole rows. Positive rows reach back into history. A trackpad's point deltas build
/// up across events, and a wheel notch always moves at least one row.
struct ScrollAccumulator: Sendable {
    private var pending: CGFloat = 0

    mutating func rows(delta: CGFloat, precise: Bool, rowHeight: CGFloat) -> Int {
        guard delta.isFinite, rowHeight.isFinite, rowHeight > 0, delta != 0 else { return 0 }
        if (pending > 0) != (delta > 0) { pending = 0 }
        guard precise else {
            pending = 0
            let lines = delta.rounded(.towardZero)
            return lines == 0 ? (delta > 0 ? 1 : -1) : Int(max(min(lines, 1000), -1000))
        }
        pending += delta / rowHeight
        let whole = pending.rounded(.towardZero)
        pending -= whole
        return Int(max(min(whole, 1000), -1000))
    }
}
