import Darwin
import Foundation
import Testing
@testable import PliGit

let installedWt: String? = ["/opt/homebrew/bin/wt", "/usr/local/bin/wt"].first { FileCheck.isExecutableFile($0) }

private func exists(_ path: String) -> Bool { FileManager.default.fileExists(atPath: path) }

private let temporaryVolumeFoldsCase: Bool = {
    guard let directory = try? TemporaryDirectory() else { return false }
    defer { directory.remove() }
    return mkdir(directory.path + "/probe", 0o700) == 0 && FileCheck.isDirectory(directory.path + "/PROBE")
}()

private func waitForFile(_ path: String) async throws {
    for _ in 0..<500 where !exists(path) { try await Task.sleep(for: .milliseconds(10)) }
    try #require(exists(path), "\(path) never appeared")
}

/// Seconds of the newest write time among tracked files, and of the index.
private func racyClock(_ fixture: GitFixture, _ tree: String) async throws -> (newestFile: Int, index: Int) {
    let files = try await fixture.run(["ls-files", "-z"], in: tree).split(separator: "\0").map(String.init)
    var newest = 0
    for file in files {
        var info = stat()
        if lstat(tree + "/" + file, &info) == 0 { newest = max(newest, info.st_mtimespec.tv_sec) }
    }
    let indexPath = try await fixture.run(["rev-parse", "--path-format=absolute", "--git-path", "index"], in: tree)
        .trimmingCharacters(in: .newlines)
    var info = stat()
    stat(indexPath, &info)
    return (newest, info.st_mtimespec.tv_sec)
}

@Suite(.enabled(if: gitAvailable)) struct GitLifecycleTests {
    @Test func createsWithGitWhenWtIsMissingAndRepairsTheRacyIndex() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let repo = try await fixture.repository()
        for index in 0..<200 { try fixture.write(repo + "/src/file-\(index).txt") }
        try await fixture.run(["add", "-A"], in: repo)
        try await fixture.run(["commit", "-q", "-m", "many files"], in: repo)
        let repository = try await fixture.client.repository(containing: repo)

        let created = try await fixture.client.createWorktree(branch: "feature/é-1", base: "main", in: repository)
        #expect(created.tool == .git)
        #expect(created.path == fixture.root + "/repo.feature-é-1")
        #expect(created.branch == "feature/é-1")
        #expect(created.refreshError == nil)
        let listed = try await fixture.client.worktrees(of: repo)
        #expect(listed.contains { $0.path == created.path && $0.branch == "feature/é-1" })

        let clock = try await racyClock(fixture, created.path)
        #expect(clock.index > clock.newestFile)
    }

    /// A worktree inside the main one shows there as untracked unless the repository ignores it.
    @Test func theDefaultPathSitsBesideTheMainWorktreeAndLeavesItClean() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let repo = try await fixture.repository()
        let repository = try await fixture.client.repository(containing: repo)

        let created = try await fixture.client.createWorktree(branch: "agent-1", in: repository)
        #expect(created.path == fixture.root + "/repo.agent-1")
        #expect(try await fixture.client.status(of: repo).dirty.isClean)
    }

    /// A bare repository's record is its git directory, so a path inside it would put the
    /// worktree in the git directory and wake that stream on every edit.
    @Test func aBareRepositoryKeepsItsWorktreesOutsideTheGitDirectory() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let source = try await fixture.repository("source")
        let bare = fixture.root + "/repo.git"
        try await fixture.run(["clone", "-q", "--bare", source, bare], in: fixture.root)
        let repository = try await fixture.client.repository(containing: bare)

        let created = try await fixture.client.createWorktree(branch: "agent-4", in: repository)
        #expect(created.path == fixture.root + "/repo.git.agent-4")
        #expect(!PathText.contains(repository.commonDirectory, created.path))
        #expect(exists(created.path + "/README.md"))
    }

    @Test func anExplicitPathInsideTheGitDirectoryIsRefused() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let repo = try await fixture.repository()
        let repository = try await fixture.client.repository(containing: repo)
        let error = await #expect(throws: GitError.self) {
            try await fixture.client.createWorktree(branch: "inside", in: repository, path: repo + "/.git/inside")
        }
        guard case .invalidArgument = error else {
            Issue.record("expected invalidArgument, got \(String(describing: error))")
            return
        }
        #expect(try await fixture.client.worktrees(of: repo).count == 1)
    }

    /// macOS volumes fold case by default, so .Git is the git directory, and git takes the path as given.
    @Test(.enabled(if: temporaryVolumeFoldsCase), arguments: ["/.Git/inside", "/.GIT/refs/heads/wt"])
    func aPathIntoTheGitDirectoryInAnotherCaseIsRefused(spelling: String) async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let repo = try await fixture.repository()
        let repository = try await fixture.client.repository(containing: repo)
        let error = await #expect(throws: GitError.self) {
            try await fixture.client.createWorktree(branch: "inside", in: repository, path: repo + spelling)
        }
        guard case .invalidArgument = error else {
            Issue.record("expected invalidArgument, got \(String(describing: error))")
            return
        }
        #expect(try await fixture.client.worktrees(of: repo).count == 1)
    }

    @Test func aPathIntoTheGitDirectoryThroughALinkIsRefused() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let repo = try await fixture.repository()
        #expect(symlink(repo + "/.git", fixture.root + "/link") == 0)
        let repository = try await fixture.client.repository(containing: repo)
        for path in [fixture.root + "/link/inside", fixture.root + "/missing/../link/inside"] {
            let error = await #expect(throws: GitError.self) { try await fixture.client.createWorktree(branch: "inside", in: repository, path: path) }
            guard case .invalidArgument = error else {
                Issue.record("expected invalidArgument for \(path), got \(String(describing: error))")
                return
            }
        }
        #expect(try await fixture.client.worktrees(of: repo).count == 1)
    }

    /// wt starts a new branch from the default branch, while `git worktree add` alone starts it
    /// from whatever the main worktree has checked out.
    @Test func aNilBaseStartsFromTheDefaultBranchAsWtDoes() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let repo = try await fixture.repository()
        let mainHead = try await fixture.run(["rev-parse", "main"], in: repo)
        try await fixture.run(["switch", "-q", "-c", "experiment"], in: repo)
        try await fixture.commit("experiment.txt", in: repo)
        let repository = try await fixture.client.repository(containing: repo)

        let created = try await fixture.client.createWorktree(branch: "fresh", in: repository)
        #expect(created.base == "main")
        #expect(try await fixture.run(["rev-parse", "HEAD"], in: created.path) == mainHead)
    }

    @Test func originsHeadNamesTheDefaultBranch() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let repo = try await fixture.repository(remote: true)
        try await fixture.run(["switch", "-q", "-c", "develop"], in: repo)
        try await fixture.commit("develop.txt", in: repo)
        try await fixture.run(["push", "-q", "origin", "develop"], in: repo)
        try await fixture.run(["switch", "-q", "main"], in: repo)
        try await fixture.run(["remote", "set-head", "origin", "develop"], in: repo)
        let developHead = try await fixture.run(["rev-parse", "develop"], in: repo)
        let repository = try await fixture.client.repository(containing: repo)

        let created = try await fixture.client.createWorktree(branch: "fresh", in: repository)
        #expect(created.base == "develop")
        #expect(try await fixture.run(["rev-parse", "HEAD"], in: created.path) == developHead)

        try await fixture.run(["branch", "-q", "-m", "develop", "dev-local"], in: repo)
        let remoteOnly = try await fixture.client.createWorktree(branch: "fresh-2", in: repository)
        #expect(remoteOnly.base == "origin/develop")
    }

    @Test(arguments: [
        (["solo"], nil, "solo"),
        (["alpha", "beta"], "alpha", "alpha"),
        (["alpha", "beta", "trunk"], nil, "trunk"),
        (["alpha", "beta"], nil, nil),
    ] as [([String], String?, String?)])
    func localBranchesNameTheDefaultWithoutARemote(branches: [String], configured: String?, expected: String?) async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let repo = try await fixture.repository()
        try await fixture.run(["branch", "-q", "-m", "main", branches[0]], in: repo)
        for name in branches.dropFirst() { try await fixture.run(["branch", "-q", name], in: repo) }
        if let configured { try await fixture.run(["config", "init.defaultBranch", configured], in: repo) }
        try await fixture.run(["switch", "-q", branches[branches.count - 1]], in: repo)
        let repository = try await fixture.client.repository(containing: repo)

        let created = try await fixture.client.createWorktree(branch: "fresh", in: repository)
        #expect(created.base == expected)
    }

    /// wt leaves a branch made from a differently named remote branch without an upstream, where git alone would track it.
    @Test func aRemoteBaseLeavesTheNewBranchWithoutAnUpstream() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let repo = try await fixture.repository(remote: true)
        let repository = try await fixture.client.repository(containing: repo)

        let created = try await fixture.client.createWorktree(branch: "agent-5", base: "origin/main", in: repository)
        #expect(created.base == "origin/main")
        #expect(try await fixture.client.status(of: created.path).upstream == nil)
    }

    /// A worktree for release from origin/release would otherwise show no counts and need its name typed to go.
    @Test func aSameNamedRemoteBaseIsTrackedAsWtTracksIt() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let repo = try await fixture.repository(remote: true)
        try await fixture.run(["push", "-q", "origin", "main:release"], in: repo)
        try await fixture.run(["fetch", "-q"], in: repo)
        let repository = try await fixture.client.repository(containing: repo)

        let created = try await fixture.client.createWorktree(branch: "release", base: "origin/release", in: repository)
        #expect(try await fixture.client.status(of: created.path).upstream?.name == "origin/release")
        #expect(try await fixture.client.removalReport(forWorktreeAt: created.path, inRepositoryAt: repo).isClean)
    }

    @Test func createUsesAnExplicitPath() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let repo = try await fixture.repository()
        let repository = try await fixture.client.repository(containing: repo)
        let target = fixture.root + "/elsewhere with space"
        let created = try await fixture.client.createWorktree(branch: "side", in: repository, path: target)
        #expect(created.path == target)
        #expect(exists(target + "/README.md"))
    }

    @Test(arguments: ["", "-x", "--detach", "has space", "a..b", "@{-1}", "tab\tname", "end.lock", "x:y"])
    func createRefusesBranchNamesThatAreNotPlain(name: String) async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let repo = try await fixture.repository()
        let repository = try await fixture.client.repository(containing: repo)
        let error = await #expect(throws: GitError.self) { try await fixture.client.createWorktree(branch: name, in: repository) }
        guard case .invalidArgument = error else {
            Issue.record("expected invalidArgument, got \(String(describing: error))")
            return
        }
        #expect(try await fixture.client.worktrees(of: repo).count == 1)
    }

    @Test func createFailsWhenTheBranchExists() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let repo = try await fixture.repository()
        try await fixture.run(["branch", "taken"], in: repo)
        try await fixture.run(["worktree", "add", "-q", "-b", "busy", fixture.root + "/busy"], in: repo)
        let repository = try await fixture.client.repository(containing: repo)
        for name in ["taken", "busy"] {
            let error = await #expect(throws: GitError.self) { try await fixture.client.createWorktree(branch: name, in: repository) }
            guard case .commandFailed = error else {
                Issue.record("expected commandFailed for \(name), got \(String(describing: error))")
                return
            }
        }
    }

    /// git runs post-checkout after the checkout and exits with its status.
    @Test func aFailingCheckoutHookLeavesAWorktreeTheErrorCarries() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let repo = try await fixture.repository()
        let hook = repo + "/.git/hooks/post-checkout"
        try fixture.write(hook, "#!/bin/sh\necho 'hook failed' >&2\nexit 5\n")
        chmod(hook, 0o755)
        let repository = try await fixture.client.repository(containing: repo)

        let error = await #expect(throws: GitError.self) { try await fixture.client.createWorktree(branch: "hooked", in: repository) }
        guard case .partiallyCreated(let created, let cause) = error, case .commandFailed(let failure) = cause else {
            Issue.record("expected partiallyCreated from commandFailed, got \(String(describing: error))")
            return
        }
        #expect(failure.status == .exited(5))
        #expect(created.branch == "hooked")
        #expect(created.tool == .git)
        #expect(created.refreshError == nil)
        #expect(exists(created.path + "/README.md"))
        #expect(try await fixture.client.worktrees(of: repo).contains { $0.path == created.path && $0.branch == "hooked" })
    }

    @Test func aCancelledCreateWithoutWtThatLeftAWorktreeSaysSo() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let repo = try await fixture.repository()
        let marker = fixture.root + "/hook-started"
        let hook = repo + "/.git/hooks/post-checkout"
        try fixture.write(hook, "#!/bin/sh\n: > '\(marker)'\nexec sleep 30\n")
        chmod(hook, 0o755)
        let repository = try await fixture.client.repository(containing: repo)

        let create = Task { try await fixture.client.createWorktree(branch: "hooked", in: repository) }
        try await waitForFile(marker)
        create.cancel()
        guard case .failure(let failure) = await create.result, case .partiallyCreated(let created, let cause)? = failure as? GitError else {
            Issue.record("expected partiallyCreated, got \(String(describing: await create.result))")
            return
        }
        #expect(cause == .run(.cancelled))
        #expect(created.path == fixture.root + "/repo.hooked")
        #expect(try await fixture.client.worktrees(of: repo).contains { $0.path == created.path && $0.branch == "hooked" })
    }

    @Test func removesACleanWorktreeWithoutConfirmation() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let repo = try await fixture.repository(remote: true)
        let tree = fixture.root + "/clean"
        try await fixture.run(["worktree", "add", "-q", "-b", "clean", tree], in: repo)
        try await fixture.run(["push", "-q", "-u", "origin", "clean"], in: tree)

        let removed = try await fixture.client.removeWorktree(at: tree, inRepositoryAt: repo)
        #expect(!exists(tree))
        #expect(removed.forced == false)
        #expect(removed.tool == .git)
        #expect(removed.branchOutcome == .kept)
        #expect(try await fixture.run(["branch", "--list", "clean"], in: repo).contains("clean"))
    }

    @Test func dirtyWorktreesNeedTheTokenFromTheReportTheUserSaw() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let repo = try await fixture.repository(remote: true)
        let tree = fixture.root + "/dirty é"
        try await fixture.run(["worktree", "add", "-q", "-b", "dirty", tree], in: repo)
        try await fixture.run(["push", "-q", "-u", "origin", "dirty"], in: tree)
        try fixture.write(tree + "/notes.txt", "agent output\n")

        let refused = await #expect(throws: GitError.self) { try await fixture.client.removeWorktree(at: tree, inRepositoryAt: repo) }
        guard case .removalNeedsConfirmation(let report) = refused, let token = report.forceToken else {
            Issue.record("expected removalNeedsConfirmation, got \(String(describing: refused))")
            return
        }
        #expect(report.risks == [.untrackedFiles(1)])
        #expect(exists(tree + "/notes.txt"))

        try fixture.write(tree + "/notes.txt", "the agent kept writing while the prompt was up\n")
        let stale = await #expect(throws: GitError.self) {
            try await fixture.client.removeWorktree(at: tree, inRepositoryAt: repo, force: token)
        }
        guard case .removalChanged(let fresh) = stale, let freshToken = fresh.forceToken else {
            Issue.record("expected removalChanged, got \(String(describing: stale))")
            return
        }
        #expect(exists(tree + "/notes.txt"))

        let removed = try await fixture.client.removeWorktree(at: tree, inRepositoryAt: repo, force: freshToken)
        #expect(removed.forced)
        #expect(!exists(tree))
    }

    /// git refuses `worktree remove` for any worktree with a checked-out submodule unless forced.
    @Test func aCleanWorktreeWithASubmoduleRemovesWithItsToken() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let (repo, tree) = try await fixture.worktreeWithSubmodule()

        let refused = await #expect(throws: GitError.self) { try await fixture.client.removeWorktree(at: tree, inRepositoryAt: repo) }
        guard case .removalNeedsConfirmation(let report) = refused, let token = report.forceToken else {
            Issue.record("expected removalNeedsConfirmation, got \(String(describing: refused))")
            return
        }
        #expect(report.risks == [.submodules])
        #expect(exists(tree + "/lib/README.md"))

        let removed = try await fixture.client.removeWorktree(at: tree, inRepositoryAt: repo, force: token)
        #expect(removed.forced)
        #expect(!exists(tree))
        #expect(try await fixture.run(["branch", "--list", "feature"], in: repo).contains("feature"))
    }

    @Test func blockedWorktreesCannotBeRemoved() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let repo = try await fixture.repository(remote: true)
        let tree = fixture.root + "/outer"
        try await fixture.run(["worktree", "add", "-q", "-b", "outer", tree], in: repo)
        try await fixture.run(["push", "-q", "-u", "origin", "outer"], in: tree)
        let inner = tree + "/.claude/worktrees/inner"
        try await fixture.run(["worktree", "add", "-q", "-b", "inner", inner], in: repo)

        let nesting = await #expect(throws: GitError.self) { try await fixture.client.removeWorktree(at: tree, inRepositoryAt: repo) }
        guard case .removalBlocked(let report) = nesting else {
            Issue.record("expected removalBlocked, got \(String(describing: nesting))")
            return
        }
        #expect(report.blockers == [.containsWorktrees([inner])])
        #expect(exists(inner))

        let main = await #expect(throws: GitError.self) { try await fixture.client.removeWorktree(at: repo, inRepositoryAt: repo) }
        guard case .removalBlocked = main else {
            Issue.record("expected removalBlocked, got \(String(describing: main))")
            return
        }
        #expect(exists(repo + "/README.md"))
    }

    /// SPEC 10.3 lists a lock among what the check finds and asks for the name typed out for anything not clean.
    /// git removes a locked worktree only when forced twice.
    @Test func aLockedWorktreeRemovesOnceItsNameIsTypedOut() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let repo = try await fixture.repository(remote: true)
        let tree = fixture.root + "/locked"
        try await fixture.run(["worktree", "add", "-q", "-b", "locked", tree], in: repo)
        try await fixture.run(["push", "-q", "-u", "origin", "locked"], in: tree)
        try await fixture.run(["worktree", "lock", "--reason", "on a drive", tree], in: repo)

        let refused = await #expect(throws: GitError.self) { try await fixture.client.removeWorktree(at: tree, inRepositoryAt: repo) }
        guard case .removalNeedsConfirmation(let report) = refused, let token = report.forceToken else {
            Issue.record("expected removalNeedsConfirmation, got \(String(describing: refused))")
            return
        }
        #expect(report.blockers.isEmpty)
        #expect(report.risks == [.locked(reason: "on a drive")])
        #expect(exists(tree))

        let removed = try await fixture.client.removeWorktree(at: tree, inRepositoryAt: repo, force: token)
        #expect(removed.forced)
        #expect(!exists(tree))
        #expect(try await fixture.client.worktrees(of: repo).count == 1)
    }

    /// What an agent writes between the check's status read and the removal would go unseen, so a worktree with
    /// a process working in it stays until that process ends. A shell's job shows under the shell's name until it
    /// execs, so the scan waits for the agent's own name, and the stand-in holds that window open.
    @Test func aWorktreeSomethingStillWorksInIsNotRemoved() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let repo = try await fixture.repository(remote: true)
        let tree = fixture.root + "/busy"
        try await fixture.run(["worktree", "add", "-q", "-b", "busy", tree], in: repo)
        try await fixture.run(["push", "-q", "-u", "origin", "busy"], in: tree)
        try fixture.write(tree + "/notes.txt", "agent output\n")
        let token = try #require(try await fixture.client.removalReport(forWorktreeAt: tree, inRepositoryAt: repo).forceToken)

        // A session's agent works in a process group its own shell leads, never one this process's child leads, so
        // the stand-in's job runs under job control, and the trap ends it with the session.
        let session = Task {
            try await Runner().run(Command(
                "/bin/sh", ["-c", "set -m; trap 'kill $! 2>/dev/null; exit' TERM; (sleep 0.2; exec sleep 30) & wait"],
                workingDirectory: tree, timeout: .seconds(30)
            ))
        }
        defer { session.cancel() }
        var working: [WorktreeProcess] = []
        for _ in 0..<200 where working.map(\.name) != ["sleep"] {
            working = ProcessScan.working(inside: tree)
            if working.map(\.name) != ["sleep"] { try await Task.sleep(for: .milliseconds(20)) }
        }
        #expect(working.map(\.name) == ["sleep"])

        let refused = await #expect(throws: GitError.self) {
            try await fixture.client.removeWorktree(at: tree, inRepositoryAt: repo, force: token)
        }
        guard case .removalBlocked(let report) = refused else {
            Issue.record("expected removalBlocked, got \(String(describing: refused))")
            return
        }
        #expect(report.blockers == [.inUse(working)])
        #expect(report.forceToken == nil)
        #expect(exists(tree + "/notes.txt"))

        session.cancel()
        _ = await session.result
        let removed = try await fixture.client.removeWorktree(at: tree, inRepositoryAt: repo, force: token)
        #expect(removed.forced)
        #expect(!exists(tree))
    }

    /// The unmerged branch is pushed, so `git branch -d` alone would delete it.
    @Test func deletesTheBranchOnlyWhenMergedAndAsked() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let repo = try await fixture.repository(remote: true)
        let merged = fixture.root + "/merged"
        try await fixture.run(["worktree", "add", "-q", "-b", "merged", merged], in: repo)
        try await fixture.run(["push", "-q", "-u", "origin", "merged"], in: merged)
        let unmerged = fixture.root + "/unmerged"
        try await fixture.run(["worktree", "add", "-q", "-b", "unmerged", unmerged], in: repo)
        try await fixture.commit("u.txt", in: unmerged)
        try await fixture.run(["push", "-q", "-u", "origin", "unmerged"], in: unmerged)

        let first = try await fixture.client.removeWorktree(at: merged, inRepositoryAt: repo, deleteBranch: .ifMerged)
        #expect(first.branchOutcome == .deleted)
        #expect(try await fixture.run(["branch", "--list", "merged"], in: repo).isEmpty)

        let second = try await fixture.client.removeWorktree(at: unmerged, inRepositoryAt: repo, deleteBranch: .ifMerged)
        guard case .retained = second.branchOutcome else {
            Issue.record("expected the unmerged branch to stay, got \(second.branchOutcome)")
            return
        }
        #expect(!exists(unmerged))
        #expect(try await fixture.run(["branch", "--list", "unmerged"], in: repo).contains("unmerged"))
    }

    @Test func prunesAWorktreeWhoseFolderIsGone() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let repo = try await fixture.repository()
        let gone = fixture.root + "/gone"
        try await fixture.run(["worktree", "add", "-q", "--detach", gone], in: repo)
        try FileManager.default.removeItem(atPath: gone)

        let refused = await #expect(throws: GitError.self) { try await fixture.client.removeWorktree(at: gone, inRepositoryAt: repo) }
        guard case .removalNeedsConfirmation(let report) = refused, let token = report.forceToken else {
            Issue.record("expected removalNeedsConfirmation, got \(String(describing: refused))")
            return
        }
        #expect(report.risks == [.folderMissing])
        _ = try await fixture.client.removeWorktree(at: gone, inRepositoryAt: repo, force: token)
        #expect(try await fixture.client.worktrees(of: repo).count == 1)
    }
}

@Suite(.enabled(if: gitAvailable)) struct WtLifecycleTests {
    /// A stand-in wt that logs its argv and selected environment, prints hook noise, then JSON.
    private func fakeWt(_ fixture: GitFixture, script: String) throws -> (path: String, log: String) {
        let log = fixture.root + "/wt-log"
        let path = fixture.root + "/bin/wt"
        try fixture.write(path, """
        #!/bin/sh
        printf '%s\\n' "$@" > '\(log)'
        printf 'PATH=%s LOCKS=%s PROMPT=%s\\n' "$PATH" "${GIT_OPTIONAL_LOCKS-unset}" "$GIT_TERMINAL_PROMPT" >> '\(log)'
        \(script)
        """)
        chmod(path, 0o755)
        return (path, log)
    }

    @Test func createRunsWtSwitchAndParsesItsJSON() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let repo = try await fixture.repository()
        let target = repo + "/.claude/worktrees/feat"
        let (wt, log) = try fakeWt(fixture, script: """
        '\(fixture.git)' -C '\(repo)' worktree add -q -b feat '\(target)' main || exit 1
        echo 'hook chatter on stdout'
        printf '{"action":"created","branch":"feat","path":"%s","created_branch":true,"base_branch":"main"}\\n' '\(target)'
        """)
        let client = GitClient(git: fixture.git, wt: wt, environment: fixture.environment)
        let repository = try await client.repository(containing: repo)

        let created = try await client.createWorktree(branch: "feat", base: "main", in: repository)
        #expect(created.tool == .wt)
        #expect(created.path == target)
        #expect(created.base == "main")
        #expect(created.refreshError == nil)

        let lines = try String(contentsOfFile: log, encoding: .utf8).split(separator: "\n").map(String.init)
        #expect(Array(lines.dropLast()) == ["-C", repo, "switch", "--create", "feat", "--base", "main", "--no-cd", "--format=json"])
        #expect(lines.last == "PATH=/usr/bin:/bin:/usr/sbin:/sbin LOCKS=unset PROMPT=0")
    }

    @Test func approvalPromptsSurfaceAsTheirOwnError() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let repo = try await fixture.repository()
        let (wt, _) = try fakeWt(fixture, script: """
        echo '✗ Cannot prompt for approval in non-interactive environment' >&2
        exit 1
        """)
        let client = GitClient(git: fixture.git, wt: wt, environment: fixture.environment)
        let repository = try await client.repository(containing: repo)
        let error = await #expect(throws: GitError.self) { try await client.createWorktree(branch: "needs-yes", in: repository) }
        guard case .approvalRequired = error else {
            Issue.record("expected approvalRequired, got \(String(describing: error))")
            return
        }
    }

    /// wt creates the worktree, then runs pre-start hooks; a failing hook exits with its status and prints no JSON.
    @Test func aHookThatFailsAfterCreationLeavesAWorktreeTheErrorCarries() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let repo = try await fixture.repository()
        let target = fixture.root + "/repo.agent-3"
        let (wt, _) = try fakeWt(fixture, script: """
        '\(fixture.git)' -C '\(repo)' worktree add -q -b agent-3 '\(target)' main || exit 1
        echo '✗ pre-start user hook failed (exit code 3)' >&2
        exit 3
        """)
        let client = GitClient(git: fixture.git, wt: wt, environment: fixture.environment)
        let repository = try await client.repository(containing: repo)

        let error = await #expect(throws: GitError.self) { try await client.createWorktree(branch: "agent-3", in: repository) }
        guard case .partiallyCreated(let created, let cause) = error, case .commandFailed(let failure) = cause else {
            Issue.record("expected partiallyCreated from commandFailed, got \(String(describing: error))")
            return
        }
        #expect(failure.status == .exited(3))
        #expect(created.path == target)
        #expect(created.branch == "agent-3")
        #expect(created.tool == .wt)
        let clock = try await racyClock(fixture, created.path)
        #expect(clock.index > clock.newestFile)
    }

    /// A cancel can land while wt runs a slow hook after making the worktree, as an npm install does.
    @Test func aCancelledCreateThatLeftAWorktreeSaysSo() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let repo = try await fixture.repository()
        let target = fixture.root + "/repo.agent-6"
        let marker = fixture.root + "/hook-started"
        let (wt, _) = try fakeWt(fixture, script: """
        '\(fixture.git)' -C '\(repo)' worktree add -q -b agent-6 '\(target)' main || exit 1
        : > '\(marker)'
        exec sleep 30
        """)
        let client = GitClient(git: fixture.git, wt: wt, environment: fixture.environment)
        let repository = try await client.repository(containing: repo)

        let create = Task { try await client.createWorktree(branch: "agent-6", in: repository) }
        try await waitForFile(marker)
        create.cancel()
        guard case .failure(let failure) = await create.result, case .partiallyCreated(let created, let cause)? = failure as? GitError else {
            Issue.record("expected partiallyCreated, got \(String(describing: await create.result))")
            return
        }
        #expect(cause == .run(.cancelled))
        #expect(created.path == target)
        #expect(created.tool == .wt)
        #expect(created.refreshError == .run(.cancelled))
    }

    @Test func aFailureThatCreatedNothingKeepsItsOwnError() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let repo = try await fixture.repository()
        try await fixture.run(["worktree", "add", "-q", "-b", "busy", fixture.root + "/busy"], in: repo)
        let (wt, _) = try fakeWt(fixture, script: """
        echo '✗ Branch busy already exists' >&2
        exit 1
        """)
        let client = GitClient(git: fixture.git, wt: wt, environment: fixture.environment)
        let repository = try await client.repository(containing: repo)
        let error = await #expect(throws: GitError.self) { try await client.createWorktree(branch: "busy", in: repository) }
        guard case .commandFailed = error else {
            Issue.record("expected commandFailed, got \(String(describing: error))")
            return
        }
    }

    @Test(.enabled(if: installedWt != nil)) func realWtAlsoStartsANilBaseFromTheDefaultBranch() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let wt = try #require(installedWt)
        let repo = try await fixture.repository()
        let mainHead = try await fixture.run(["rev-parse", "main"], in: repo)
        try await fixture.run(["switch", "-q", "-c", "experiment"], in: repo)
        try await fixture.commit("experiment.txt", in: repo)
        let config = fixture.root + "/wt.toml"
        try fixture.write(config, "")
        var environment = fixture.environment
        environment["WORKTRUNK_CONFIG_PATH"] = config
        let client = GitClient(git: fixture.git, wt: wt, environment: environment)
        let repository = try await client.repository(containing: repo)

        let created = try await client.createWorktree(branch: "fresh", in: repository)
        #expect(created.base == "main")
        #expect(try await fixture.run(["rev-parse", "HEAD"], in: created.path) == mainHead)
    }

    @Test(.enabled(if: installedWt != nil)) func realWtTracksOnlyASameNamedRemoteBase() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let wt = try #require(installedWt)
        let repo = try await fixture.repository(remote: true)
        try await fixture.run(["push", "-q", "origin", "main:release"], in: repo)
        try await fixture.run(["fetch", "-q"], in: repo)
        let config = fixture.root + "/wt.toml"
        try fixture.write(config, "")
        var environment = fixture.environment
        environment["WORKTRUNK_CONFIG_PATH"] = config
        let client = GitClient(git: fixture.git, wt: wt, environment: environment)
        let repository = try await client.repository(containing: repo)

        let same = try await client.createWorktree(branch: "release", base: "origin/release", in: repository)
        let other = try await client.createWorktree(branch: "other", base: "origin/release", in: repository)
        #expect(try await client.status(of: same.path).upstream?.name == "origin/release")
        #expect(try await client.status(of: other.path).upstream == nil)
    }

    @Test(.enabled(if: installedWt != nil)) func realWtHookFailureLeavesAWorktreeTheErrorCarries() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let wt = try #require(installedWt)
        let repo = try await fixture.repository()
        let config = fixture.root + "/wt.toml"
        try fixture.write(config, "pre-start = \"echo installing; exit 3\"\n")
        var environment = fixture.environment
        environment["WORKTRUNK_CONFIG_PATH"] = config
        let client = GitClient(git: fixture.git, wt: wt, environment: environment)
        let repository = try await client.repository(containing: repo)

        let error = await #expect(throws: GitError.self) { try await client.createWorktree(branch: "agent-3", in: repository) }
        guard case .partiallyCreated(let created, _) = error else {
            Issue.record("expected partiallyCreated, got \(String(describing: error))")
            return
        }
        #expect(created.path == fixture.root + "/repo.agent-3")
        #expect(exists(created.path + "/README.md"))
    }

    @Test(arguments: ["", "not json at all", "{\"action\":\"created\",\"path\":\"relative\"}"])
    func unreadableSwitchOutputIsAParseError(output: String) async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let repo = try await fixture.repository()
        let (wt, _) = try fakeWt(fixture, script: "printf '%s' '\(output)'")
        let client = GitClient(git: fixture.git, wt: wt, environment: fixture.environment)
        let repository = try await client.repository(containing: repo)
        let error = await #expect(throws: GitError.self) { try await client.createWorktree(branch: "x", in: repository) }
        guard case .parse = error else {
            Issue.record("expected parse, got \(String(describing: error))")
            return
        }
    }

    @Test func removeRunsWtRemoveAndForcesOnlyWithAToken() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let repo = try await fixture.repository(remote: true)
        let tree = fixture.root + "/tree"
        try await fixture.run(["worktree", "add", "-q", "-b", "topic", tree], in: repo)
        try await fixture.run(["push", "-q", "-u", "origin", "topic"], in: tree)
        let (wt, log) = try fakeWt(fixture, script: """
        printf '[\\n  {"kind":"worktree","branch":"topic","path":"%s","branch_outcome":"not_attempted","branch_checked_out_at":null}\\n]\\n' '\(tree)'
        """)
        let client = GitClient(git: fixture.git, wt: wt, environment: fixture.environment)

        let clean = try await client.removeWorktree(at: tree, inRepositoryAt: repo)
        #expect(clean.tool == .wt)
        #expect(clean.branchOutcome == .kept)
        var lines = try String(contentsOfFile: log, encoding: .utf8).split(separator: "\n").map(String.init)
        #expect(Array(lines.dropLast()) == ["-C", repo, "remove", "--foreground", "--format=json", "--no-delete-branch", tree])

        try fixture.write(tree + "/dirty.txt")
        let report = try await client.removalReport(forWorktreeAt: tree, inRepositoryAt: repo)
        let token = try #require(report.forceToken)
        let forced = try await client.removeWorktree(at: tree, inRepositoryAt: repo, force: token, deleteBranch: .ifMerged)
        #expect(forced.forced)
        lines = try String(contentsOfFile: log, encoding: .utf8).split(separator: "\n").map(String.init)
        #expect(Array(lines.dropLast()) == ["-C", repo, "remove", "--foreground", "--format=json", "--force", tree])
    }

    /// wt refuses any stale worktree, even with --force, so git removes the record instead.
    @Test func aWorktreeWhoseFolderIsGoneIsRemovedThroughGitEvenWithWt() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let repo = try await fixture.repository()
        let gone = fixture.root + "/gone"
        try await fixture.run(["worktree", "add", "-q", "-b", "gone", gone], in: repo)
        try FileManager.default.removeItem(atPath: gone)
        let (wt, log) = try fakeWt(fixture, script: """
        echo '✗ Worktree for gone is stale; its directory or .git is gone' >&2
        exit 1
        """)
        let client = GitClient(git: fixture.git, wt: wt, environment: fixture.environment)

        let report = try await client.removalReport(forWorktreeAt: gone, inRepositoryAt: repo)
        #expect(report.risks == [.folderMissing])
        let token = try #require(report.forceToken)
        let removed = try await client.removeWorktree(at: gone, inRepositoryAt: repo, force: token, deleteBranch: .ifMerged)
        #expect(removed.tool == .git)
        #expect(removed.forced)
        #expect(removed.branchOutcome == .deleted)
        #expect(!exists(log))
        #expect(try await client.worktrees(of: repo).count == 1)
    }

    @Test(.enabled(if: installedWt != nil)) func realWtSetupRemovesAWorktreeWhoseFolderIsGone() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let wt = try #require(installedWt)
        let repo = try await fixture.repository(remote: true)
        let gone = fixture.root + "/gone"
        try await fixture.run(["worktree", "add", "-q", "--detach", gone], in: repo)
        try FileManager.default.removeItem(atPath: gone)
        let config = fixture.root + "/wt.toml"
        try fixture.write(config, "")
        var environment = fixture.environment
        environment["WORKTRUNK_CONFIG_PATH"] = config
        let client = GitClient(git: fixture.git, wt: wt, environment: environment)

        let report = try await client.removalReport(forWorktreeAt: gone, inRepositoryAt: repo)
        let token = try #require(report.forceToken)
        let removed = try await client.removeWorktree(at: gone, inRepositoryAt: repo, force: token)
        #expect(removed.branchOutcome == .noBranch)
        #expect(try await client.worktrees(of: repo).count == 1)
    }

    /// wt refuses a locked worktree even with --force.
    @Test(.enabled(if: installedWt != nil)) func realWtRemovesALockedWorktreeOnceItsNameIsTypedOut() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let wt = try #require(installedWt)
        let repo = try await fixture.repository(remote: true)
        let tree = fixture.root + "/locked"
        try await fixture.run(["worktree", "add", "-q", "-b", "locked", tree], in: repo)
        try await fixture.run(["push", "-q", "-u", "origin", "locked"], in: tree)
        try await fixture.run(["worktree", "lock", tree], in: repo)
        let config = fixture.root + "/wt.toml"
        try fixture.write(config, "")
        var environment = fixture.environment
        environment["WORKTRUNK_CONFIG_PATH"] = config
        let client = GitClient(git: fixture.git, wt: wt, environment: environment)

        let report = try await client.removalReport(forWorktreeAt: tree, inRepositoryAt: repo)
        let token = try #require(report.forceToken)
        let removed = try await client.removeWorktree(at: tree, inRepositoryAt: repo, force: token)
        #expect(removed.tool == .wt)
        #expect(!exists(tree))
    }

    @Test func aFailedWtRemovalPutsTheLockBack() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let repo = try await fixture.repository(remote: true)
        let tree = fixture.root + "/locked"
        try await fixture.run(["worktree", "add", "-q", "-b", "locked", tree], in: repo)
        try await fixture.run(["push", "-q", "-u", "origin", "locked"], in: tree)
        try await fixture.run(["worktree", "lock", "--reason", "on a drive", tree], in: repo)
        let (wt, _) = try fakeWt(fixture, script: "echo '✗ pre-remove hook failed' >&2\nexit 1")
        let client = GitClient(git: fixture.git, wt: wt, environment: fixture.environment)

        let report = try await client.removalReport(forWorktreeAt: tree, inRepositoryAt: repo)
        let token = try #require(report.forceToken)
        let error = await #expect(throws: GitError.self) { try await client.removeWorktree(at: tree, inRepositoryAt: repo, force: token) }
        guard case .commandFailed = error else {
            Issue.record("expected commandFailed, got \(String(describing: error))")
            return
        }
        let record = try #require(try await client.worktrees(of: repo).first { $0.path == tree })
        #expect(record.isLocked)
        #expect(record.lockReason == "on a drive")
    }

    /// The cancel lands while wt runs, after the lock came off, and a cancelled task spawns nothing.
    @Test func aCancelledWtRemovalPutsTheLockBack() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let repo = try await fixture.repository(remote: true)
        let tree = fixture.root + "/locked"
        try await fixture.run(["worktree", "add", "-q", "-b", "locked", tree], in: repo)
        try await fixture.run(["push", "-q", "-u", "origin", "locked"], in: tree)
        try await fixture.run(["worktree", "lock", "--reason", "on a drive", tree], in: repo)
        let marker = fixture.root + "/wt-started"
        let (wt, _) = try fakeWt(fixture, script: ": > '\(marker)'\nexec sleep 30")
        let client = GitClient(git: fixture.git, wt: wt, environment: fixture.environment)
        let token = try #require(try await client.removalReport(forWorktreeAt: tree, inRepositoryAt: repo).forceToken)

        let removal = Task { try await client.removeWorktree(at: tree, inRepositoryAt: repo, force: token) }
        try await waitForFile(marker)
        removal.cancel()
        guard case .failure(let failure) = await removal.result else {
            Issue.record("expected the cancel to end the removal")
            return
        }
        #expect(failure as? GitError == .run(.cancelled))
        #expect(exists(tree + "/README.md"))
        let record = try #require(try await client.worktrees(of: repo).first { $0.path == tree })
        #expect(record.isLocked)
        #expect(record.lockReason == "on a drive")
    }

    /// A cancel can also land once git has taken the lock off and before it exits.
    @Test func aRemovalCancelledAsTheLockComesOffPutsItBack() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let repo = try await fixture.repository(remote: true)
        let tree = fixture.root + "/locked"
        try await fixture.run(["worktree", "add", "-q", "-b", "locked", tree], in: repo)
        try await fixture.run(["push", "-q", "-u", "origin", "locked"], in: tree)
        try await fixture.run(["worktree", "lock", "--reason", "on a drive", tree], in: repo)
        let marker = fixture.root + "/unlocked"
        let git = fixture.root + "/bin/git"
        try fixture.write(git, """
        #!/bin/sh
        '\(fixture.git)' "$@" || exit $?
        case "$*" in *"worktree unlock"*) : > '\(marker)'; exec sleep 30 ;; esac
        """)
        chmod(git, 0o755)
        let (wt, _) = try fakeWt(fixture, script: "exit 1")
        let client = GitClient(git: git, wt: wt, environment: fixture.environment)
        let token = try #require(try await client.removalReport(forWorktreeAt: tree, inRepositoryAt: repo).forceToken)

        let removal = Task { try await client.removeWorktree(at: tree, inRepositoryAt: repo, force: token) }
        try await waitForFile(marker)
        removal.cancel()
        _ = await removal.result
        let record = try #require(try await fixture.client.worktrees(of: repo).first { $0.path == tree })
        #expect(record.isLocked)
        #expect(record.lockReason == "on a drive")
    }

    @Test(.enabled(if: installedWt != nil)) func realWtCreatesAndRemovesInIsolation() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let wt = try #require(installedWt)
        let repo = try await fixture.repository(remote: true)
        let config = fixture.root + "/wt.toml"
        try fixture.write(config, "worktree-path = \"{{ repo_path }}/.claude/worktrees/{{ branch | sanitize }}\"\n")
        var environment = fixture.environment
        environment["WORKTRUNK_CONFIG_PATH"] = config
        let client = GitClient(git: fixture.git, wt: wt, environment: environment)
        let repository = try await client.repository(containing: repo)

        let created = try await client.createWorktree(branch: "agent/é-1", base: "main", in: repository)
        #expect(created.tool == .wt)
        #expect(created.path == repo + "/.claude/worktrees/agent-é-1")
        #expect(exists(created.path + "/README.md"))
        let clock = try await racyClock(fixture, created.path)
        #expect(clock.index > clock.newestFile)

        try fixture.write(created.path + "/work.txt")
        let report = try await client.removalReport(forWorktreeAt: created.path, inRepositoryAt: repo)
        #expect(report.risks == [.untrackedFiles(1), .noUpstream])
        let token: ForceToken = try #require(report.forceToken)
        let removed = try await client.removeWorktree(at: created.path, inRepositoryAt: repo, force: token)
        #expect(removed.forced)
        #expect(removed.branchOutcome == .kept)
        #expect(!exists(created.path))
        #expect(try await fixture.run(["branch", "--list", "agent/é-1"], in: repo).contains("agent/é-1"))
    }
}

@Suite struct WorktreePathTests {
    @Test func theDefaultPathFollowsWorktrunksTemplate() {
        #expect(GitClient.defaultPath(beside: "/src/repo", branch: "feature/é-1") == "/src/repo.feature-é-1")
        #expect(GitClient.defaultPath(beside: "/src/repo/", branch: "a\\b") == "/src/repo.a-b")
        #expect(GitClient.defaultPath(beside: "/srv/repo.git", branch: "agent-4") == "/srv/repo.git.agent-4")
        #expect(GitClient.defaultPath(beside: "/", branch: "x") == nil)
    }

    @Test func aPathThatOnlyPassesThroughTheGitDirectoryIsAllowed() throws {
        let repository = Repository(commonDirectory: "/src/repo/.git", worktrees: [])
        #expect(throws: GitError.self) { try GitClient.requireOutsideGitDirectory("/src/repo/.git/wt", of: repository) }
        #expect(throws: GitError.self) { try GitClient.requireOutsideGitDirectory("/src/repo/.git", of: repository) }
        try GitClient.requireOutsideGitDirectory("/src/repo/.git/../sibling", of: repository)
        try GitClient.requireOutsideGitDirectory("/src/repo/.github", of: repository)
    }
}
