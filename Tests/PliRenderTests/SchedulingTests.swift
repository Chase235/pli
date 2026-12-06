import Metal
@testable import PliRender
import Testing

/// SPEC 8.3 and 16.3: a refresh that draws several leaves on the GPU commits every leaf's work first and waits for the
/// work to be scheduled once, so the main thread is not blocked for each leaf in turn. Core Animation may read a surface
/// once its work is scheduled, so whoever defers the wait must make it before the layer change is committed.
@Suite struct SchedulingTests {
    private func gpuFixture() throws -> Fixture {
        let f = try Fixture(columns: 60, rows: 30)
        f.leaf.cpuRowLimit = 0
        f.terminal.write("\u{1b}[?25l" + (1 ... 30).map { "line \($0)" }.joined(separator: "\r\n"))
        return f
    }

    private func scheduled(_ buffer: (any MTLCommandBuffer)?) -> Bool {
        guard let status = buffer?.status else { return false }
        return status.rawValue >= MTLCommandBufferStatus.scheduled.rawValue
    }

    @Test func aGPUFrameRenderedWithTheWaitDeferredLeavesItsWorkPendingUntilAwaited() throws {
        let f = try gpuFixture()
        #expect(try f.leaf.render(awaitingScheduling: false) == .presented)
        #expect(f.leaf.pendingScheduling != nil)
        #expect(f.leaf.pendingScheduling === f.leaf.presentedCommandBuffer)
        let work = f.leaf.pendingScheduling
        try f.leaf.awaitScheduling()
        #expect(f.leaf.pendingScheduling == nil)
        #expect(scheduled(work))
    }

    @Test func aRenderThatWaitsItselfLeavesNothingPendingAndItsWorkScheduled() throws {
        let f = try gpuFixture()
        #expect(try f.leaf.render() == .presented)
        #expect(f.leaf.pendingScheduling == nil)
        #expect(scheduled(f.leaf.presentedCommandBuffer))
    }

    @Test func aCPUFrameHasNoWorkToAwaitWhateverTheMode() throws {
        let f = try Fixture(columns: 20, rows: 6)
        f.terminal.write("\u{1b}[?25lone")
        #expect(try f.leaf.render(awaitingScheduling: false) == .presented)
        #expect(f.leaf.lastFrame.drewOnCPU)
        #expect(f.leaf.pendingScheduling == nil)
        try f.leaf.awaitScheduling()
    }

    @Test func awaitingWithNothingPendingIsANoOp() throws {
        let f = try Fixture(columns: 20, rows: 6)
        try f.leaf.awaitScheduling()
        #expect(f.leaf.pendingScheduling == nil)
    }

    @Test func aSecondRenderSettlesTheWaitTheFirstLeftBehind() throws {
        let f = try gpuFixture()
        #expect(try f.leaf.render(awaitingScheduling: false) == .presented)
        let first = f.leaf.pendingScheduling
        f.terminal.write("\u{1b}[1;1Hchanged")
        #expect(try f.leaf.render(awaitingScheduling: false) == .presented)
        #expect(scheduled(first))
        #expect(f.leaf.pendingScheduling !== first)
        try f.leaf.awaitScheduling()
        #expect(f.leaf.pendingScheduling == nil)
    }

    @Test func aFrameWhoseWorkFailedAfterItWasPresentedDrawsAgainOnTheNextRender() throws {
        let f = try gpuFixture()
        #expect(try f.leaf.render(awaitingScheduling: false) == .presented)
        #expect(throws: RenderError.self) { try f.leaf.recordScheduling(status: .error, error: nil) }
        #expect(try f.leaf.renderSettled() == .presented)
    }

    @Test func workThatWasScheduledRecordsNothing() throws {
        let f = try gpuFixture()
        #expect(try f.leaf.render(awaitingScheduling: false) == .presented)
        try f.leaf.recordScheduling(status: .scheduled, error: nil)
        try f.leaf.awaitScheduling()
        #expect(try f.leaf.render() == .unchanged)
    }
}
