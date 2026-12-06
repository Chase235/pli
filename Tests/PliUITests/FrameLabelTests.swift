import AppKit
import PliProtocol
import PliState
@testable import PliUI
import Testing

/// A frame's label strip and miniature read the name its owner gave alone, and "repository / worktree" while the name is
/// still the worktree's own (SPEC 8.5 and 11.1).
@MainActor @Suite struct FrameLabelTests {
    @Test func aNameTheWorktreeOwnsKeepsTheRepositoryBeforeIt() {
        #expect(FrameLabel.text(repository: "atlas", name: "fix-ledger", worktree: "/work/atlas/fix-ledger", home: "/Users/o") == "atlas / fix-ledger")
    }

    @Test func aGivenNameStandsAlone() {
        #expect(FrameLabel.text(repository: "atlas", name: "pricing work", worktree: "/work/atlas/fix-ledger", home: "/Users/o") == "pricing work")
    }

    @Test func aHomeFrameReadsTheNameItWasGiven() {
        #expect(FrameLabel.text(repository: "~", name: "pricing work", worktree: "/Users/o", home: "/Users/o") == "pricing work")
        #expect(FrameLabel.text(repository: "~", name: "~", worktree: "/Users/o", home: "/Users/o") == "~", "an unrenamed home frame is one name")
    }

    @Test func aRepositoryAndWorktreeOfOneNameShowOnce() {
        #expect(FrameLabel.text(repository: "atlas", name: "atlas", worktree: "/work/atlas", home: "/Users/o") == "atlas")
    }

    @Test func aWorktreeWithATrailingSlashStillOwnsItsName() {
        #expect(FrameLabel.text(repository: "atlas", name: "fix", worktree: "/work/atlas/fix/", home: "/Users/o") == "atlas / fix")
    }

    private func staged(_ leaves: Int = 1, size: CGSize = CGSize(width: 1800, height: 1131)) throws -> CanvasStage {
        try CanvasStage(leaves: leaves, size: size, record: { id, index in
            SessionRecord(
                id: id, kind: .shell, worktree: "/work/atlas/fix-\(index)", repository: "/work/atlas", name: "fix-\(index)", created: .now())
        })
    }

    @Test func aRenamedFramesStripShowsTheNameAlone() throws {
        let stage = try staged()
        defer { stage.close() }
        let id = stage.fakes[0].session
        #expect(stage.canvas.leafViews[id]?.strip.name == "atlas / fix-0")
        stage.manager.renameFrame(id, to: "pricing work")
        #expect(stage.canvas.leafViews[id]?.strip.name == "pricing work")
    }

    @Test func renamingBackToTheWorktreesNameReturnsThePair() throws {
        let stage = try staged()
        defer { stage.close() }
        let id = stage.fakes[0].session
        stage.manager.renameFrame(id, to: "pricing work")
        stage.manager.renameFrame(id, to: "fix-0")
        #expect(stage.canvas.leafViews[id]?.strip.name == "atlas / fix-0")
        stage.manager.renameFrame(id, to: "pricing work")
        stage.manager.renameFrame(id, to: "")
        #expect(stage.canvas.leafViews[id]?.strip.name == "atlas / fix-0", "an empty name restores the worktree's own")
    }

    @Test func aMiniatureSpeaksTheGivenNameAndTheWholeFrame() throws {
        let stage = try staged(10)
        defer { stage.close() }
        let named = try #require(stage.manager.canvas.leaves.first { id in stage.canvas.geometry?.placement(for: id)?.isMiniature == true })
        stage.manager.renameFrame(named, to: "pricing work")
        let view = try #require(stage.canvas.leafViews[named])
        #expect(view.strip.name == "pricing work")
        let summary = try #require(stage.manager.sessionsModel[named])
        #expect(view.miniatureLabel == "Frame \(summary.number), pricing work, atlas, \(summary.mark.stateWord)")
    }

    @Test func aHomeFrameRenamedReadsTheNameAlone() throws {
        let stage = try CanvasStage(leaves: 1, record: { id, _ in
            SessionRecord(id: id, kind: .shell, worktree: "/tmp", repository: "/tmp", name: "~", created: .now())
        })
        defer { stage.close() }
        let id = stage.fakes[0].session
        #expect(stage.canvas.leafViews[id]?.strip.name == "~")
        stage.manager.renameFrame(id, to: "pricing work")
        #expect(stage.canvas.leafViews[id]?.strip.name == "pricing work")
    }

    @Test func theCapturePathSetsStripNamesByTheSameRule() {
        let kept = CaptureLeaf.frame(repository: "atlas", worktree: "fix-ledger", mark: .filledDot, content: "")
        #expect(kept.name == "atlas / fix-ledger")
        let given = CaptureLeaf.frame(repository: "~", worktree: "~", name: "pricing work", mark: .filledDot, content: "")
        #expect(given.name == "pricing work")
        let back = CaptureLeaf.frame(repository: "atlas", worktree: "fix-ledger", name: "fix-ledger", mark: .filledDot, content: "")
        #expect(back.name == "atlas / fix-ledger")
    }
}
