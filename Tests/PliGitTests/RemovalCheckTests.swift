import Darwin
import Foundation
import os
import Testing
@testable import PliGit

@Suite struct FingerprintTests {
    /// SMB volumes report server file IDs as inodes, NTFS sets their top 16 bits, and FUSE file
    /// systems may return any 64-bit value. A trap here would take the app down mid removal check.
    @Test func anInodePastTheSignedRangeJoinsTheFingerprint() async {
        await #expect(processExitsWith: .success) {
            var low = stat()
            low.st_ino = 0x0000_0000_0000_1234
            var high = low
            high.st_ino = 0x8001_0000_0000_1234
            var first = Fingerprint()
            first.add(file: low)
            var second = Fingerprint()
            second.add(file: high)
            if first.value == second.value { exit(2) }
        }
    }
}

@Suite(.enabled(if: gitAvailable)) struct RemovalCheckTests {
    /// A repository with a remote and one pushed branch worktree.
    private func pushedBranch(_ fixture: GitFixture, name: String = "feature") async throws -> (repo: String, tree: String) {
        let repo = try await fixture.repository(remote: true)
        let tree = fixture.root + "/\(name) tree"
        try await fixture.run(["worktree", "add", "-q", "-b", name, tree], in: repo)
        try await fixture.commit("\(name).txt", in: tree)
        try await fixture.run(["push", "-q", "-u", "origin", name], in: tree)
        return (repo, tree)
    }

    @Test func aCleanPushedBranchIsClean() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let (repo, tree) = try await pushedBranch(fixture)

        let report = try await fixture.client.removalReport(forWorktreeAt: tree, inRepositoryAt: repo)
        #expect(report.isClean)
        #expect(report.blockers.isEmpty)
        #expect(report.risks.isEmpty)
        #expect(report.forceToken == nil)
        #expect(report.worktree.branch == "feature")
    }

    @Test func uncommittedAndUntrackedWorkIsCounted() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let (repo, tree) = try await pushedBranch(fixture)
        try fixture.write(tree + "/feature.txt", "edited\n")
        try fixture.write(tree + "/README.md", "staged\n")
        try await fixture.run(["add", "README.md"], in: tree)
        try fixture.write(tree + "/new folder é/one.txt")
        try fixture.write(tree + "/new folder é/two 🌊.txt")

        let report = try await fixture.client.removalReport(forWorktreeAt: tree, inRepositoryAt: repo)
        var expected = DirtyCounts()
        expected.changedPaths = 2
        expected.staged = 1
        expected.unstaged = 1
        expected.untracked = 2
        #expect(report.risks == [.uncommittedChanges(expected), .untrackedFiles(2)])
        #expect(report.blockers.isEmpty)
        #expect(report.forceToken != nil)
    }

    @Test func unpushedCommitsAndNoUpstream() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let repo = try await fixture.repository(remote: true)
        let tree = fixture.root + "/local"
        try await fixture.run(["worktree", "add", "-q", "-b", "local", tree], in: repo)
        try await fixture.commit("a.txt", in: tree)
        try await fixture.commit("b.txt", in: tree)

        let report = try await fixture.client.removalReport(forWorktreeAt: tree, inRepositoryAt: repo)
        #expect(report.risks == [.unpushedCommits(2), .noUpstream])
    }

    @Test func goneUpstream() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let (repo, tree) = try await pushedBranch(fixture, name: "merged")
        try await fixture.run(["push", "-q", "origin", "--delete", "merged"], in: repo)
        try await fixture.run(["fetch", "-q", "--prune"], in: repo)

        let report = try await fixture.client.removalReport(forWorktreeAt: tree, inRepositoryAt: repo)
        #expect(report.risks == [.unpushedCommits(1), .upstreamGone("origin/merged")])
    }

    @Test func stashesNamingTheBranchCountAndOthersDoNot() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let (repo, tree) = try await pushedBranch(fixture)
        try fixture.write(repo + "/README.md", "main work\n")
        try await fixture.run(["stash", "push", "-q", "-m", "on main"], in: repo)

        let before = try await fixture.client.removalReport(forWorktreeAt: tree, inRepositoryAt: repo)
        #expect(before.isClean)

        try fixture.write(tree + "/feature.txt", "feature work\n")
        try await fixture.run(["stash", "push", "-q"], in: tree)
        let after = try await fixture.client.removalReport(forWorktreeAt: tree, inRepositoryAt: repo)
        #expect(after.risks == [.stashes(1)])
    }

    @Test func detachedCommitsThatNothingElseHoldsAreOrphaned() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let repo = try await fixture.repository(remote: true)
        let review = fixture.root + "/review"
        try await fixture.run(["worktree", "add", "-q", "--detach", review], in: repo)

        let onMain = try await fixture.client.removalReport(forWorktreeAt: review, inRepositoryAt: repo)
        #expect(onMain.isClean)

        try await fixture.commit("r1.txt", in: review)
        try await fixture.commit("r2.txt", in: review)
        let orphaned = try await fixture.client.removalReport(forWorktreeAt: review, inRepositoryAt: repo)
        #expect(orphaned.risks == [.orphanedCommits(2)])

        let twin = fixture.root + "/twin"
        try await fixture.run(["worktree", "add", "-q", "--detach", twin, "HEAD"], in: review)
        let shared = try await fixture.client.removalReport(forWorktreeAt: review, inRepositoryAt: repo)
        #expect(shared.risks.isEmpty)
    }

    /// git refuses to remove a worktree that holds a submodule unless forced, and forcing deletes
    /// the repository git keeps for the submodule in that worktree's admin folder.
    @Test func aCheckedOutSubmoduleIsARiskEvenWhenEverythingElseIsClean() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let (repo, tree) = try await fixture.worktreeWithSubmodule()

        let report = try await fixture.client.removalReport(forWorktreeAt: tree, inRepositoryAt: repo)
        #expect(report.risks == [.submodules])
        #expect(report.forceToken != nil)

        try await fixture.run(["submodule", "deinit", "-q", "--all"], in: tree)
        let deinitialized = try await fixture.client.removalReport(forWorktreeAt: tree, inRepositoryAt: repo)
        #expect(deinitialized.risks == [.submodules], "the admin folder still holds the submodule's repository")
    }

    @Test func aSubmoduleThatWasNeverCheckedOutIsNoRisk() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let (repo, _) = try await fixture.worktreeWithSubmodule()
        let plain = fixture.root + "/plain"
        try await fixture.run(["worktree", "add", "-q", "-b", "other", plain], in: repo)
        try await fixture.run(["push", "-q", "-u", "origin", "other"], in: plain)

        let report = try await fixture.client.removalReport(forWorktreeAt: plain, inRepositoryAt: repo)
        #expect(report.isClean)
    }

    /// A status read of a worktree with a checked-out submodule runs a second git inside the submodule, which this
    /// process did not start itself, so a report taken while the sidebar reads took the app's own read for a session.
    @Test func theAppsOwnReadsNeverCountAsWork() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let (repo, tree) = try await fixture.worktreeWithSubmodule()
        let client = fixture.client
        let done = OSAllocatedUnfairLock(initialState: false)
        let reads = Task {
            for _ in 0..<100 { _ = try? await client.status(of: tree) }
            done.withLock { $0 = true }
        }
        var seen: [WorktreeProcess] = []
        while seen.isEmpty, !done.withLock({ $0 }) {
            seen = ProcessScan.working(inside: tree)
            await Task.yield()
        }
        let report = try await client.removalReport(forWorktreeAt: tree, inRepositoryAt: repo)
        reads.cancel()
        _ = await reads.result
        #expect(seen.isEmpty)
        #expect(report.blockers.isEmpty)
    }

    /// A repository cloned inside the worktree and added as a gitlink has no admin folder entry.
    @Test func anEmbeddedRepositoryGitlinkIsARisk() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let repo = try await fixture.repository(remote: true)
        let tree = fixture.root + "/embed"
        try await fixture.run(["worktree", "add", "-q", "-b", "embed", tree], in: repo)
        try await fixture.run(["init", "-q", "-b", "main", tree + "/vendor/tool"], in: tree)
        try await fixture.commit("tool.txt", in: tree + "/vendor/tool")
        try await fixture.run(["add", "vendor/tool"], in: tree)
        try await fixture.run(["commit", "-q", "-m", "embed"], in: tree)
        try await fixture.run(["push", "-q", "-u", "origin", "embed"], in: tree)

        let report = try await fixture.client.removalReport(forWorktreeAt: tree, inRepositoryAt: repo)
        #expect(report.risks == [.submodules])
    }

    /// The submodule check lists the whole index. Held at once under the read limit, a large enough repository
    /// could never remove a worktree, so the listing is counted as it streams. A small limit stands in for size.
    @Test func theIndexListingIsCountedAsItStreams() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let (repo, tree) = try await pushedBranch(fixture)
        for index in 0..<300 { try fixture.write(tree + "/src/file-\(index).txt") }
        try await fixture.run(["add", "-A"], in: tree)
        try await fixture.run(["commit", "-q", "-m", "many files"], in: tree)
        try await fixture.run(["push", "-q"], in: tree)
        let listing = try await fixture.run(["ls-files", "--stage", "-z"], in: tree)
        var client = fixture.client
        client.readOutputLimit = 4 << 10
        try #require(listing.utf8.count > client.readOutputLimit)

        let report = try await client.removalReport(forWorktreeAt: tree, inRepositoryAt: repo)
        #expect(report.isClean)
    }

    @Test func blockersCannotBeForced() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let (repo, tree) = try await pushedBranch(fixture)

        let main = try await fixture.client.removalReport(forWorktreeAt: repo, inRepositoryAt: repo)
        #expect(main.blockers.contains(.mainWorktree))
        #expect(main.forceToken == nil)

        let inner = tree + "/.claude/worktrees/inner"
        try await fixture.run(["worktree", "add", "-q", "-b", "inner", inner], in: repo)
        let nesting = try await fixture.client.removalReport(forWorktreeAt: tree, inRepositoryAt: repo)
        #expect(nesting.blockers == [.containsWorktrees([inner])])
        #expect(nesting.forceToken == nil)
    }

    /// SPEC 10.3 lists a locked worktree among the check's findings, and anything not clean asks for the name.
    @Test func aLockIsARiskTheUserConfirms() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let (repo, tree) = try await pushedBranch(fixture)
        try await fixture.run(["worktree", "lock", "--reason", "keep é", tree], in: repo)

        let locked = try await fixture.client.removalReport(forWorktreeAt: tree, inRepositoryAt: repo)
        #expect(locked.blockers.isEmpty)
        #expect(locked.risks == [.locked(reason: "keep é")])
        #expect(locked.forceToken != nil)

        try await fixture.run(["worktree", "unlock", tree], in: repo)
        let unlocked = try await fixture.client.removalReport(forWorktreeAt: tree, inRepositoryAt: repo)
        #expect(unlocked.isClean)
    }

    @Test func aMissingFolderIsReportedWithoutReadingStatus() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let repo = try await fixture.repository(remote: true)
        let gone = fixture.root + "/gone"
        try await fixture.run(["worktree", "add", "-q", "--detach", gone], in: repo)
        try await fixture.commit("lost.txt", in: gone)
        try FileManager.default.removeItem(atPath: gone)

        let report = try await fixture.client.removalReport(forWorktreeAt: gone, inRepositoryAt: repo)
        #expect(report.worktree.isPrunable)
        #expect(report.risks == [.orphanedCommits(1), .folderMissing])
    }

    @Test func anUnknownPathIsNotAWorktree() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let repo = try await fixture.repository()
        let error = await #expect(throws: GitError.self) {
            try await fixture.client.removalReport(forWorktreeAt: fixture.root + "/elsewhere", inRepositoryAt: repo)
        }
        #expect(error == .worktreeNotFound(fixture.root + "/elsewhere"))
    }

    @Test func theFingerprintTracksWhatTheUserWouldLose() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let (repo, tree) = try await pushedBranch(fixture)
        try fixture.write(tree + "/feature.txt", "first edit\n")
        try fixture.write(tree + "/scratch.txt", "untracked\n")

        let first = try await fixture.client.removalReport(forWorktreeAt: tree, inRepositoryAt: repo)
        let again = try await fixture.client.removalReport(forWorktreeAt: tree, inRepositoryAt: repo)
        #expect(first.fingerprint == again.fingerprint)
        #expect(first.forceToken == again.forceToken)

        try fixture.write(tree + "/feature.txt", "a longer second edit to the same file\n")
        let edited = try await fixture.client.removalReport(forWorktreeAt: tree, inRepositoryAt: repo)
        #expect(edited.risks == first.risks)
        #expect(edited.fingerprint != first.fingerprint)

        try fixture.write(tree + "/scratch.txt", "untracked and changed\n")
        let scratched = try await fixture.client.removalReport(forWorktreeAt: tree, inRepositoryAt: repo)
        #expect(scratched.fingerprint != edited.fingerprint)
    }

    @Test func trailingSlashesAndUnresolvedTempPathsStillMatch() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let (repo, tree) = try await pushedBranch(fixture)
        let report = try await fixture.client.removalReport(forWorktreeAt: tree + "/", inRepositoryAt: repo)
        #expect(report.worktree.path == tree)
        if tree.hasPrefix("/private/") {
            let unresolved = String(tree.dropFirst("/private".count))
            let viaSymlink = try await fixture.client.removalReport(forWorktreeAt: unresolved, inRepositoryAt: repo)
            #expect(viaSymlink.worktree.path == tree)
        }
    }
}
