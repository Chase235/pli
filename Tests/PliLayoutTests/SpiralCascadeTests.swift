import CoreGraphics
import Testing
import PliLayout

/// The spiral carries past the text frames: every frame takes its slot at every count up to the cap, and a slot
/// under the floor is a miniature (SPEC 5, rules 7 to 11).
@Suite struct SpiralCascadeTests {
    static let displays = [Display.laptop, Display.laptopDefault, Display.odyssey, Display.fourK]

    @Test(arguments: displays, [11, 13, 16])
    func everyCountToTenLaysOutAndTilesTheCanvasWithTheGap(display: Display, size: Int) {
        for shows in [true, false] {
        for style in SplitStyle.allCases {
            for rounding in SplitRounding.allCases {
                let cap = layout(display.input(leaves: 0, size: size, style: style, rounding: rounding, showsSidebar: shows)).cap
                for count in 1...cap {
                    let input = display.input(leaves: count, size: size, style: style, rounding: rounding, showsSidebar: shows)
                    let out = layout(input)
                    let label = "\(display.name), \(size) pt, \(style), \(rounding), shown \(shows), \(count) frames"
                    #expect(out.issue == nil, "\(label)")
                    #expect(out.leaves.count == count, "\(label)")
                    #expect(TilingCheck(input)?.problems(out) == [], "\(label)")
                    let frames = out.leaves.map(\.frame)
                    #expect(frames.dropFirst().reduce(frames[0]) { $0.union($1) } == out.canvas, "no region is set aside: \(label)")
                }
            }
        }
        }
    }

    @Test(arguments: displays, [11, 12, 13, 14, 16])
    func theSpiralCapIsTenOnEveryDisplayAtEverySize(display: Display, size: Int) {
        for rounding in SplitRounding.allCases {
            for shows in [true, false] {
                let out = layout(display.input(leaves: 0, size: size, rounding: rounding, showsSidebar: shows))
                #expect(out.cap == LayoutInput.maxFrames, "\(rounding), shown \(shows)")
            }
        }
    }

    /// A slot never depends on how many frames follow it, except that the last takes the remainder.
    @Test(arguments: displays, SplitStyle.allCases)
    func aSlotDoesNotDependOnTheFramesThatFollowIt(display: Display, style: SplitStyle) {
        for shows in [true, false] {
        for rounding in SplitRounding.allCases {
            let cap = layout(display.input(leaves: 0, style: style, rounding: rounding, showsSidebar: shows)).cap
            for count in 2...cap {
                let frames = layout(display.input(leaves: count, style: style, rounding: rounding, showsSidebar: shows)).leaves.map(\.frame)
                let before = layout(display.input(leaves: count - 1, style: style, rounding: rounding, showsSidebar: shows)).leaves.map(\.frame)
                #expect(Array(frames.dropLast(2)) == Array(before.dropLast()))
                #expect(frames[count - 2].union(frames[count - 1]) == before[count - 2])
            }
        }
        }
    }

    /// On the 14-inch with the sidebar hidden the brief reads slots of about 1094 x 1111, 676 x 680, 412 x 421,
    /// 254 x 254, 151 x 157, 93 x 91, 51 x 56, 32 x 28, 14 x 18 and 8 x 18 pt. Rounded to pixels throughout, the
    /// engine gives those within a point; the default rounding snaps the text frames to cells and so differs there.
    @Test func theFourteenInchWithoutTheSidebarCutsTheBriefsSlotsAtTenFrames() {
        let out = layout(Display.laptop.input(leaves: 10, rounding: .pixel, showsSidebar: false))
        #expect(out.leaves.suffix(7).map { "\($0.frame.width) x \($0.frame.height)" } == [
            "254.5 x 253.5", "151.0 x 157.0", "93.5 x 91.0", "51.5 x 56.0", "32.0 x 28.5", "13.5 x 17.5", "8.5 x 17.5",
        ])
        #expect(out.leaves.prefix(3).map { "\($0.columns) x \($0.rows)" } == ["131 x 67", "79 x 39", "46 x 22"])
    }

    @Test func theTextFrameBeforeTheMiniaturesKeepsItsGridAndTheMiniaturesHoldNoCells() {
        let out = layout(Display.laptop.input(leaves: 10, showsSidebar: false))
        #expect(out.leaves.map(\.kind) == [.text, .text, .text] + Array(repeating: .miniature, count: 7))
        for leaf in out.leaves where leaf.isMiniature {
            #expect(leaf.columns == 0 && leaf.rows == 0)
        }
        for leaf in out.leaves.prefix(3) {
            #expect(leaf.columns >= 45 && leaf.rows >= 8 && leaf.label == .strip)
        }
    }

    @Test func aMiniatureShowsAStripWhileItIsAsTallAsTheStripThenTheMarkThenNothing() {
        let laptop = layout(Display.laptop.input(leaves: 10, showsSidebar: false)).leaves.dropFirst(3)
        #expect(laptop.map(\.label) == [.strip, .strip, .strip, .strip, .none, .none, .none])
        for leaf in laptop where leaf.label == .strip { #expect(leaf.frame.height >= 48) }
        let odyssey = layout(Display.odyssey.input(leaves: 10, showsSidebar: false)).leaves.dropFirst(3)
        #expect(odyssey.map(\.label) == [.strip, .strip, .strip, .strip, .mark, .none, .none])
        let marked = odyssey.first { $0.label == .mark }
        #expect(marked.map { $0.frame.height < 48 && $0.frame.width >= 37 && $0.frame.height >= 37.5 } == true)
        for leaf in odyssey where leaf.label == .none {
            #expect(leaf.labelStrip.isEmpty)
            #expect(leaf.frame.width < 37 || leaf.frame.height < 37.5)
        }
    }

    @Test func aStripMiniatureKeepsTheTextFramesStripAndGridInsetsAndAMarkSitsWhereTheStripsMarkSits() throws {
        let out = layout(Display.odyssey.input(leaves: 10, showsSidebar: false))
        let strip = try #require(out.leaves.dropFirst(3).first)
        #expect(strip.labelStrip == CGRect(x: strip.frame.minX + 20, y: strip.frame.minY, width: strip.frame.width - 40, height: 48))
        #expect(strip.grid.minX == strip.frame.minX + 20 && strip.grid.minY == strip.frame.minY + 48)
        #expect(strip.grid.maxX == strip.frame.maxX - 20 && strip.grid.maxY == strip.frame.maxY - 20)
        let marked = try #require(out.leaves.first { $0.label == .mark })
        #expect(marked.labelStrip == CGRect(x: marked.frame.minX + 20, y: marked.frame.minY, width: 7, height: 48))
        #expect(marked.labelStrip.midY == marked.frame.minY + 24, "the mark sits at the strip's midline")
    }

    @Test func aMiniaturesImageAreaShrinksItsInsetWithTheCardAndNeverLeavesIt() {
        for display in Self.displays {
            for shows in [true, false] {
                for leaf in layout(display.input(leaves: 10, showsSidebar: shows)).leaves where leaf.isMiniature {
                    #expect(leaf.frame.insetBy(dx: 0, dy: 0).contains(leaf.grid) || leaf.grid.isEmpty)
                    #expect(leaf.grid.width >= 0 && leaf.grid.height >= 0)
                    let inset = min(20, leaf.frame.width / 4, leaf.frame.height / 4)
                    // The inset is a whole number of device pixels, so a quarter of an odd side rounds down.
                    #expect(abs(leaf.grid.minX - (leaf.frame.minX + inset)) <= 1)
                    #expect(abs(leaf.grid.maxX - (leaf.frame.maxX - inset)) <= 1)
                    #expect(abs(leaf.grid.maxY - (leaf.frame.maxY - inset)) <= 1 || leaf.grid.height == 0)
                }
            }
        }
    }

    /// Slot 0 is the one the owner types into, so it keeps its text whatever else the canvas holds.
    @Test func aCanvasWhoseFirstSlotCannotKeepTheFloorHoldsOneFrame() {
        let window = CGSize(width: 520, height: 400)
        let cell = CGSize(width: 8, height: 15.5)
        let caps = layout(LayoutInput(window: window, leafCount: 0, cell: cell, scale: 2))
        #expect(caps.cap == 1 && caps.textCap == 1)
        #expect(layout(LayoutInput(window: window, leafCount: 2, cell: cell, scale: 2)).issue == .canvasTooSmall)
        #expect(layout(LayoutInput(window: window, leafCount: 1, cell: cell, scale: 2)).leaves.map(\.kind) == [.text])
    }

    /// The cap is the largest count up to ten at which every frame is at least a device pixel each way after its gaps.
    @Test(arguments: [1, 2])
    func theCapStopsWhereTheNextCutWouldLeaveAFramePixelless(scale: Int) {
        for width in stride(from: 700, through: 2600, by: 37) {
            let input = LayoutInput(
                window: CGSize(width: CGFloat(width), height: 900), leafCount: 0,
                cell: CGSize(width: 8 / CGFloat(scale), height: 15 / CGFloat(scale)), scale: CGFloat(scale), showsSidebar: false)
            let cap = layout(input).cap
            var withCount = input
            withCount.leafCount = cap
            let out = layout(withCount)
            #expect(out.leaves.allSatisfy { $0.frame.width >= 1 / CGFloat(scale) && $0.frame.height >= 1 / CGFloat(scale) })
            if cap < LayoutInput.maxFrames {
                withCount.leafCount = cap + 1
                #expect(layout(withCount).issue == .canvasTooSmall, "\(width)")
            }
        }
    }

    @Test func theGapBetweenEveryPairOfFramesIsTheSettledTenPoints() {
        for display in Self.displays {
            let out = layout(display.input(leaves: 10, rounding: .pixel, showsSidebar: false))
            for (index, a) in out.leaves.enumerated() {
                for b in out.leaves.dropFirst(index + 1) {
                    let across = max(b.frame.minX - a.frame.maxX, a.frame.minX - b.frame.maxX)
                    let down = max(b.frame.minY - a.frame.maxY, a.frame.minY - b.frame.maxY)
                    #expect(max(across, down) >= 10)
                }
            }
        }
    }
}
