import AppKit
import Foundation
import PliProtocol
import PliState
@testable import PliUI
import Testing

@MainActor @Suite struct SidebarHostTests {
    private func record(_ id: SessionID, worktree: String, repository: String, made: Int64 = 1) -> SessionRecord {
        SessionRecord(
            id: id, kind: .shell, worktree: worktree, repository: repository,
            name: LaunchPlan.name(worktree: worktree, home: "/tmp"), created: Timestamp(milliseconds: made))
    }

    @Test func favoritesAndTheRoomComeFromTheSavedStateAndGoBackToIt() throws {
        let harness = try Harness()
        let saved = [Favorite(worktree: "/src/atlas", repository: "/src/atlas")]
        try harness.store.save(AppState(favorites: saved, room: .work))
        harness.manager.start()
        let host: any SidebarHost = harness.manager
        #expect(host.favorites == saved)
        #expect(host.room == .work)

        let more = saved + [Favorite(worktree: "/src/harbor/.claude/worktrees/fix", repository: "/src/harbor")]
        host.setFavorites(more)
        host.setRoom(.personal)
        harness.manager.flushSave()
        let reread = try harness.store.load().state
        #expect(reread.favorites == more)
        #expect(reread.room == .personal)
    }

    @Test func aChangeThatChangesNothingSavesNothing() async throws {
        let harness = try Harness()
        let saved = [Favorite(worktree: "/src/atlas", repository: "/src/atlas")]
        try harness.store.save(AppState(favorites: saved, room: .work))
        harness.manager.start()
        try FileManager.default.removeItem(at: harness.test.support.appending(path: "state.json"))
        harness.manager.setFavorites(saved)
        harness.manager.setRoom(.work)
        try await Task.sleep(for: .milliseconds(80))
        harness.manager.waitForSaves()
        #expect(!FileManager.default.fileExists(atPath: harness.test.support.appending(path: "state.json").path), "nothing was saved")
    }

    @Test func aSessionReportsItsWorktreeAndRepository() throws {
        let harness = try Harness()
        let id = SessionID()
        try harness.store.save(AppState(sessions: [record(id, worktree: "/src/atlas/.claude/worktrees/fix", repository: "/src/atlas")]))
        harness.manager.start()
        let host: any SidebarHost = harness.manager
        #expect(host.place(of: id) == SessionPlace(worktree: "/src/atlas/.claude/worktrees/fix", repository: "/src/atlas"))
        #expect(host.place(of: SessionID()) == nil)
    }

    @Test func openingAFrameAtAPlaceStartsASessionThere() throws {
        let harness = try Harness()
        harness.manager.start()
        let place = SessionPlace(worktree: "/src/harbor/.claude/worktrees/fix", repository: "/src/harbor")
        let id = harness.manager.openLeaf(.claude, in: place)
        #expect(harness.manager.record(for: id)?.worktree == place.worktree)
        #expect(harness.manager.record(for: id)?.repository == place.repository)
        #expect(harness.manager.record(for: id)?.name == "fix")
        #expect(harness.manager.canvas.active == id)
    }

    @Test func theSessionManagerRunsTheSidebarEndToEnd() throws {
        let harness = try Harness()
        let first = SessionID()
        let second = SessionID()
        try harness.store.save(AppState(sessions: [
            record(first, worktree: "/src/atlas", repository: "/src/atlas"),
            record(second, worktree: "/src/atlas/.claude/worktrees/fix", repository: "/src/atlas", made: 2),
        ]))
        harness.manager.start()
        harness.manager.activate(first)
        let registry = CommandRegistry()
        let sidebar = PliUI.SidebarView(frame: NSRect(x: 0, y: 0, width: 260, height: 900))
        sidebar.connect(host: harness.manager, lifts: nil, commands: registry)
        let controller = try #require(sidebar.controller)
        #expect(controller.listRows.map(\.id) == [.frame(first), .frame(second)])

        #expect(registry.perform(.newFolder))
        let folders = harness.manager.sessionsModel.folders
        #expect(folders.count == 1)
        #expect(controller.listRows.first?.id == .folder(try #require(folders.first).id))
    }
}
