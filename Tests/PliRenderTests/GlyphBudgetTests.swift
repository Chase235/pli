import PliRender
import PliTerminal
import Testing

/// SPEC 8.2: a refresh shapes and rasterizes only so many glyphs it has not seen, and the rows that held the rest
/// build again on the next refresh.
@Suite(.serialized) struct GlyphBudgetTests {
    /// `count` distinct wide glyphs, 40 to a row, from the CJK block.
    private static func screen(_ count: Int) -> String {
        var text = ""
        for index in 0..<count {
            text.unicodeScalars.append(Unicode.Scalar(0x4E00 + UInt32(index))!)
            if index % 40 == 39 { text += "\r\n" }
        }
        return text
    }

    private func fixture(limit: Int?, glyphs: Int) throws -> Fixture {
        let renderer = try Renderer()
        if let limit { renderer.newGlyphLimit = limit }
        let f = try Fixture(columns: 80, rows: 8, padding: 0, renderer: renderer)
        f.terminal.write("\u{1b}[?25l" + Self.screen(glyphs))
        return f
    }

    /// Draws refresh by refresh until the leaf is complete, and returns how many refreshes that took.
    private func drawComplete(_ f: Fixture, limit: Int = 40) throws -> Int {
        var refreshes = 0
        repeat {
            f.renderer.beginRefresh()
            _ = try f.leaf.renderSettled()
            refreshes += 1
        } while f.leaf.hasPendingGlyphs && refreshes < limit
        return refreshes
    }

    @Test func aRefreshMakesNoMoreNewGlyphsThanTheLimit() throws {
        let f = try fixture(limit: 20, glyphs: 100)
        let before = f.renderer.atlas.count
        f.renderer.beginRefresh()
        #expect(try f.leaf.renderSettled() == .presented)
        #expect(f.renderer.atlas.count - before <= 20)
        #expect(f.leaf.hasPendingGlyphs)
    }

    @Test func theRestFollowOnLaterRefreshesAndTheScreenEndsComplete() throws {
        let f = try fixture(limit: 20, glyphs: 100)
        let before = f.renderer.atlas.count
        let refreshes = try drawComplete(f)
        #expect(refreshes == 5)
        #expect(f.renderer.atlas.count - before == 100)
        #expect(!f.leaf.hasPendingGlyphs)
        #expect(try f.leaf.renderSettled() == .unchanged)

        let whole = try fixture(limit: nil, glyphs: 100)
        _ = try whole.leaf.renderSettled()
        let a = try f.pixels(), b = try whole.pixels()
        #expect(a.width == b.width && a.height == b.height)
        var differing = 0
        for y in 0..<a.height {
            for x in 0..<a.width where a[x, y] != b[x, y] { differing += 1 }
        }
        #expect(differing == 0)
    }

    @Test func aGlyphLeftBlankDrawsNothingInItsCell() throws {
        let f = try fixture(limit: 5, glyphs: 40)
        f.renderer.beginRefresh()
        _ = try f.leaf.renderSettled()
        let p = try f.pixels()
        let inked = (0..<40).map { column in p.count(in: f.cell(column * 2, 0, span: 2)) { $0 != pliBackground } > 0 }
        #expect(inked.filter { $0 }.count == 5)
        #expect(inked.prefix(5).allSatisfy { $0 })
    }

    @Test func aRowThatAlreadyHasItsGlyphsIsNotBuiltAgain() throws {
        let f = try fixture(limit: 40, glyphs: 80)
        f.renderer.beginRefresh()
        _ = try f.leaf.renderSettled()
        #expect(f.leaf.hasPendingGlyphs)
        f.renderer.beginRefresh()
        _ = try f.leaf.renderSettled()
        #expect(!f.leaf.hasPendingGlyphs)
        #expect(f.leaf.lastFrame.rowsRebuilt == 1)
    }

    @Test func blanksAndGlyphsAlreadyMadeNeverSpendTheAllowance() throws {
        let f = try fixture(limit: 1, glyphs: 0)
        f.terminal.write("a b c a b c")
        f.renderer.beginRefresh()
        _ = try f.leaf.renderSettled()
        #expect(f.leaf.hasPendingGlyphs)
        _ = try drawComplete(f)
        f.terminal.write("\r\n a b c")
        f.renderer.beginRefresh()
        _ = try f.leaf.renderSettled()
        #expect(!f.leaf.hasPendingGlyphs)
    }

    @Test func aRendererWithNoLimitDrawsEveryGlyphAtOnce() throws {
        let f = try fixture(limit: nil, glyphs: 300)
        #expect(try f.leaf.renderSettled() == .presented)
        #expect(!f.leaf.hasPendingGlyphs)
    }
}
