import CoreGraphics
import Testing
import PliLayout

/// Whether every leaf of the layout shows its text and keeps the floor, so no leaf is a miniature.
func keepsFloor(_ out: LayoutOutput, _ floor: LeafFloor) -> Bool {
    out.issue == nil && out.leaves.allSatisfy { !$0.isMiniature && $0.columns >= floor.columns && $0.rows >= floor.rows }
}

@Suite struct CapTests {
    @Test(arguments: [Display.laptop, Display.odyssey], SplitRounding.allCases)
    func theCanvasHoldsTenFramesAndThreeShowTheirTextAtThirteenPoints(display: Display, rounding: SplitRounding) {
        let out = layout(display.input(leaves: 1, rounding: rounding))
        #expect(out.cap == LayoutInput.maxFrames)
        #expect(out.textCap == 3)
    }

    /// Section 5: a fourth frame turns the 14-inch's third into a miniature, since its share would fall to 38
    /// columns, and cuts the Odyssey's third down to 58 columns with the fourth a miniature.
    @Test(arguments: SplitRounding.allCases)
    func aFourthFrameTakesTheRemainderAsAMiniature(rounding: SplitRounding) {
        let laptop = layout(Display.laptop.input(leaves: 4, rounding: rounding))
        let odyssey = layout(Display.odyssey.input(leaves: 4, rounding: rounding))
        #expect(laptop.leaves.map(\.isMiniature) == [false, false, true, true])
        #expect(odyssey.leaves.map(\.isMiniature) == [false, false, false, true])
        #expect(odyssey.grids.map(\.columns).dropLast() == [161, 97, rounding == .cell ? 58 : 57])
        #expect(!keepsFloor(laptop, .standard))
        #expect(!keepsFloor(odyssey, .standard))
    }

    @Test(arguments: Display.all, [11, 12, 13, 14, 16])
    func spiralTextCapIsThreeOnEveryDisplayFromElevenToSixteenPoints(display: Display, size: Int) {
        for rounding in SplitRounding.allCases {
            let out = layout(display.input(leaves: 0, size: size, rounding: rounding))
            let expected = display.name == Display.laptopDefault.name && size == 16 ? 1 : 3
            #expect(out.textCap == expected, "\(rounding)")
            #expect(out.cap == 10, "\(rounding)")
        }
    }

    /// The stack halves its height at every cut, so it runs out of pixels before ten frames. Its cap is the most
    /// frames that each keep a pixel, and one more is too many.
    @Test(arguments: [(Display.laptop, 3), (Display.odyssey, 4)])
    func stackedTextCapIsThreeOnTheFourteenInchAndFourOnTheOdyssey(display: Display, cap: Int) {
        for rounding in SplitRounding.allCases {
            let out = layout(display.input(leaves: 1, style: .stacked, rounding: rounding))
            #expect(out.textCap == cap, "\(rounding)")
            #expect(out.cap > cap && out.cap < LayoutInput.maxFrames, "\(rounding) cap \(out.cap)")
            #expect(layout(display.input(leaves: out.cap, style: .stacked, rounding: rounding)).issue == nil)
            #expect(layout(display.input(leaves: out.cap + 1, style: .stacked, rounding: rounding)).issue == .canvasTooSmall)
        }
    }

    @Test(arguments: [
        (Display.laptop, [3, 3, 3, 1]),
        (Display.laptopDefault, [3, 3, 1, 1]),
        (Display.odyssey, [3, 3, 3, 3]),
        (Display.fourK, [3, 3, 3, 3]),
    ])
    func columnFloorsSetTheSpiralCapAtThirteenPoints(display: Display, caps: [Int]) {
        let found = [40, 45, 60, 80].map { columns in
            layout(display.input(leaves: 0), floor: LeafFloor(columns: columns, rows: 1)).textCap
        }
        #expect(found == caps)
    }

    @Test(arguments: [
        (Display.laptop, 3, 3),
        (Display.laptopDefault, 3, 3),
        (Display.odyssey, 3, 3),
        (Display.fourK, 3, 3),
    ])
    func twelveRowFloorSetsTheCap(display: Display, spiral: Int, stacked: Int) {
        let floor = LeafFloor(columns: 45, rows: 12)
        #expect(layout(display.input(leaves: 0), floor: floor).textCap == spiral)
        #expect(layout(display.input(leaves: 0, style: .stacked), floor: floor).textCap == stacked)
    }

    @Test(arguments: Display.all, SplitStyle.allCases)
    func theTextCapsLayoutKeepsTheFloorAndOneMoreLeafLeavesAMiniature(display: Display, style: SplitStyle) {
        for size in [11, 12, 13, 14, 16] {
            for rounding in SplitRounding.allCases {
                let cap = layout(display.input(leaves: 0, size: size, style: style, rounding: rounding)).textCap
                let atCap = layout(display.input(leaves: cap, size: size, style: style, rounding: rounding))
                let beyond = layout(display.input(leaves: cap + 1, size: size, style: style, rounding: rounding))
                #expect(cap >= 1)
                #expect(keepsFloor(atCap, .standard), "\(size) pt, \(rounding)")
                #expect(beyond.issue == nil, "\(size) pt, \(rounding)")
                #expect(beyond.leaves.last?.isMiniature == true, "\(size) pt, \(rounding)")
                #expect(beyond.leaves.filter { !$0.isMiniature }.allSatisfy { $0.columns >= 45 && $0.rows >= 8 }, "\(size) pt, \(rounding)")
            }
        }
    }

    @Test(arguments: Display.all)
    func capIsThreeWithoutACell(display: Display) {
        let out = layout(display.input(leaves: 0, size: nil))
        #expect(out.cap == 3)
        #expect(out.textCap == 3)
    }

    @Test func capWithoutACellCountsOnlyLeavesThatFit() {
        let one = LayoutInput(window: CGSize(width: 137, height: 88.5), leafCount: 0, scale: 2)
        let two = LayoutInput(window: CGSize(width: 138, height: 88.5), leafCount: 0, scale: 2)
        #expect(layout(one).cap == 1)
        #expect(layout(two).cap == 2)
        var three = two
        three.leafCount = 2
        #expect(layout(three).leaves.count == 2)
    }

    @Test func oneLeafUnderTheFloorStillCountsAsOne() throws {
        var input = Display.laptop.input(leaves: 1)
        input.cell = CGSize(width: 40, height: 80)
        let out = layout(input)
        let leaf = try #require(out.leaves.first)
        #expect(leaf.columns < 45)
        #expect(out.cap == 1)
        #expect(out.textCap == 1)
    }

    @Test func canvasThatHoldsNoLeafHasACapOfZero() {
        let cell = CGSize(width: 8, height: 15.5)
        #expect(layout(LayoutInput(window: .zero, leafCount: 0, cell: cell, scale: 2)).cap == 0)
        #expect(layout(LayoutInput(window: CGSize(width: 87.5, height: 103.5), leafCount: 0, cell: cell, scale: 2)).cap == 0)
        #expect(layout(LayoutInput(window: CGSize(width: 88, height: 103.5), leafCount: 0, cell: cell, scale: 2)).cap == 1)
        #expect(layout(LayoutInput(window: .zero, leafCount: 0, scale: 2)).cap == 0)
    }

    @Test func capDependsOnTheCanvasAlone() {
        let display = Display.laptop
        var badIndex = display.input(leaves: 2)
        badIndex.activeIndex = 5
        let inputs = [
            display.input(leaves: 0),
            display.input(leaves: 1),
            display.input(leaves: 4),
            display.input(leaves: LayoutInput.maxLeaves),
            display.input(leaves: -1),
            badIndex,
        ]
        #expect(inputs.map { layout($0).cap } == Array(repeating: 10, count: inputs.count))
        #expect(inputs.map { layout($0).textCap } == Array(repeating: 3, count: inputs.count))
    }

    /// Without the inset, the gaps and the padding, the Odyssey's fourth and fifth leaves keep 45
    /// columns at 12 pt.
    @Test func capFollowsTheMetrics() {
        var input = Display.odyssey.input(leaves: 0, size: 12)
        #expect(layout(input).textCap == 3)
        input.metrics = LayoutMetrics(inset: 0, gap: 0, padding: 0)
        #expect(layout(input).textCap == 5)
        #expect(layout(input).cap == 10)
    }

    @Test func floorUnderOneCountsAsOne() {
        let input = Display.odyssey.input(leaves: 0)
        let low = layout(input, floor: LeafFloor(columns: 0, rows: -5)).textCap
        let one = layout(input, floor: LeafFloor(columns: 1, rows: 1)).textCap
        #expect(low == one)
        #expect(one > 3)
    }

    @Test func floorNoLeafCanKeepLeavesACapOfOne() {
        let out = layout(Display.odyssey.input(leaves: 0), floor: LeafFloor(columns: .max, rows: .max))
        #expect(out.cap == 1)
        #expect(out.textCap == 1)
    }
}
