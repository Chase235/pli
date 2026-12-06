import CoreGraphics
import Testing
import PliLayout

@Suite struct CellSnapTests {
    @Test(arguments: Display.all, SplitStyle.allCases)
    func everyCutLeavesNoSlackAcrossIt(display: Display, style: SplitStyle) {
        let padding = LayoutMetrics.standard.padding
        for size in [12, 13, 14] {
            let textCap = layout(display.input(leaves: 0, size: size, style: style, rounding: .cell)).textCap
            for count in 2...textCap {
                let out = layout(display.input(leaves: count, size: size, style: style, rounding: .cell))
                guard out.issue == nil else { continue }
                for (leaf, side) in zip(out.leaves, sides(of: out.leaves)) {
                    switch side {
                    case .left, .right: #expect(leaf.grid.maxX == leaf.frame.maxX - padding, "\(size) pt, \(count)")
                    case .top, .bottom: #expect(leaf.grid.maxY == leaf.frame.maxY - padding, "\(size) pt, \(count)")
                    case nil: Issue.record("leaf does not take a side of its region")
                    }
                }
            }
        }
    }

    @Test(arguments: Display.all, SplitStyle.allCases)
    func snappedCutsStayWithinHalfACellOfTheGoldenShare(display: Display, style: SplitStyle) {
        let gap = LayoutMetrics.standard.gap
        for size in [12, 13, 14] {
            let cell = display.cell(points: size)
            let textCap = layout(display.input(leaves: 0, size: size, style: style, rounding: .cell)).textCap
            let out = layout(display.input(leaves: textCap, size: size, style: style, rounding: .cell))
            for k in out.leaves.indices.dropLast() {
                let leaf = out.leaves[k].frame
                let region = out.leaves[k...].map(\.frame).reduce(leaf) { $0.union($1) }
                let across = leaf.height == region.height
                let length = across ? region.width : region.height
                let taken = across ? leaf.width : leaf.height
                let unit = across ? cell.width : cell.height
                let ideal = GoldenRatio.major * Double(length - gap)
                #expect(abs(Double(taken) - ideal) <= Double(unit) / 2, "\(size) pt, leaf \(k)")
            }
        }
    }

    /// An Odyssey-wide canvas 1264 pt tall, stacked, at 13 pt. Nearest rounding gives the third leaf
    /// 15 rows and the fourth 7. One row the other way keeps the fourth at the 8-row floor. Pixel
    /// rounding shows three leaves with their text and gives the fourth a miniature.
    @Test func stackedThirdLeafRoundsDownSoTheFourthKeepsTheFloor() {
        var input = LayoutInput(window: CGSize(width: 2560, height: 1264), leafCount: 4,
                                cell: CGSize(width: 8, height: 15), scale: 1, style: .stacked)
        let snapped = layout(input)
        input.rounding = .pixel
        let pixel = layout(input)
        #expect(snapped.grids == [g(161, 78), g(97, 46), g(97, 14), g(97, 8)])
        #expect(snapped.textCap == 4)
        #expect(pixel.grids == [g(161, 78), g(97, 46), g(97, 14), g(0, 0)])
        #expect(pixel.leaves.map(\.isMiniature) == [false, false, false, true])
        #expect(pixel.textCap == 3)
    }

    @Test(arguments: Display.all)
    func withoutACellSnappingLandsOnPixels(display: Display) {
        let cell = layout(display.input(leaves: 4, size: nil, rounding: .cell))
        let pixel = layout(display.input(leaves: 4, size: nil, rounding: .pixel))
        #expect(cell == pixel)
        #expect(cell.leaves.count == 4)
    }

    /// A Split View pane on the 14-inch keeps the full-screen height. At 1252 pt the golden share is
    /// 74.8 cells, and rounding up to 75 would leave the column beside slot 0 with 44.
    @Test func snappingRoundsDownToKeepTheColumnAtTheFloor() {
        let out = layout(LayoutInput(window: CGSize(width: 1252, height: 1131), leafCount: 3,
                                     cell: CGSize(width: 8, height: 15.5), scale: 2))
        #expect(out.textCap == 3)
        #expect(out.leaves.map(\.frame) == [
            CGRect(x: 199.5, y: 10, width: 632, height: 1111),
            CGRect(x: 841.5, y: 10, width: 400.5, height: 688),
            CGRect(x: 841.5, y: 708, width: 400.5, height: 413),
        ])
        #expect(out.grids == [g(74, 67), g(45, 40), g(45, 22)])
    }

    /// At 1264 pt the nearest share is 76 cells, one more than at 1263 pt, and it would leave the
    /// column 44.
    @Test func onePointWiderKeepsTheCap() {
        func laid(_ width: CGFloat) -> LayoutOutput {
            layout(LayoutInput(window: CGSize(width: width, height: 1131), leafCount: 3,
                               cell: CGSize(width: 8, height: 15.5), scale: 2))
        }
        #expect(laid(1263).textCap == 3)
        #expect(laid(1264).textCap == 3)
        #expect(laid(1264).grids == [g(75, 67), g(45, 40), g(45, 22)])
    }

    /// At 1680 x 1440 pt on a 1x display the snapped slot 1 is 7 pt taller than the pixel one, the rest
    /// of its column turns wider than tall, and the next cut goes across it. Pixel rounding keeps four
    /// leaves at the floor.
    @Test func aCanvasSnappingWouldShortLaysOutByPixels() {
        var input = LayoutInput(window: CGSize(width: 1680, height: 1440), leafCount: 4,
                                cell: CGSize(width: 8, height: 15), scale: 1)
        let snapped = layout(input)
        input.rounding = .pixel
        #expect(snapped == layout(input))
        #expect(snapped.textCap == 4)
        #expect(snapped.grids == [g(103, 90), g(61, 53), g(61, 17), g(61, 8)])
    }

    /// The 14-inch's default mode at 12 pt in a Split View pane. Snapping would cost the spiral its fourth leaf
    /// here and the stack nothing, so only a shared fallback keeps their first three leaves alike.
    @Test func bothStylesFallBackTogether() {
        var input = LayoutInput(window: CGSize(width: 1092, height: 950), leafCount: 3,
                                cell: CGSize(width: 7.5, height: 14), scale: 2)
        let spiral = layout(input)
        input.style = .stacked
        let stacked = layout(input)
        #expect(spiral.issue == nil)
        #expect(spiral.leaves == stacked.leaves)
    }

    @Test func snappingIsTheDefaultWhenACellIsSet() {
        let display = Display.laptop
        let input = LayoutInput(window: display.window, leafCount: 3, cell: display.cell(points: 13), scale: display.scale)
        #expect(input.rounding == .cell)
        #expect(layout(input).grids == [g(111, 67), g(66, 40), g(66, 22)])
    }
}
