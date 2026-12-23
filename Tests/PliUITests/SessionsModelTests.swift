import Foundation
import PliProtocol
import PliState
@testable import PliUI
import Testing

private func record(_ id: SessionID, worktree: String = "/src/atlas/.claude/worktrees/fix", repository: String = "/src/atlas") -> SessionRecord {
    SessionRecord(
        id: id, kind: .shell, worktree: worktree, repository: repository,
        name: LaunchPlan.name(worktree: worktree, home: "/tmp"), created: Timestamp(milliseconds: 1))
}

@MainActor @Suite struct SessionsModelTests {
    @Test func everySessionIsListedByItsFrameNumber() throws {
        let harness = try Harness()
        let one = try FakeHelper(runtime: harness.test.runtime, worktree: "/src/atlas/.claude/worktrees/fix")
        let two = try FakeHelper(runtime: harness.test.runtime, worktree: "/src/harbor")
        let dormant = SessionID()
        try harness.store.save(AppState(
            canvas: [one.session, two.session],
            sessions: [record(one.session), record(two.session, worktree: "/src/harbor", repository: "/src/harbor"), record(dormant, worktree: "/tmp", repository: "/tmp")],
            parked: [dormant]))
        harness.manager.start()
        let model = harness.manager.sessionsModel
        #expect(model.sessions.map(\.id) == [one.session, two.session, dormant])
        #expect(model.sessions.map(\.number) == [1, 2, 3])
        #expect(model.sessions.map(\.isOnCanvas) == [true, true, false])
        #expect(model.sessions.map(\.isActive) == [true, false, false])
        #expect(model.sessions.map(\.repository) == ["atlas", "harbor", "~"])
        #expect(model.sessions.map(\.worktree) == ["fix", "harbor", "~"])
        #expect(model.active?.id == one.session)
        #expect(model[dormant]?.mark == .smallDimDot)
    }

    @Test func swapsRenumberAndMarksFollowTheAgent() async throws {
        let harness = try Harness()
        let one = try FakeHelper(runtime: harness.test.runtime, worktree: "/tmp")
        let two = try FakeHelper(runtime: harness.test.runtime, worktree: "/tmp")
        try harness.store.save(AppState(canvas: [one.session, two.session], sessions: [record(one.session), record(two.session)]))
        harness.manager.start()
        let model = harness.manager.sessionsModel
        var heard = 0
        let observation = model.observe { _ in heard += 1 }
        harness.manager.activate(two.session)
        #expect(model.sessions.map(\.id) == [two.session, one.session])
        #expect(model.active?.id == two.session)
        #expect(heard == 1)
        two.push(agent: .working)
        #expect(await eventually { model[two.session]?.mark == .filledDot })
        one.push(agent: .blocked(.permission))
        #expect(await eventually { model[one.session]?.mark == .ring })
        let before = heard
        two.push(agent: .working)
        try await Task.sleep(for: .milliseconds(50))
        #expect(heard == before, "a state that changes nothing on screen tells no one")
        observation.cancel()
    }

    @Test func foldersComeFromTheStateAndChangeThroughTheManager() async throws {
        let harness = try Harness()
        let a = SessionID(), b = SessionID()
        let folder = FolderID()
        var folders = Folders()
        folders.apply(.create(folder, name: "Pricing launch", holding: [b]))
        try harness.store.save(AppState(sessions: [record(a), record(b)], folders: folders))
        harness.manager.start()
        let model = harness.manager.sessionsModel
        #expect(model.folders.map(\.name) == ["Pricing launch"])
        #expect(model[b]?.folder == folder)
        #expect(model[a]?.folder == nil)
        harness.manager.changeFolders(.move(a, to: folder))
        #expect(model[a]?.folder == folder)
        #expect(model.folders[id: folder]?.members == [b, a])
        harness.manager.changeFolders(.create(FolderID(), name: "Ghost", holding: [SessionID()]))
        #expect(model.folders.last?.members.isEmpty == true, "a folder never holds a session the app does not know")
        harness.manager.close(a)
        #expect(model.folders[id: folder]?.members == [b], "closing a frame takes it out of its folder")
        #expect(model[a] == nil)
        harness.manager.flushSave()
        #expect(try harness.store.load().state.folders[id: folder]?.members == [b], "folders persist with the session records")
    }
}
