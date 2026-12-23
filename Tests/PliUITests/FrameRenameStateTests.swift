import Foundation
import PliProtocol
import PliState
@testable import PliUI
import Testing

private func record(_ id: SessionID, worktree: String = "/work/atlas/fix-ledger", name: String = "fix-ledger") -> SessionRecord {
    SessionRecord(id: id, kind: .shell, worktree: worktree, repository: "/work/atlas", name: name, created: Timestamp(milliseconds: 1))
}

/// SPEC 11.1: a frame's name is its record's, set from the sidebar, saved with the record and shown everywhere the name shows.
@MainActor @Suite struct FrameRenameStateTests {
    private func started(_ records: [SessionRecord], home: String = "/Users/owner") throws -> Harness {
        let harness = try Harness(home: home)
        try harness.store.save(AppState(canvas: records.map(\.id), sessions: records))
        harness.manager.start()
        return harness
    }

    @Test func aRenameSetsTheRecordsNameAndPublishesIt() throws {
        let id = SessionID()
        let harness = try started([record(id)])
        var heard = 0
        let observation = harness.manager.sessionsModel.observe { _ in heard += 1 }
        defer { observation.cancel() }
        harness.manager.renameFrame(id, to: "pricing work")
        #expect(harness.manager.record(for: id)?.name == "pricing work")
        #expect(harness.manager.sessionsModel[id]?.worktree == "pricing work")
        #expect(harness.manager.sessionsModel[id]?.spokenName.contains("pricing work") == true)
        #expect(heard == 1)
        #expect(harness.observer.sessionChanges.contains(id), "the strips refresh through the observer")
    }

    @Test func theNameIsTrimmedAndOneLine() throws {
        let id = SessionID()
        let harness = try started([record(id)])
        harness.manager.renameFrame(id, to: "  pricing\n work \n")
        #expect(harness.manager.record(for: id)?.name == "pricing work")
    }

    @Test func anEmptyNameRestoresTheWorktreesOwn() throws {
        let id = SessionID(), home = SessionID()
        let harness = try started([record(id, name: "pricing work"), record(home, worktree: "/Users/owner", name: "standup")])
        harness.manager.renameFrame(id, to: " \n ")
        #expect(harness.manager.record(for: id)?.name == "fix-ledger")
        harness.manager.renameFrame(home, to: "")
        #expect(harness.manager.record(for: home)?.name == "~", "a frame in the home folder goes back to the tilde")
    }

    @Test func anUnchangedNameWritesNothing() async throws {
        let id = SessionID()
        let harness = try started([record(id, name: "pricing work")])
        harness.manager.flushSave()
        var heard = 0
        let observation = harness.manager.sessionsModel.observe { _ in heard += 1 }
        defer { observation.cancel() }
        let changes = harness.observer.sessionChanges.count
        try FileManager.default.removeItem(at: harness.store.file)
        harness.manager.renameFrame(id, to: "pricing work")
        harness.manager.renameFrame(id, to: "  pricing work  ")
        #expect(heard == 0 && harness.observer.sessionChanges.count == changes)
        try await Task.sleep(for: .milliseconds(120))
        harness.manager.waitForSaves()
        #expect(!FileManager.default.fileExists(atPath: harness.store.file.path), "no save was scheduled")
    }

    @Test func restoringTheNameItAlreadyHasWritesNothing() async throws {
        let id = SessionID()
        let harness = try started([record(id)])
        harness.manager.flushSave()
        try FileManager.default.removeItem(at: harness.store.file)
        harness.manager.renameFrame(id, to: "")
        try await Task.sleep(for: .milliseconds(120))
        harness.manager.waitForSaves()
        #expect(!FileManager.default.fileExists(atPath: harness.store.file.path))
    }

    @Test func aFrameThatIsNotThereIsLeftAlone() throws {
        let id = SessionID()
        let harness = try started([record(id)])
        harness.observer.sessionChanges = []
        harness.manager.renameFrame(SessionID(), to: "pricing work")
        #expect(harness.manager.record(for: id)?.name == "fix-ledger")
        #expect(harness.observer.sessionChanges.isEmpty)
    }

    @Test func twoFramesMayShareAName() throws {
        let a = SessionID(), b = SessionID()
        let harness = try started([record(a), record(b)])
        harness.manager.renameFrame(a, to: "pricing work")
        harness.manager.renameFrame(b, to: "pricing work")
        #expect(harness.manager.sessionsModel[a]?.worktree == "pricing work" && harness.manager.sessionsModel[b]?.worktree == "pricing work")
        #expect(harness.manager.sessionsModel[a]?.number != harness.manager.sessionsModel[b]?.number)
    }

    @Test func aRenameSurvivesASaveAndALoad() throws {
        let id = SessionID()
        let first = try started([record(id)])
        first.manager.renameFrame(id, to: "pricing work")
        first.manager.flushSave()
        #expect(try first.store.load().state.sessions.first?.name == "pricing work")
        let second = try Harness(test: first.test, home: "/Users/owner")
        second.manager.start()
        #expect(second.manager.record(for: id)?.name == "pricing work")
        #expect(second.manager.sessionsModel[id]?.worktree == "pricing work")
    }

    @Test func aRenameDoesNotTouchTheCanvasOrTheOtherFrames() throws {
        let a = SessionID(), b = SessionID()
        let harness = try started([record(a), record(b)])
        let order = harness.manager.canvas.leaves
        let changes = harness.observer.canvasChanges
        harness.manager.renameFrame(b, to: "pricing work")
        #expect(harness.manager.canvas.leaves == order)
        #expect(harness.observer.canvasChanges == changes, "the canvas does not relayout")
        #expect(harness.manager.record(for: a)?.name == "fix-ledger")
    }
}
