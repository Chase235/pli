import IOSurface
@testable import PliRender
import PliTerminal
import Testing

private func purgeability(_ surface: IOSurfaceRef) -> UInt32 {
    var state: UInt32 = 0
    // 3 is kIOSurfacePurgeableKeepCurrent: report the state without changing it.
    IOSurfaceSetPurgeable(surface, 3, &state)
    return state
}

/// SPEC 6.3: a leaf that leaves the canvas keeps its last image for its return, in memory the system may take back.
@Suite struct HeldImageTests {
    @Test func aLeafThatNeverDrewHasNothingToHold() throws {
        let f = try Fixture(columns: 10, rows: 3)
        #expect(f.leaf.retire() == nil)
    }

    @Test func aRetiredLeafHandsOverItsPresentedSurfaceWithoutCopyingIt() throws {
        let f = try Fixture(columns: 10, rows: 3)
        f.terminal.write("one")
        _ = try f.leaf.renderSettled()
        let shown = try #require(f.leaf.presentedSurface)
        let held = try #require(f.leaf.retire())
        #expect(held.surface === shown)
        #expect(held.isVolatile)
        #expect(purgeability(shown) == Purgeable.volatile)
    }

    @Test func claimingMakesTheSurfaceWholeAgainAndKeepsItsPixels() throws {
        let f = try Fixture(columns: 10, rows: 3)
        f.terminal.write("\u{1b}[?25l\u{1b}[48;2;255;0;0mAAAA")
        _ = try f.leaf.renderSettled()
        let before = try Pixels(try #require(try f.leaf.capture()))
        let held = try #require(f.leaf.retire())
        let surface = try #require(held.claim())
        #expect(surface === held.surface)
        #expect(purgeability(surface) == Purgeable.nonVolatile)
        #expect(!held.isVolatile)
        let after = try Pixels(try Target.image(of: surface))
        #expect(after.count(in: f.cell(0, 0, span: 4)) { $0.red > 150 && $0.green < 80 } == before.count(in: f.cell(0, 0, span: 4)) { $0.red > 150 && $0.green < 80 })
    }

    @Test func aPurgedSurfaceClaimsNothing() throws {
        let f = try Fixture(columns: 10, rows: 3)
        f.terminal.write("one")
        _ = try f.leaf.renderSettled()
        let held = try #require(f.leaf.retire())
        #expect(IOSurfaceSetPurgeable(held.surface, Purgeable.empty, nil) == KERN_SUCCESS)
        #expect(held.claim() == nil)
    }

    @Test func aFrameStillOnTheGPUGoesVolatileOnceTheWorkIsDoneAndRetiringNeverWaitsForIt() async throws {
        let f = try Fixture(columns: 60, rows: 30)
        f.leaf.cpuRowLimit = 0
        f.terminal.write("\u{1b}[?25l" + (1 ... 30).map { "line \($0)" }.joined(separator: "\r\n"))
        _ = try f.leaf.renderSettled()
        let held = try #require(f.leaf.retire())
        let done = f.leaf.presentedCommandBuffer
        let volatile = await eventuallyTrue { held.isVolatile }
        #expect(volatile)
        #expect(done?.status == .completed)
    }

    @Test func aSurfaceClaimedBeforeTheWorkIsDoneStaysWhole() async throws {
        let f = try Fixture(columns: 60, rows: 30)
        f.leaf.cpuRowLimit = 0
        f.terminal.write("\u{1b}[?25l" + (1 ... 30).map { "line \($0)" }.joined(separator: "\r\n"))
        _ = try f.leaf.renderSettled()
        let held = try #require(f.leaf.retire())
        let surface = try #require(held.claim())
        try await Task.sleep(for: .milliseconds(100))
        #expect(purgeability(surface) == Purgeable.nonVolatile)
    }
}

private func eventuallyTrue(timeout: Duration = .seconds(2), _ condition: @escaping () -> Bool) async -> Bool {
    let deadline = ContinuousClock.now + timeout
    while ContinuousClock.now < deadline {
        if condition() { return true }
        try? await Task.sleep(for: .milliseconds(5))
    }
    return condition()
}
