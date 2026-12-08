import Foundation
import PliProtocol
import PliState
@testable import PliUI
import Testing

/// Work and Personal (SPEC 11.13): each room keeps its own canvas, a frame belongs to the room it opened in for its life,
/// the hidden room's sessions keep running, and the switch names the hidden room's most urgent mark.
@MainActor @Suite struct RoomsTests {
    private func record(_ id: SessionID, _ room: Room, agent: AgentState = .idle, made: Int64 = 1) -> SessionRecord {
        SessionRecord(
            id: id, kind: .shell, worktree: "/tmp", repository: "/tmp", name: "w", created: Timestamp(milliseconds: made),
            agent: agent, room: room)
    }

    /// Two Personal helpers and one Work helper, saved with Personal on screen.
    private func rig(workAgent: AgentState = .idle) throws -> (Harness, personal: [FakeHelper], work: FakeHelper) {
        let harness = try Harness()
        let a = try FakeHelper(runtime: harness.test.runtime, worktree: "/tmp", screen: "a$ ")
        let b = try FakeHelper(runtime: harness.test.runtime, worktree: "/tmp", screen: "b$ ")
        let c = try FakeHelper(runtime: harness.test.runtime, worktree: "/tmp", screen: "c$ ")
        try harness.store.save(AppState(
            room: .personal, canvas: [a.session, b.session, c.session],
            sessions: [record(a.session, .personal), record(b.session, .personal, made: 2), record(c.session, .work, agent: workAgent, made: 3)]))
        harness.manager.start()
        return (harness, [a, b], c)
    }

    @Test func eachRoomBuildsItsCanvasFromItsOwnRecords() throws {
        let (harness, personal, work) = try rig()
        #expect(harness.manager.room == .personal)
        #expect(Set(harness.manager.canvas.leaves) == Set(personal.map(\.session)))
        #expect(!harness.manager.canvas.contains(work.session))
        #expect(Set(harness.manager.sessionsModel.sessions.map(\.id)) == Set(personal.map(\.session)), "the list shows the room on screen")
        harness.manager.setRoom(.work)
        #expect(harness.manager.canvas.leaves == [work.session])
        #expect(harness.manager.sessionsModel.sessions.map(\.id) == [work.session])
        #expect(harness.manager.canvas.session(number: 1) == work.session, "numbers count within the room")
    }

    @Test func theHiddenRoomsSessionsKeepRunningAcrossASwitch() async throws {
        let (harness, personal, work) = try rig()
        func roles(_ fake: FakeHelper) -> [Role?] {
            fake.log.compactMap { if case .hello(_, let role) = $0 { role } else { nil } }
        }
        #expect(await eventually { roles(work).contains(.events) && personal.allSatisfy { roles($0).contains(.interactive) } })
        harness.manager.setRoom(.work)
        #expect(await eventually { roles(work).last == .interactive && personal.allSatisfy { roles($0).last == .events } })
        #expect(harness.manager.status(for: personal[0].session) == .live, "out of sight is not closed")
        #expect(harness.manager.record(for: personal[0].session)?.room == .personal)
    }

    @Test func activatingAHiddenFrameShowsItsRoom() throws {
        let (harness, _, work) = try rig()
        var heard: [Room] = []
        harness.manager.onRoomChange = { heard.append($0) }
        harness.manager.activate(work.session)
        #expect(harness.manager.room == .work && heard == [.work])
        #expect(harness.manager.canvas.active == work.session)
    }

    @Test func theSwitchCarriesTheHiddenRoomsMostUrgentMark() async throws {
        let (harness, _, work) = try rig(workAgent: .blocked(.question))
        #expect(await eventually { harness.manager.sessionsModel.waiting[.work] == .ring })
        harness.manager.setRoom(.work)
        #expect(await eventually { harness.manager.sessionsModel.waiting[.personal] != .ring }, "Personal's frames are idle")
        #expect(harness.manager.record(for: work.session)?.agent == .blocked(.question))
    }

    /// A frame counts while its session is starting, connecting or live. A saved frame with no helper, and one whose
    /// helper ended, do not.
    @Test func eachRoomCountsItsRunningSessions() async throws {
        let harness = try Harness()
        let a = try FakeHelper(runtime: harness.test.runtime, worktree: "/tmp", screen: "a$ ")
        let b = try FakeHelper(runtime: harness.test.runtime, worktree: "/tmp", screen: "b$ ")
        let c = try FakeHelper(runtime: harness.test.runtime, worktree: "/tmp", screen: "c$ ")
        let saved = SessionID()
        try harness.store.save(AppState(
            room: .personal, canvas: [a.session, b.session, c.session, saved],
            sessions: [
                record(a.session, .personal), record(b.session, .personal, made: 2), record(c.session, .work, made: 3),
                record(saved, .personal, made: 4),
            ]))
        harness.manager.start()
        let model = harness.manager.sessionsModel
        #expect(await eventually { model.running == [.personal: 2, .work: 1] }, "\(model.running)")
        b.kill()
        #expect(await eventually { model.running == [.personal: 1, .work: 1] }, "\(model.running)")
        harness.manager.setRoom(.work)
        #expect(model.running == [.personal: 1, .work: 1], "the count is the room's, whichever room shows")
    }

    @Test func bothRoomsAndTheRoomOnScreenSurviveARelaunch() throws {
        let (harness, personal, work) = try rig()
        harness.manager.setRoom(.work)
        harness.manager.flushSave()
        let saved = try harness.store.load().state
        #expect(saved.room == .work)
        #expect(Set(saved.canvas) == Set(personal.map(\.session) + [work.session]))
        #expect(Set(saved.sessions.map(\.id)) == Set(personal.map(\.session) + [work.session]))
        let again = try Harness(test: harness.test)
        again.manager.start()
        #expect(again.manager.room == .work && again.manager.canvas.leaves == [work.session])
    }

    @Test func aFrameBelongsToTheRoomItOpenedIn() throws {
        let harness = try Harness()
        harness.manager.start()
        let personal = harness.manager.openLeaf(.shell)
        harness.manager.setRoom(.work)
        let work = harness.manager.openLeaf(.claude, in: SessionPlace(worktree: "/src/atlas", repository: "/src/atlas"))
        #expect(harness.manager.record(for: personal)?.room == .personal)
        #expect(harness.manager.record(for: work)?.room == .work)
        #expect(harness.manager.canvas.leaves == [work])
        harness.manager.setRoom(.personal)
        #expect(harness.manager.canvas.leaves == [personal])
    }

    @Test func aFolderBelongsToTheRoomItWasMadeIn() throws {
        let (harness, personal, work) = try rig()
        let personalFolder = FolderID(), workFolder = FolderID()
        harness.manager.changeFolders(.create(personalFolder, name: "Pricing", holding: [personal[0].session]))
        harness.manager.setRoom(.work)
        harness.manager.changeFolders(.create(workFolder, name: "Close", holding: [work.session]))
        #expect(harness.manager.sessionsModel.folders.map(\.id) == [workFolder])
        harness.manager.setRoom(.personal)
        #expect(harness.manager.sessionsModel.folders.map(\.id) == [personalFolder])
        harness.manager.flushSave()
        let saved = try harness.store.load().state.folders
        #expect(saved[id: workFolder]?.room == .work && saved[id: personalFolder]?.room == .personal)
    }

    @Test func eachRoomLaunchesOnItsOwnLogin() throws {
        let runtime = try RuntimeDirectory(temporaryDirectory: "/var/folders/x/T/")
        let inherited = ["PATH": "/usr/bin", "CLAUDE_CONFIG_DIR": "/elsewhere"]
        let work = LaunchPlan.environment(base: inherited, runtime: runtime, locale: "en_US", room: .work, home: "/Users/me")
        #expect(work["CLAUDE_CONFIG_DIR"] == "/Users/me/.claude-work")
        let personal = LaunchPlan.environment(base: inherited, runtime: runtime, locale: "en_US", room: .personal, home: "/Users/me")
        #expect(personal["CLAUDE_CONFIG_DIR"] == nil, "Personal is Claude's default folder, whatever pli itself inherited")
        #expect(personal["PATH"] == "/usr/bin")
    }
}
