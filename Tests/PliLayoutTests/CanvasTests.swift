import CoreGraphics
import Testing
import PliLayout

@Suite struct CanvasTests {
    @Test(arguments: [
        (Display.laptop, CGFloat(259.5), CGFloat(1510.5)),
        (Display.laptopDefault, 217.5, 1264.5),
        (Display.odyssey, 371, 2159),
        (Display.fourK, 370.5, 2159.5),
    ])
    func sidebarTakesMinorSquaredOfTheContentWidth(display: Display, sidebar: CGFloat, canvas: CGFloat) {
        let out = layout(display.input(leaves: 0))
        let height = display.window.height - 20
        #expect(out.issue == nil)
        #expect(out.sidebar == CGRect(x: 10, y: 10, width: sidebar, height: height))
        #expect(out.canvas == CGRect(x: 20 + sidebar, y: 10, width: canvas, height: height))
        #expect(out.canvas.maxX == display.window.width - 10)
        #expect(out.leaves.isEmpty)
    }

    @Test(arguments: Display.all)
    func oneLeafTakesTheWholeCanvas(display: Display) {
        let out = layout(display.input(leaves: 1))
        #expect(out.leaves.map(\.frame) == [out.canvas])
        #expect(out.activeLeaf == out.leaves.first)
    }

    @Test func labelStripIsTheLeafsTopInsideItsSidePadding() throws {
        let leaf = try #require(layout(Display.laptop.input(leaves: 1)).leaves.first)
        #expect(leaf.frame == CGRect(x: 279.5, y: 10, width: 1510.5, height: 1111))
        #expect(leaf.labelStrip == CGRect(x: 299.5, y: 10, width: 1470.5, height: 48))
        #expect(leaf.grid == CGRect(x: 299.5, y: 58, width: 183 * 8, height: 67 * 15.5))
        #expect((leaf.columns, leaf.rows) == (183, 67))
    }

    @Test func withoutACellTheStripKeepsItsHeightAndTheGridFillsThePaddingBelowIt() throws {
        let leaf = try #require(layout(Display.laptop.input(leaves: 1, size: nil)).leaves.first)
        #expect(leaf.labelStrip == CGRect(x: 299.5, y: 10, width: 1470.5, height: 48))
        #expect(leaf.grid == CGRect(x: 299.5, y: 58, width: 1470.5, height: 1043))
        #expect((leaf.columns, leaf.rows) == (0, 0))
    }

    /// A canvas wide enough that six leaves all show their text, since the spiral turns only through them.
    @Test func spiralLeavesTurnClockwise() {
        let out = layout(LayoutInput(window: CGSize(width: 9000, height: 5000), leafCount: 6,
                                     cell: CGSize(width: 8, height: 15), scale: 1))
        #expect(out.issue == nil)
        #expect(out.leaves.allSatisfy { !$0.isMiniature })
        #expect(sides(of: out.leaves) == [.left, .top, .right, .bottom, .left])
    }

    @Test func stackedLeavesStackDownTheColumn() {
        let out = layout(Display.odyssey.input(leaves: 4, style: .stacked))
        #expect(out.issue == nil)
        #expect(out.leaves.allSatisfy { !$0.isMiniature })
        #expect(sides(of: out.leaves) == [.left, .top, .top])
    }

    /// The third frame's 348 pt share would leave 38 columns, so the 14-inch gives its slot to a miniature.
    @Test func fourFramesOnTheLaptopLandWherePixelMathPutsThem() {
        let frames = layout(Display.laptop.input(leaves: 4)).leaves.map(\.frame)
        #expect(frames == [
            CGRect(x: 279.5, y: 10, width: 927.5, height: 1111),
            CGRect(x: 1217, y: 10, width: 573, height: 680.5),
            CGRect(x: 1442, y: 700.5, width: 348, height: 420.5),
            CGRect(x: 1217, y: 700.5, width: 215, height: 420.5),
        ])
    }

    /// The third frame keeps 58 columns, and the fourth takes the remainder as a miniature.
    @Test func fourFramesOnTheOdysseyLandWherePixelMathPutsThem() {
        let frames = layout(Display.odyssey.input(leaves: 4)).leaves.map(\.frame)
        #expect(frames == [
            CGRect(x: 391, y: 10, width: 1328, height: 1420),
            CGRect(x: 1729, y: 10, width: 821, height: 871),
            CGRect(x: 2049, y: 891, width: 501, height: 539),
            CGRect(x: 1729, y: 891, width: 310, height: 539),
        ])
    }

    /// A 32:9 display at 1x. The column beside slot 0 is wider than tall, and slot 1 still takes its top.
    @Test func secondLeafTakesTheTopOfTheColumnOnAWideCanvas() {
        let out = layout(LayoutInput(window: CGSize(width: 5120, height: 1440), leafCount: 4,
                                     cell: CGSize(width: 8, height: 15), scale: 1))
        #expect(out.issue == nil)
        #expect(out.leaves.map(\.frame) == [
            CGRect(x: 764, y: 10, width: 2680, height: 1420),
            CGRect(x: 3454, y: 10, width: 1656, height: 878),
            CGRect(x: 4094, y: 898, width: 1016, height: 532),
            CGRect(x: 3454, y: 898, width: 630, height: 532),
        ])
        #expect(out.grids == [g(330, 90), g(202, 54), g(122, 30), g(73, 30)])
        #expect(sides(of: out.leaves) == [.left, .top, .right])
    }

    /// A third leaf would keep 7 rows here, under the floor, so it is a miniature below the second.
    @Test func secondLeafTakesTheTopOfTheColumnInAShortWindow() {
        let out = layout(LayoutInput(window: CGSize(width: 1800, height: 500), leafCount: 3,
                                     cell: CGSize(width: 8, height: 15.5), scale: 2))
        #expect(out.issue == nil)
        #expect(out.leaves.map(\.frame) == [
            CGRect(x: 279.5, y: 10, width: 928, height: 480),
            CGRect(x: 1217.5, y: 10, width: 572.5, height: 285),
            CGRect(x: 1217.5, y: 305, width: 572.5, height: 185),
        ])
        #expect(out.grids == [g(111, 26), g(66, 14), g(0, 0)])
        #expect(out.leaves[2].label == .strip)
        #expect(out.leaves.map(\.isMiniature) == [false, false, true])
        #expect((out.cap, out.textCap) == (10, 2))
    }

    @Test func activeLeafIsTheLeafAtTheActiveIndex() throws {
        var input = Display.laptop.input(leaves: 3)
        input.activeIndex = 2
        let out = layout(input)
        try #require(out.leaves.count == 3)
        #expect(out.activeIndex == 2)
        #expect(out.activeLeaf == out.leaves[2])
    }

    @Test(arguments: [(CGFloat(1.4), CGFloat(1)), (0.5, 1), (1.5, 2), (8.4, 8)])
    func scaleRoundsToAWholeNumber(given: CGFloat, whole: CGFloat) {
        let cell = CGSize(width: 8, height: 15)
        let window = Display.laptop.window
        let rounded = layout(LayoutInput(window: window, leafCount: 3, cell: cell, scale: given))
        let exact = layout(LayoutInput(window: window, leafCount: 3, cell: cell, scale: whole))
        #expect(rounded.issue == nil)
        #expect(rounded.leaves.count == 3)
        #expect(rounded == exact)
    }

    @Test func leafProblemsStillLayOutTheSidebarAndCanvas() {
        let valid = layout(Display.laptop.input(leaves: 2))
        let badCount = Display.laptop.input(leaves: -1)
        var badIndex = Display.laptop.input(leaves: 2)
        badIndex.activeIndex = 2
        for out in [layout(badCount), layout(badIndex)] {
            #expect(out.issue != nil)
            #expect(out.leaves.isEmpty)
            #expect(out.sidebar == valid.sidebar)
            #expect(out.canvas == valid.canvas)
        }
    }

    @Test func zeroWindowHoldsNoLeaf() {
        let empty = layout(LayoutInput(window: .zero, leafCount: 0, scale: 2))
        #expect(empty.issue == nil)
        #expect(empty.canvas == .zero)
        #expect(layout(LayoutInput(window: .zero, leafCount: 1, scale: 2)).issue == .canvasTooSmall)
    }

    @Test func aWindowUnderTwiceTheInsetCentersAnEmptyContentRect() {
        let window = CGSize(width: 15, height: 9)
        let out = layout(LayoutInput(window: window, leafCount: 0, scale: 2))
        #expect(out.issue == nil)
        #expect(out.sidebar == CGRect(x: 7.5, y: 4.5, width: 0, height: 0))
        #expect(out.canvas == out.sidebar)
        #expect(layout(LayoutInput(window: window, leafCount: 1, scale: 2)).issue == .canvasTooSmall)
    }

    @Test func aCanvasWithNoRoomPastTheGapIsEmptyAtTheContentsRightEdge() {
        let out = layout(LayoutInput(window: CGSize(width: 25, height: 100), leafCount: 0, scale: 1))
        #expect(out.sidebar == CGRect(x: 10, y: 10, width: 1, height: 80))
        #expect(out.canvas == CGRect(x: 15, y: 10, width: 0, height: 80))
    }

    @Test func smallestLeafHoldsItsPaddingItsStripAndOneCell() throws {
        let cell = CGSize(width: 8, height: 15.5)
        let fits = layout(LayoutInput(window: CGSize(width: 88, height: 103.5), leafCount: 1, cell: cell, scale: 2))
        let leaf = try #require(fits.leaves.first)
        #expect(leaf.frame.size == CGSize(width: 48, height: 83.5))
        #expect((leaf.columns, leaf.rows) == (1, 1))
        let narrow = layout(LayoutInput(window: CGSize(width: 87.5, height: 103.5), leafCount: 1, cell: cell, scale: 2))
        let short = layout(LayoutInput(window: CGSize(width: 88, height: 103), leafCount: 1, cell: cell, scale: 2))
        #expect(narrow.issue == .canvasTooSmall)
        #expect(short.issue == .canvasTooSmall)
    }

    @Test func smallestLeafWithoutACellHoldsItsPaddingItsStripAndOnePixel() throws {
        let fits = layout(LayoutInput(window: CGSize(width: 79, height: 88.5), leafCount: 1, scale: 2))
        let leaf = try #require(fits.leaves.first)
        #expect(leaf.frame.size == CGSize(width: 40.5, height: 68.5))
        #expect(leaf.grid.size == CGSize(width: 0.5, height: 0.5))
        #expect(layout(LayoutInput(window: CGSize(width: 78.5, height: 88.5), leafCount: 1, scale: 2)).issue == .canvasTooSmall)
        #expect(layout(LayoutInput(window: CGSize(width: 79, height: 88), leafCount: 1, scale: 2)).issue == .canvasTooSmall)
    }

    @Test func moreLeavesThanTheCanvasCanHoldIsTooSmall() {
        let out = layout(Display.laptop.input(leaves: LayoutInput.maxLeaves))
        #expect(out.issue == .canvasTooSmall)
        #expect(out.leaves.isEmpty)
        #expect(out.canvas == layout(Display.laptop.input(leaves: 1)).canvas)
    }
}
