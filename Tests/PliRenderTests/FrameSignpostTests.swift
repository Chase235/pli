import IOSurface
@testable import PliRender
import Testing

/// SPEC 16.3 proves draw on damage by counting the signpost each presented frame emits.
@Suite struct FrameSignpostTests {
    @Test func everyPresentedFrameEmitsOneSignpostAndNothingElseDoes() throws {
        let f = try Fixture()
        var presented = 0
        for step in 0..<40 {
            if step.isMultiple(of: 4) { f.terminal.write("x") }
            if try f.leaf.renderSettled() == .presented { presented += 1 }
            #expect(f.leaf.frameSignpost.count == presented)
        }
        #expect(presented == 10)
    }

    @Test func frozenAndDeferredFramesEmitNone() throws {
        let f = try Fixture()
        f.terminal.write("a")
        _ = try f.leaf.renderSettled()
        let first = try #require(f.leaf.presentedSurface)
        f.terminal.write("b")
        _ = try f.leaf.renderSettled()
        let count = f.leaf.frameSignpost.count
        f.leaf.freeze()
        f.terminal.write("c")
        #expect(try f.leaf.renderSettled() == .frozen)
        f.leaf.thaw()
        IOSurfaceIncrementUseCount(first)
        #expect(try f.leaf.render() == .deferred)
        IOSurfaceDecrementUseCount(first)
        #expect(f.leaf.frameSignpost.count == count)
        #expect(try f.leaf.renderSettled() == .presented)
        #expect(f.leaf.frameSignpost.count == count + 1)
    }
}
