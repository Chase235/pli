import Foundation
import PliProtocol
import PliState
@testable import PliUI
import Testing

private func record(_ id: SessionID) -> SessionRecord {
    SessionRecord(id: id, kind: .shell, worktree: "/tmp", repository: "/tmp", name: "work", created: Timestamp(milliseconds: 1))
}

private func isFailed(_ status: SessionStatus?) -> Bool {
    if case .failed? = status { true } else { false }
}

/// A State for `id`, as a helper's link would queue it.
private func state(_ id: SessionID, agent: AgentState = .idle) -> Inbound {
    .state(SessionState(
        stamp: EventStamp(epoch: Epoch(), sequence: 1), session: id, agent: agent, agentRevision: 1,
        agentSince: Timestamp(milliseconds: 1), title: "", workingDirectory: "/tmp", progress: nil, foreground: nil,
        outputOffset: 0, inputAcked: 0, size: nil))
}

private func wrongMajor() -> Inbound {
    .hello(Hello(version: Wire.major + 1, build: "other"))
}

/// A link that a session has dropped must not move it again, however many of its updates are still queued.
@MainActor @Suite struct SessionManagerStaleLinkTests {
    private func liveHarness() async throws -> (Harness, FakeHelper, Int) {
        let harness = try Harness()
        let fake = try FakeHelper(runtime: harness.test.runtime, worktree: "/tmp", screen: "$ ")
        try harness.store.save(AppState(canvas: [fake.session], sessions: [record(fake.session)]))
        harness.manager.start()
        #expect(await eventually { harness.manager.status(for: fake.session) == .live })
        let link = try #require(harness.manager.linkID(for: fake.session))
        return (harness, fake, link)
    }

    @Test func aStateAfterAFailingHelloInOneBatchLeavesTheSessionFailed() async throws {
        let (harness, fake, link) = try await liveHarness()
        harness.manager.linkUpdate(
            .received([wrongMajor(), state(fake.session)], payloadBytes: 0), session: fake.session, link: link)
        #expect(isFailed(harness.manager.status(for: fake.session)))
    }

    @Test func aLaterUpdateFromAFailedLinkIsDropped() async throws {
        let (harness, fake, link) = try await liveHarness()
        harness.manager.linkUpdate(.received([wrongMajor()], payloadBytes: 0), session: fake.session, link: link)
        #expect(isFailed(harness.manager.status(for: fake.session)))
        harness.manager.linkUpdate(.received([state(fake.session)], payloadBytes: 0), session: fake.session, link: link)
        #expect(isFailed(harness.manager.status(for: fake.session)), "a failed leaf with no link must not read live")
    }

    @Test func aStateQueuedBehindALinkEndIsDropped() async throws {
        let (harness, fake, link) = try await liveHarness()
        harness.manager.linkUpdate(.ended(.closedByPeer), session: fake.session, link: link)
        #expect(harness.manager.status(for: fake.session) == .exited(nil))
        harness.manager.linkUpdate(.received([state(fake.session)], payloadBytes: 0), session: fake.session, link: link)
        #expect(harness.manager.status(for: fake.session) == .exited(nil), "an ended link has nothing more to say")
    }

    @Test func aHelperThatHangsUpLeavesTheAttentionQueue() async throws {
        let harness = try Harness()
        let one = try FakeHelper(runtime: harness.test.runtime, worktree: "/tmp", screen: "$ ")
        let two = try FakeHelper(runtime: harness.test.runtime, worktree: "/tmp", screen: "$ ")
        try harness.store.save(AppState(canvas: [one.session, two.session], sessions: [record(one.session), record(two.session)]))
        harness.manager.start()
        #expect(await eventually { harness.manager.status(for: one.session) == .live && harness.manager.status(for: two.session) == .live })
        two.push(agent: .error(seen: false))
        #expect(await eventually { harness.manager.record(for: two.session)?.agent == .error(seen: false) })
        let link = try #require(harness.manager.linkID(for: two.session))
        harness.manager.linkUpdate(.ended(.closedByPeer), session: two.session, link: link)
        #expect(harness.manager.status(for: two.session) == .exited(nil))
        #expect(harness.manager.mark(for: two.session) == .dash)
        harness.manager.jumpToWaiting()
        #expect(harness.manager.canvas.active == one.session, "a leaf that shows a dash is not waiting for anyone")
    }
}
