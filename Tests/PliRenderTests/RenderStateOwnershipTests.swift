@testable import PliRender
import PliTerminal
import Testing

// A render state updated from a second terminal keeps the first one's rows wherever the
// second has no damage: libghostty-vt reuses a freed terminal's pages, so it reports a
// partial update. Measured on 1.0.1: 33 of 50 switches kept a stale row.
@Suite struct RenderStateOwnershipTests {
    @Test func eachAttachedMirrorGetsARenderStateOfItsOwn() throws {
        let f = try Fixture()
        f.terminal.write("abc")
        _ = try f.leaf.renderSettled()
        weak let first = f.leaf.state
        let mirror = try Terminal(columns: 20, rows: 6, scrollbackLimitBytes: 0)
        try f.leaf.attach(mirror)
        #expect(first == nil, "the dropped mirror's render state is still alive")
        #expect(try f.leaf.renderSettled() == .presented)
    }

    @Test func detachingReleasesTheRenderState() throws {
        let f = try Fixture()
        _ = try f.leaf.renderSettled()
        weak let state = f.leaf.state
        f.leaf.detach()
        #expect(state == nil)
        #expect(f.leaf.state == nil)
    }
}
