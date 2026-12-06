import AppKit
import Foundation
import PliProtocol
import PliState
@testable import PliUI
import Testing

/// Cmd-J and Cmd-Shift-J through the registry, over live fake helpers: the order is SPEC 9.3's.
@MainActor @Suite struct AttentionJumpTests {
    @MainActor private struct Rig {
        let controller: AppController
        let fakes: [FakeHelper]
        let test: TestRuntime
        let defaults = TestDefaults()

        init(sessions count: Int) throws {
            let test = try TestRuntime()
            self.test = test
            let environment = SessionEnvironment(
                runtime: test.runtime, stateDirectory: test.support, helpersDirectory: test.support.appendingPathComponent("helpers"),
                helperSource: nil, build: "pli test", processEnvironment: ["PATH": "/usr/bin:/bin", "HOME": "/tmp"],
                home: "/tmp", locale: "en_US", saveDelay: .milliseconds(20))
            let fakes = try (0..<count).map { _ in try FakeHelper(runtime: test.runtime, kind: .claude(session: UUID()), worktree: "/tmp") }
            self.fakes = fakes
            let records = fakes.enumerated().map { index, fake in
                SessionRecord(
                    id: fake.session, kind: .claude(session: UUID()), worktree: "/tmp", repository: "/tmp", name: "w\(index)",
                    created: Timestamp(milliseconds: 1))
            }
            try StateStore(directory: test.support).save(AppState(canvas: fakes.map(\.session), sessions: records))
            controller = AppController(environment: environment, defaults: defaults.defaults, capturePath: nil, system: StubSystemAppearance(.graphite))
            controller.manager.start()
        }

        var active: SessionID? { controller.manager.canvas.active }
        func jump() { #expect(controller.commands.perform(.nextWaitingFrame)) }
        func back() { #expect(controller.commands.perform(.previousFrame)) }
        func state(_ index: Int, is expected: AgentState) async -> Bool {
            fakes[index].push(agent: expected)
            return await eventually { controller.manager.record(for: fakes[index].session)?.agent == expected }
        }

        func settle() async -> Bool {
            await eventually { fakes.allSatisfy { controller.manager.status(for: $0.session) == .live } }
        }
    }

    @Test func cmdJVisitsBlockedThenErrorThenDoneAndWraps() async throws {
        let rig = try Rig(sessions: 4)
        #expect(await rig.settle())
        let f = rig.fakes.map(\.session)
        #expect(rig.active == f[0])
        #expect(await rig.state(3, is: .done(seen: false)))
        #expect(await rig.state(2, is: .error(seen: false)))
        #expect(await rig.state(1, is: .blocked(.unspecified)))
        rig.jump()
        #expect(rig.active == f[1], "blocked first")
        rig.jump()
        #expect(rig.active == f[2], "then error")
        rig.jump()
        #expect(rig.active == f[3], "then done")
    }

    @Test func withinATierTheLongestWaitingComesFirst() async throws {
        let rig = try Rig(sessions: 3)
        #expect(await rig.settle())
        let f = rig.fakes.map(\.session)
        #expect(await rig.state(2, is: .done(seen: false)))
        try await Task.sleep(for: .milliseconds(20))
        #expect(await rig.state(1, is: .done(seen: false)))
        rig.jump()
        #expect(rig.active == f[2], "done earlier, so first")
    }

    @Test func cmdShiftJSwapsBackToTheFrameBeforeTheJump() async throws {
        let rig = try Rig(sessions: 3)
        #expect(await rig.settle())
        let f = rig.fakes.map(\.session)
        #expect(await rig.state(2, is: .blocked(.unspecified)))
        rig.jump()
        #expect(rig.active == f[2])
        rig.back()
        #expect(rig.active == f[0])
        rig.back()
        #expect(rig.active == f[2], "twice is a round trip")
    }

    @Test func nothingHappensWhenNothingWaits() async throws {
        let rig = try Rig(sessions: 2)
        #expect(await rig.settle())
        let before = rig.active
        rig.jump()
        #expect(rig.active == before)
        rig.back()
        #expect(rig.active == before)
    }

    @Test func aWaitingSessionKeepsItsRingMarkAndALeftOffCanvasOneStaysInTheQueue() async throws {
        let rig = try Rig(sessions: 11)
        #expect(await rig.settle())
        let off = rig.fakes[10].session
        #expect(rig.controller.manager.sessionsModel[off]?.isOnCanvas == false)
        #expect(await rig.state(10, is: .blocked(.unspecified)))
        #expect(await eventually { rig.controller.manager.sessionsModel[off]?.mark == .ring })
        rig.jump()
        #expect(rig.active == off, "a session off canvas is reached and promoted")
        #expect(rig.controller.manager.sessionsModel[off]?.isOnCanvas == true)
    }
}
