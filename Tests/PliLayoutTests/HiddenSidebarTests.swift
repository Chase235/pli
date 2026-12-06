import CoreGraphics
import Testing
import PliLayout

/// SPEC 5, rule 1: a hidden sidebar takes no width and leaves no gap, so the canvas is the whole content rect.
@Suite struct HiddenSidebarTests {
    static func hidden(_ display: Display, leaves: Int, size: Int = 13, rounding: SplitRounding = .cell, style: SplitStyle = .spiral) -> LayoutInput {
        display.input(leaves: leaves, size: size, style: style, rounding: rounding, showsSidebar: false)
    }

    static func shown(_ display: Display, leaves: Int, size: Int = 13, rounding: SplitRounding = .cell, style: SplitStyle = .spiral) -> LayoutInput {
        display.input(leaves: leaves, size: size, style: style, rounding: rounding)
    }

    @Test func theSidebarShowsByDefault() {
        #expect(LayoutInput(window: CGSize(width: 1800, height: 1131), leafCount: 1, scale: 2).showsSidebar)
        #expect(Display.laptop.input(leaves: 3).showsSidebar)
        let input = LayoutInput(
            window: CGSize(width: 1800, height: 1131), leafCount: 3, activeIndex: 0, cell: CGSize(width: 8, height: 15.5), scale: 2,
            style: .spiral, rounding: .cell, metrics: LayoutMetrics(), showsSidebar: true)
        #expect(input == SpecContractTests.laptop, "the initializer takes the flag after the metrics")
        var hidden = input
        hidden.showsSidebar = false
        #expect(hidden != input)
    }

    @Test(arguments: Display.all, SplitRounding.allCases)
    func theCanvasIsTheWholeContentRectAndTheSidebarIsEmptyAtItsLeftEdge(display: Display, rounding: SplitRounding) {
        let out = layout(Self.hidden(display, leaves: 1, rounding: rounding))
        let content = CGRect(x: 10, y: 10, width: display.window.width - 20, height: display.window.height - 20)
        #expect(out.canvas == content)
        #expect(out.sidebar == CGRect(x: content.minX, y: content.minY, width: 0, height: content.height))
        #expect(out.issue == nil)
    }

    @Test(arguments: Display.all)
    func theCanvasIsWiderByTheSidebarAndItsGap(display: Display) {
        let shown = layout(Self.shown(display, leaves: 1))
        let hidden = layout(Self.hidden(display, leaves: 1))
        #expect(hidden.canvas.maxX == shown.canvas.maxX)
        #expect(hidden.canvas.minX == shown.sidebar.minX)
        #expect(hidden.canvas.width == shown.canvas.width + shown.sidebar.width + 10)
        #expect(hidden.canvas.height == shown.canvas.height)
    }

    /// One frame holds the whole canvas, so its grid is the content rect less the padding and the strip, in whole cells.
    @Test func oneFrameFillsTheContentRectOnTheFourteenInch() throws {
        let out = layout(Self.hidden(.laptop, leaves: 1))
        let leaf = try #require(out.leaves.first)
        #expect(leaf.frame == CGRect(x: 10, y: 10, width: 1780, height: 1111))
        #expect(leaf.labelStrip == CGRect(x: 30, y: 10, width: 1740, height: 48))
        // 1740 / 8 = 217.5 columns and (1111 - 48 - 20) / 15.5 = 67.3 rows, floored as Ghostty floors them.
        #expect(g(leaf.columns, leaf.rows) == g(217, 67))
        #expect(leaf.grid == CGRect(x: 30, y: 58, width: 217 * 8, height: 67 * 15.5))
    }

    @Test func oneFrameFillsTheContentRectOnTheOdyssey() throws {
        let out = layout(Self.hidden(.odyssey, leaves: 1))
        let leaf = try #require(out.leaves.first)
        #expect(leaf.frame == CGRect(x: 10, y: 10, width: 2540, height: 1420))
        // 2500 / 8 = 312.5 columns and (1420 - 68) / 15 = 90.1 rows.
        #expect(g(leaf.columns, leaf.rows) == g(312, 90))
    }

    /// The same cut the shown layout takes, on a canvas that is wider: the first frame takes the golden share of the
    /// canvas less the gap, at full height on the left, as rule 2 says.
    @Test func theFirstFrameTakesTheGoldenShareOfTheWiderCanvas() throws {
        let out = layout(Self.hidden(.laptop, leaves: 2, rounding: .pixel))
        let first = try #require(out.leaves.first)
        #expect(first.frame.minX == 10 && first.frame.height == 1111)
        #expect(abs(first.frame.width / out.canvas.width - 0.618034) < 0.005, "\(first.frame.width) of \(out.canvas.width)")
        let second = out.leaves[1]
        #expect(second.frame.minX == first.frame.maxX + 10 && second.frame.maxX == 1790)
    }

    @Test(arguments: Display.all, SplitRounding.allCases)
    func everyHiddenLayoutKeepsEveryRule(display: Display, rounding: SplitRounding) throws {
        for style in SplitStyle.allCases {
            for count in [1, 2, 3, 4, 7, 10] {
                let input = Self.hidden(display, leaves: count, rounding: rounding, style: style)
                let out = layout(input)
                let check = try #require(TilingCheck(input))
                #expect(check.problems(out) == [], "\(style), \(count) frames")
            }
        }
    }

    @Test(arguments: Display.all, [11, 12, 13, 14, 16])
    func hidingTheSidebarNeverLowersEitherCap(display: Display, size: Int) {
        for rounding in SplitRounding.allCases {
            let shown = layout(Self.shown(display, leaves: 0, size: size, rounding: rounding))
            let hidden = layout(Self.hidden(display, leaves: 0, size: size, rounding: rounding))
            #expect(hidden.cap >= shown.cap, "\(rounding)")
            #expect(hidden.textCap >= shown.textCap, "\(rounding)")
            #expect(hidden.cap == 10, "\(rounding)")
        }
    }

    /// The golden table for the hidden case, at 13 pt and the default snapped rounding: text frames as columns x rows
    /// and the miniatures as their width x height in points. It is reproduced from section 5's rules by
    /// `TilingCheck` for every row above, and read back out of SPEC.md by `theSectionsHiddenTableIsWhatLayoutReturns`.
    static let golden: [(display: Display, count: Int, slots: String)] = [
        (.laptop, 1, "217 x 67"),
        (.laptop, 3, "132 x 67, 79 x 40, 79 x 22"),
        (.laptop, 4, "132 x 67, 79 x 40, 46 x 22, 256 x 413 pt"),
        (.laptop, 10, "132 x 67, 79 x 40, 46 x 22, 256 x 254 pt, 152 x 149 pt, 94 x 86 pt, 52 x 53 pt, 32 x 26.5 pt, 13.5 x 16.5 pt, 8.5 x 16.5 pt"),
        (.odyssey, 1, "312 x 90"),
        (.odyssey, 3, "190 x 90, 116 x 54, 116 x 30"),
        (.odyssey, 4, "190 x 90, 116 x 54, 69 x 30, 368 x 532 pt"),
        (.odyssey, 10, "190 x 90, 116 x 54, 69 x 30, 368 x 323 pt, 221 x 199 pt, 137 x 117 pt, 78 x 72 pt, 49 x 38 pt, 24 x 24 pt, 15 x 24 pt"),
    ]

    @Test(arguments: golden)
    func theHiddenTableRowsAreWhatLayoutReturns(row: (display: Display, count: Int, slots: String)) {
        let out = layout(Self.hidden(row.display, leaves: row.count))
        #expect(out.issue == nil)
        #expect(SpecContractTests.slots(out) == row.slots)
    }

    @Test func moreFramesShowTheirTextWithoutTheSidebar() {
        // On the 14-inch at 13 pt a fourth frame turns the third into a miniature while the sidebar takes its width.
        // Without the sidebar the third keeps 46 columns, over the floor of 45, and only the fourth is a miniature.
        let shownFour = layout(Self.shown(.laptop, leaves: 4))
        let hiddenFour = layout(Self.hidden(.laptop, leaves: 4))
        #expect(shownFour.leaves.map(\.isMiniature) == [false, false, true, true])
        #expect(hiddenFour.leaves.map(\.isMiniature) == [false, false, false, true])
        #expect(hiddenFour.leaves[2].columns >= LeafFloor.standard.columns)
        #expect(hiddenFour.leaves[0].columns > shownFour.leaves[0].columns)
    }

    /// The canvas cap follows the width in both directions: the same count that is too many for a narrow canvas lays
    /// out on the wider one, and the other way about once the sidebar returns.
    @Test func aCountThatNeedsTheWidthLaysOutOnlyWithoutTheSidebar() {
        let window = CGSize(width: 700, height: 900)
        let cell = CGSize(width: 8, height: 15.5)
        func caps(showing: Bool) -> (cap: Int, textCap: Int) {
            let out = layout(LayoutInput(window: window, leafCount: 0, cell: cell, scale: 2, showsSidebar: showing))
            return (out.cap, out.textCap)
        }
        let with = caps(showing: true), without = caps(showing: false)
        #expect(with.cap == 1, "\(with) with the sidebar")
        #expect(without.cap == 10, "\(without) without it")
    }

    @Test func aWindowTheEngineCannotUseStillGivesZeroRectsWithTheSidebarHidden() {
        var input = Self.hidden(.laptop, leaves: 1)
        input.window = CGSize(width: -5, height: 100)
        let out = layout(input)
        #expect(out.issue == .invalidWindow)
        #expect(out.sidebar == .zero && out.canvas == .zero && out.cap == 0 && out.textCap == 0)
    }

    @Test func aCountOverTheCapKeepsTheWholeCanvasWithTheSidebarHidden() {
        var input = Self.hidden(.laptop, leaves: 11)
        let out = layout(input)
        #expect(out.issue == .canvasTooSmall)
        #expect(out.canvas == CGRect(x: 10, y: 10, width: 1780, height: 1111))
        #expect(out.cap == 10)
        input.leafCount = 3
        #expect(layout(input).issue == nil)
    }

    @Test func aWindowTooNarrowForTheSidebarStillHoldsAFrameWithoutIt() {
        let narrow = LayoutInput(window: CGSize(width: 190, height: 400), leafCount: 1, scale: 2, showsSidebar: false)
        let wide = LayoutInput(window: CGSize(width: 190, height: 400), leafCount: 1, scale: 2)
        #expect(layout(narrow).cap >= layout(wide).cap)
        #expect(layout(narrow).canvas.width == 170)
    }
}
