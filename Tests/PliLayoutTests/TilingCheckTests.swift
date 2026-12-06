import CoreGraphics
import Testing
import PliLayout

@Suite struct TilingCheckTests {
    /// Four leaves that all show their text, on a canvas wide enough for the spiral to turn.
    static let input = LayoutInput(window: CGSize(width: 5101, height: 1131), leafCount: 4,
                                   cell: CGSize(width: 8, height: 15.5), scale: 2, rounding: .pixel)
    /// Six leaves on the 14-inch: two with their text and four miniatures.
    static let named = Display.laptop.input(leaves: 6, rounding: .cell)

    static func brokenNames(_ change: (inout LayoutOutput) -> Void) -> [String] {
        var out = layout(named)
        change(&out)
        return TilingCheck(named)?.problems(out) ?? ["no check"]
    }

    static func broken(_ change: (inout LayoutOutput) -> Void) -> [String] {
        var out = layout(input)
        change(&out)
        return TilingCheck(input)?.problems(out) ?? ["no check"]
    }

    @Test func aRealLayoutHasNoProblems() throws {
        let check = try #require(TilingCheck(Self.input))
        #expect(check.problems(layout(Self.input)) == [])
    }

    @Test func everyBreakageIsCaught() {
        let breakages: [(String, (inout LayoutOutput) -> Void)] = [
            ("leaf moved half a point", { $0.leaves[1].frame.origin.x += 0.5 }),
            ("leaf grown over the gap", { $0.leaves[0].frame.size.width += 0.5 }),
            ("leaf off the pixel grid", { $0.leaves[2].frame.origin.y += 0.25 }),
            ("leaf shrunk inside its place", { $0.leaves[3].frame.size.height -= 0.5 }),
            ("leaves swapped", { $0.leaves.swapAt(2, 3) }),
            ("leaf dropped", { $0.leaves.removeLast() }),
            ("columns miscounted", { $0.leaves[2].columns += 1 }),
            ("grid moved", { $0.leaves[1].grid.origin.y += 0.5 }),
            ("strip resized", { $0.leaves[0].labelStrip.size.height = 0 }),
            ("sidebar widened", { $0.sidebar.size.width += 0.5 }),
            ("canvas moved", { $0.canvas.origin.x -= 0.5 }),
            ("issue with leaves", { $0.issue = .canvasTooSmall }),
        ]
        for (name, change) in breakages {
            #expect(!Self.broken(change).isEmpty, "\(name)")
        }
    }

    @Test func aRealLayoutWithMiniaturesHasNoProblems() throws {
        let out = layout(Self.named)
        let check = try #require(TilingCheck(Self.named))
        #expect(out.leaves.map(\.isMiniature) == [false, false, true, true, true, true])
        #expect(check.problems(out) == [])
    }

    @Test func everyMiniatureBreakageIsCaught() {
        let breakages: [(String, (inout LayoutOutput) -> Void)] = [
            ("miniature moved a pixel", { $0.leaves[3].frame.origin.y += 0.5 }),
            ("miniature grown over the gap", { $0.leaves[2].frame.size.height += 0.5 }),
            ("miniature narrowed", { $0.leaves[5].frame.size.width -= 0.5 }),
            ("miniature given cells", { $0.leaves[2].columns = 3 }),
            ("miniature marked text", { $0.leaves[2].kind = .text }),
            ("text marked miniature", { $0.leaves[1].kind = .miniature }),
            ("miniatures reordered", { $0.leaves.swapAt(2, 3) }),
            ("strip moved", { $0.leaves[3].labelStrip.origin.x += 0.5 }),
            ("label form wrong", { $0.leaves[3].label = .none }),
            ("image area grown", { $0.leaves[4].grid.size.width += 0.5 }),
            ("miniature dropped", { $0.leaves.removeLast() }),
        ]
        for (name, change) in breakages {
            #expect(!Self.brokenNames(change).isEmpty, "\(name)")
        }
    }

    @Test func leavesCloserThanTheGapAreCaught() throws {
        let check = try #require(TilingCheck(Self.input))
        let first = Box(x: 0, y: 0, width: 100, height: 100)
        let apart = Box(x: 100 + check.gap, y: 0, width: 50, height: 100)
        let close = Box(x: 99 + check.gap, y: 0, width: 50, height: 100)
        let over = Box(x: 50, y: 50, width: 100, height: 100)
        #expect(check.separationProblems([first, apart]).isEmpty)
        #expect(check.separationProblems([first, close]).count == 1)
        #expect(check.separationProblems([first, apart, over]).count == 2)
    }

    @Test func aCleanTilingWithTheWrongShareIsCaught() {
        let problems = Self.broken { out in
            out.leaves[0].frame.size.width -= 0.5
            out.leaves[0].labelStrip.size.width -= 0.5
            for k in [1, 3] {
                out.leaves[k].frame.origin.x -= 0.5
                out.leaves[k].frame.size.width += 0.5
                out.leaves[k].labelStrip.origin.x -= 0.5
                out.leaves[k].labelStrip.size.width += 0.5
                out.leaves[k].grid.origin.x -= 0.5
            }
        }
        #expect(problems.count == 2, "\(problems)")
        #expect(problems.allSatisfy { $0.contains("not round") }, "\(problems)")
    }
}
