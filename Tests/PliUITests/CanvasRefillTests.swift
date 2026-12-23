import Darwin
import Foundation
import PliProtocol
import PliState
@testable import PliUI
import Testing

private func record(_ id: SessionID, name: String = "work") -> SessionRecord {
    SessionRecord(id: id, kind: .shell, worktree: "/tmp", repository: "/tmp", name: name, created: Timestamp(milliseconds: 1))
}

private func opened(_ fake: FakeHelper, as role: Role) -> Bool {
    fake.log.contains { if case .hello(_, let heard) = $0 { heard == role } else { false } }
}

/// SPEC 6.3 and 6.5: the cap limits what shows and never changes what the owner asked to see.
@MainActor @Suite struct CanvasRefillTests {
    private func fakes(_ count: Int, in harness: Harness) throws -> [FakeHelper] {
        try (0..<count).map { index in
            try FakeHelper(runtime: harness.test.runtime, worktree: "/tmp", screen: "frame\(index + 1)$ ")
        }
    }

    @Test func aRelaunchWithFiveLiveSessionsAndASavedCanvasOfThreeShowsFive() async throws {
        let harness = try Harness()
        let live = try fakes(5, in: harness)
        let ids = live.map(\.session)
        try harness.store.save(AppState(canvas: Array(ids.prefix(3)), sessions: ids.map { record($0) }))
        harness.manager.start()
        #expect(harness.manager.canvas.onCanvas == ids)
        #expect(harness.manager.canvas.offCanvas.isEmpty)
        for fake in live.suffix(2) {
            #expect(await eventually { opened(fake, as: .interactive) }, "a frame that returns at launch is attached to draw")
        }
        #expect(await eventually { harness.screen(ids[4]) == "frame5$" })
    }

    @Test func aRelaunchPutsTheMostRecentOffCanvasFramesFirstBeyondTheSavedCanvas() throws {
        let harness = try Harness()
        let live = try fakes(5, in: harness)
        let ids = live.map(\.session)
        let order = [ids[0], ids[1], ids[4], ids[3], ids[2]]
        try harness.store.save(AppState(canvas: [ids[0], ids[1]], sessions: order.map { record($0) }))
        harness.manager.start()
        #expect(harness.manager.canvas.onCanvas == order)
    }

    @Test func aRelaunchAtALowCapHoldsTheRestAndTheNextGrowBringsThemBack() async throws {
        let harness = try Harness()
        let live = try fakes(5, in: harness)
        let ids = live.map(\.session)
        try harness.store.save(AppState(canvas: Array(ids.prefix(3)), sessions: ids.map { record($0) }))
        harness.manager.setCap(2)
        harness.manager.start()
        #expect(harness.manager.canvas.onCanvas == Array(ids.prefix(2)))
        harness.manager.setCap(10)
        #expect(harness.manager.canvas.onCanvas == ids)
        #expect(await eventually { live.allSatisfy { opened($0, as: .interactive) } })
    }

    @Test func aCapThatFallsToTwoAndReturnsToTenNeverRewritesTheSavedCanvas() throws {
        let harness = try Harness()
        let live = try fakes(5, in: harness)
        let ids = live.map(\.session)
        try harness.store.save(AppState(canvas: Array(ids.prefix(3)), sessions: ids.map { record($0) }))
        harness.manager.start()
        harness.manager.setCap(2)
        harness.manager.flushSave()
        #expect(try harness.store.load().state.canvas == ids, "saved at a cap of two, the canvas is still what was asked for")
        harness.manager.setCap(10)
        harness.manager.flushSave()
        let saved = try harness.store.load().state
        #expect(saved.canvas == ids)
        #expect(saved.sessions.map(\.id) == ids)
        #expect(saved.parked.isEmpty)
    }

    @Test func theNextLaunchAfterALowCapSaveShowsEveryFrame() throws {
        let test = try TestRuntime()
        let first = try Harness(test: test)
        let live = try fakes(5, in: first)
        let ids = live.map(\.session)
        try first.store.save(AppState(canvas: Array(ids.prefix(3)), sessions: ids.map { record($0) }))
        first.manager.start()
        first.manager.setCap(1)
        first.manager.flushSave()
        first.manager.disconnect()
        let second = try Harness(test: test)
        second.manager.start()
        #expect(second.manager.canvas.onCanvas == ids)
    }

    @Test func aParkedFrameStaysOffThroughALaunchAndAGrow() throws {
        let harness = try Harness()
        let live = try fakes(3, in: harness)
        let ids = live.map(\.session)
        try harness.store.save(AppState(canvas: [ids[0], ids[2]], sessions: ids.map { record($0) }, parked: [ids[1]]))
        harness.manager.start()
        #expect(harness.manager.canvas.onCanvas == [ids[0], ids[2]])
        #expect(harness.manager.canvas.offCanvas == [ids[1]])
        harness.manager.setCap(1)
        harness.manager.setCap(10)
        #expect(harness.manager.canvas.offCanvas == [ids[1]])
        harness.manager.flushSave()
        #expect(try harness.store.load().state.parked == [ids[1]])
    }

    @Test func aGrowStartsABumpedFrameWhoseHelperIsGoneAndLeavesAParkedOneAlone() throws {
        let harness = try Harness()
        let live = try fakes(2, in: harness)
        let bumped = SessionID(), parked = SessionID()
        let ids = live.map(\.session)
        try harness.store.save(AppState(canvas: ids + [bumped], sessions: (ids + [bumped, parked]).map { record($0) }, parked: [parked]))
        harness.manager.setCap(2)
        harness.manager.start()
        #expect(harness.manager.canvas.onCanvas == ids)
        #expect(harness.manager.canvas.offCanvas == [bumped, parked])
        #expect(harness.manager.status(for: bumped) == .dormant, "off canvas it waits")
        harness.manager.setCap(10)
        #expect(harness.manager.canvas.onCanvas == ids + [bumped], "it kept its place in the canvas the owner asked for")
        #expect(harness.manager.status(for: bumped) != .dormant, "on canvas it starts")
        #expect(harness.manager.status(for: parked) == .dormant, "a grow never starts a parked frame")
    }

    @Test func aFrameWhoseHelperIsGoneWhileItIsOffCanvasWaitsAndStartsWhenTheCapRises() async throws {
        let harness = try Harness()
        let live = try fakes(2, in: harness)
        let ids = live.map(\.session)
        try harness.store.save(AppState(canvas: ids, sessions: ids.map { record($0) }))
        unlink(live[1].socketPath)
        harness.manager.start()
        harness.manager.setCap(1)
        #expect(await eventually { harness.manager.status(for: ids[1]) == .dormant })
        #expect(harness.manager.canvas.offCanvas == [ids[1]])
        harness.manager.setCap(10)
        #expect(harness.manager.canvas.onCanvas == ids)
        #expect(harness.manager.status(for: ids[1]) != .dormant)
    }

    @Test func closingAFrameAtTheCapBringsABumpedOneIn() async throws {
        let harness = try Harness()
        let live = try fakes(3, in: harness)
        let ids = live.map(\.session)
        try harness.store.save(AppState(canvas: ids, sessions: ids.map { record($0) }))
        harness.manager.start()
        harness.manager.setCap(2)
        #expect(harness.manager.canvas.offCanvas == [ids[2]])
        harness.manager.close(ids[1])
        #expect(Set(harness.manager.canvas.onCanvas) == [ids[0], ids[2]])
        #expect(harness.manager.canvas.offCanvas.isEmpty)
        #expect(await eventually { harness.screen(ids[2]) == "frame3$" })
    }

    @Test func aNewFrameAtTheCapBumpsTheSmallestAndItReturnsWithRoom() async throws {
        let harness = try Harness()
        let live = try fakes(2, in: harness)
        let ids = live.map(\.session)
        try harness.store.save(AppState(canvas: ids, sessions: ids.map { record($0) }))
        harness.manager.start()
        harness.manager.setCap(2)
        let fresh = harness.manager.openLeaf(.shell)
        #expect(harness.manager.canvas.onCanvas.count == 2)
        #expect(harness.manager.canvas.offCanvas == [ids[1]])
        harness.manager.setCap(3)
        #expect(Set(harness.manager.canvas.onCanvas) == [ids[0], ids[1], fresh])
        harness.manager.close(fresh)
    }
}
