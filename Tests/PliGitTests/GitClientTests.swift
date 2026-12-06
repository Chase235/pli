import Darwin
import Foundation
import Testing
@testable import PliGit

@Suite(.enabled(if: gitAvailable)) struct GitClientTests {
    @Test func cleanBranchTrackingItsUpstream() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let repo = try await fixture.repository(remote: true)

        let status = try await fixture.client.status(of: repo)
        #expect(status.branch == "main")
        #expect(status.upstream == .tracking(name: "origin/main", counts: .zero))
        #expect(status.dirty.isClean)
        #expect(status.oid?.count == 40)
    }

    @Test func dirtyCountsWithSpacesAndUnicodeInNames() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let repo = try await fixture.repository()
        try await fixture.commit("tracked é.txt", in: repo)
        try fixture.write(repo + "/tracked é.txt", "edited\n")
        try fixture.write(repo + "/README.md", "edited and staged\n")
        try await fixture.run(["add", "README.md"], in: repo)
        try fixture.write(repo + "/new folder 🌊/a.txt")
        try fixture.write(repo + "/new folder 🌊/b.txt")
        try fixture.write(repo + "/loose file.txt")

        let status = try await fixture.client.status(of: repo)
        #expect(status.dirty.changedPaths == 2)
        #expect(status.dirty.staged == 1)
        #expect(status.dirty.unstaged == 1)
        #expect(status.dirty.untracked == 2)
        #expect(status.upstream == nil)
    }

    @Test func aheadAndBehindItsUpstream() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let repo = try await fixture.repository(remote: true)
        let other = fixture.root + "/other"
        try await fixture.run(["clone", "-q", fixture.root + "/repo-remote.git", other], in: fixture.root)
        try await fixture.commit("theirs.txt", in: other)
        try await fixture.run(["push", "-q", "origin", "main"], in: other)
        try await fixture.commit("mine-1.txt", in: repo)
        try await fixture.commit("mine-2.txt", in: repo)
        try await fixture.run(["fetch", "-q"], in: repo)

        let status = try await fixture.client.status(of: repo)
        #expect(status.ahead == 2)
        #expect(status.behind == 1)
        #expect(CountLabel.pair(ahead: status.ahead, behind: status.behind) == "+2 \u{2212}1")
    }

    @Test func detachedWorktreeAndGoneUpstream() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let repo = try await fixture.repository(remote: true)
        let detached = fixture.root + "/detached"
        try await fixture.run(["worktree", "add", "-q", "--detach", detached, "HEAD"], in: repo)
        let topic = fixture.root + "/topic"
        try await fixture.run(["worktree", "add", "-q", "-b", "topic", topic], in: repo)
        try await fixture.run(["push", "-q", "-u", "origin", "topic"], in: topic)
        try await fixture.run(["push", "-q", "origin", "--delete", "topic"], in: repo)
        try await fixture.run(["fetch", "-q", "--prune"], in: repo)

        let detachedStatus = try await fixture.client.status(of: detached)
        #expect(detachedStatus.isDetached)
        #expect(detachedStatus.upstream == nil)

        let topicStatus = try await fixture.client.status(of: topic)
        #expect(topicStatus.branch == "topic")
        #expect(topicStatus.upstream == .gone(name: "origin/topic"))
    }

    @Test func unbornRepository() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let path = fixture.root + "/empty"
        try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        try await fixture.run(["init", "-q", "-b", "trunk"], in: path)

        let status = try await fixture.client.status(of: path)
        #expect(status.isUnborn)
        #expect(status.branch == "trunk")
        let worktrees = try await fixture.client.worktrees(of: path)
        #expect(worktrees.count == 1)
        #expect(worktrees[0].head == nil)
        #expect(worktrees[0].branch == "trunk")
    }

    @Test func worktreeListWithLockedPrunableAndUnicodePaths() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let repo = try await fixture.repository()
        let nested = repo + "/.claude/worktrees/fix émoji 🌊"
        try await fixture.run(["worktree", "add", "-q", "-b", "fix/émoji🌊", nested], in: repo)
        let locked = fixture.root + "/locked tree"
        try await fixture.run(["worktree", "add", "-q", "-b", "usb", locked], in: repo)
        try await fixture.run(["worktree", "lock", "--reason", "on a usb\ndrive", locked], in: repo)
        let gone = fixture.root + "/gone"
        try await fixture.run(["worktree", "add", "-q", "--detach", gone], in: repo)
        try FileManager.default.removeItem(atPath: gone)

        let repository = try await fixture.client.repository(containing: nested)
        #expect(repository.commonDirectory == repo + "/.git")
        #expect(repository.worktrees.count == 4)
        #expect(repository.main?.path == repo)

        let byPath = Dictionary(uniqueKeysWithValues: repository.worktrees.map { ($0.path, $0) })
        #expect(byPath[nested]?.branch == "fix/émoji🌊")
        #expect(byPath[locked]?.isLocked == true)
        #expect(byPath[locked]?.lockReason == "on a usb\ndrive")
        #expect(byPath[gone]?.isPrunable == true)
        #expect(byPath[gone]?.isDetached == true)

        #expect(repository.worktree(containing: nested + "/src/file.swift")?.path == nested)
        #expect(repository.worktree(containing: repo + "/src/file.swift")?.path == repo)
        #expect(repository.worktrees(nestedIn: repo).map(\.path) == [nested])
    }

    @Test func branchesCarryUpstreamCountsWorktreesAndBase() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let repo = try await fixture.repository(remote: true)
        let feature = fixture.root + "/feature tree"
        try await fixture.run(["worktree", "add", "-q", "-b", "feature", feature], in: repo)
        try await fixture.commit("f1.txt", in: feature)
        try await fixture.commit("f2.txt", in: feature)
        try await fixture.run(["push", "-q", "-u", "origin", "feature"], in: feature)
        try await fixture.commit("f3.txt", in: feature)
        try await fixture.commit("m1.txt", in: repo)
        try await fixture.run(["branch", "-q", "idle"], in: repo)

        let branches = try await fixture.client.branches(of: repo, base: "main")
        let byName = Dictionary(uniqueKeysWithValues: branches.map { ($0.name, $0) })
        #expect(byName["feature"]?.upstream == .tracking(name: "origin/feature", counts: AheadBehind(ahead: 1, behind: 0)))
        #expect(byName["feature"]?.worktreePath == feature)
        #expect(byName["feature"]?.base == AheadBehind(ahead: 3, behind: 1))
        #expect(byName["main"]?.upstream == .tracking(name: "origin/main", counts: AheadBehind(ahead: 1, behind: 0)))
        #expect(byName["main"]?.worktreePath == repo)
        #expect(byName["idle"]?.upstream == nil)
        #expect(byName["idle"]?.worktreePath == nil)

        let plain = try await fixture.client.branches(of: repo)
        #expect(plain.allSatisfy { $0.base == nil })
    }

    @Test func aheadBehindOfADetachedWorktreeAgainstTheDefaultBranch() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let repo = try await fixture.repository()
        let review = fixture.root + "/review"
        try await fixture.run(["worktree", "add", "-q", "--detach", review], in: repo)
        try await fixture.commit("r1.txt", in: review)
        try await fixture.commit("m1.txt", in: repo)
        try await fixture.commit("m2.txt", in: repo)

        let counts = try await fixture.client.aheadBehind(in: review, against: "main")
        #expect(counts == AheadBehind(ahead: 1, behind: 2))
    }

    @Test func ignoredDirectoriesForWatcherExclusions() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let repo = try await fixture.repository()
        try fixture.write(repo + "/.gitignore", "node_modules/\n.build/\n*.log\n")
        try fixture.write(repo + "/node_modules/pkg/index.js")
        try fixture.write(repo + "/.build/debug/x.o")
        try fixture.write(repo + "/debug.log")

        let ignored = try await fixture.client.ignoredDirectories(in: repo)
        #expect(Set(ignored) == [repo + "/node_modules", repo + "/.build"])
    }

    /// A folder whose files a file pattern ignores today can gain a file it does not, so only
    /// folders a pattern itself matches are safe to stop watching.
    @Test func ignoredDirectoriesAreOnlyFoldersAPatternMatches() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let repo = try await fixture.repository()
        try fixture.write(repo + "/.gitignore", "*.log\nbuild/\ndist/\n")
        try fixture.write(repo + "/logs/today.log")
        try fixture.write(repo + "/src/build/out.o")
        try fixture.write(repo + "/dist/tracked.js")
        try await fixture.run(["add", ".gitignore"], in: repo)
        try await fixture.run(["add", "-f", "dist/tracked.js"], in: repo)
        try await fixture.run(["commit", "-q", "-m", "ignore rules"], in: repo)
        try fixture.write(repo + "/dist/other.js")

        let ignored = try await fixture.client.ignoredDirectories(in: repo)
        #expect(ignored == [repo + "/src/build", repo + "/build"])
    }

    /// Ten thousand object files ignored one by one fill the listing and name no folder, so it is read as it
    /// streams and only folders are kept. A small limit stands in for size.
    @Test func ignoredFilesStreamPastTheReadLimit() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let repo = try await fixture.repository()
        try fixture.write(repo + "/.gitignore", "*.o\ncache/\n")
        try fixture.write(repo + "/cache/entry")
        for index in 0..<300 { try fixture.write(repo + "/build/obj-\(index).o") }
        var client = fixture.client
        client.readOutputLimit = 4 << 10

        let ignored = try await client.ignoredDirectories(in: repo)
        #expect(ignored == [repo + "/cache"])
    }

    /// A fresh worktree's first build writes into folders that do not exist yet, so the ignore files, not the
    /// disk, name them. git decides each one, which keeps negations and tracked files right.
    @Test func ignoredDirectoriesNameFoldersTheIgnoreFilesDeclareBeforeTheyExist() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let repo = try await fixture.repository()
        try fixture.write(repo + "/.gitignore", "*.o\n/dist\nlogs/\n!logs/\n/out\n!/out/\n.env\n.build/\nsites/work/dist/\n")
        try fixture.write(repo + "/packages/app/.gitignore", "out/\n# comment\n")
        try fixture.write(repo + "/.env", "SECRET=0\n")
        try fixture.write(repo + "/kept/file.txt")
        try fixture.write(repo + "/.git/info/exclude", "coverage/\nkept/\n")
        try await fixture.run(["add", "-f", ".gitignore", "packages/app/.gitignore", "kept/file.txt"], in: repo)
        try await fixture.run(["commit", "-q", "-m", "ignore rules"], in: repo)
        try FileManager.default.removeItem(atPath: repo + "/kept")

        let ignored = try await fixture.client.ignoredDirectories(in: repo)
        #expect(ignored == [".build", "sites/work/dist", "packages/app/out", "coverage", "dist"].map { repo + "/" + $0 })
    }

    /// git asks about each path as a folder, which skips its index check for a file of that name, so a tracked file
    /// an ignore line names came back as an ignored folder while it was deleted.
    @Test func aTrackedFileAnIgnoreLineNamesIsNeverListed() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let repo = try await fixture.repository()
        try fixture.write(repo + "/.gitignore", "/config.json\nsettings.json/\nconf/app.json\nbuild/\n")
        for file in ["config.json", "settings.json", "conf/app.json"] { try fixture.write(repo + "/" + file, "{}\n") }
        try await fixture.run(["add", "-f", ".gitignore", "config.json", "settings.json", "conf/app.json"], in: repo)
        try await fixture.run(["commit", "-q", "-m", "default config"], in: repo)
        for file in ["config.json", "settings.json", "conf/app.json"] { try FileManager.default.removeItem(atPath: repo + "/" + file) }

        #expect(try await fixture.client.ignoredDirectories(in: repo) == [repo + "/build"])
    }

    /// git refuses to judge a path past a symlink, or one it reads as pathspec magic, and one refused path used
    /// to fail the whole listing.
    @Test func ignoreLinesGitRefusesLeaveTheRestOfTheListing() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let repo = try await fixture.repository()
        try fixture.write(repo + "/real-docs/index.md")
        #expect(symlink("real-docs", repo + "/docs") == 0)
        try fixture.write(repo + "/.gitignore", "docs/_build/\n:(exclude)x/\nbuild/\n")
        try await fixture.run(["add", "-A"], in: repo)
        try await fixture.run(["commit", "-q", "-m", "docs"], in: repo)

        #expect(try await fixture.client.ignoredDirectories(in: repo) == [repo + "/build"])
    }

    @Test func anIgnoreLineInsideASubmoduleLeavesTheRestOfTheListing() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let (_, tree) = try await fixture.worktreeWithSubmodule()
        try fixture.write(tree + "/.gitignore", "lib/build/\n.build/\n")

        #expect(try await fixture.client.ignoredDirectories(in: tree) == [tree + "/.build"])
    }

    /// A submodule that is not checked out leaves an empty folder, so only git's own refusal can find it.
    @Test func aRefusedCheckKeepsTheFoldersStatusFound() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let (repo, _) = try await fixture.worktreeWithSubmodule()
        try await fixture.run(["submodule", "deinit", "-q", "-f", "lib"], in: repo)
        try fixture.write(repo + "/.gitignore", "lib/build/\n.build/\ncache/\n")
        try fixture.write(repo + "/cache/entry")

        let ignored = try await fixture.client.ignoredDirectories(in: repo)
        #expect(ignored.contains(repo + "/cache"))
        #expect(!ignored.contains(repo + "/lib/build"))
    }

    @Test func readsNeverWriteTheIndex() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let repo = try await fixture.repository()
        for index in 0..<50 { try fixture.write(repo + "/file-\(index).txt") }
        try await fixture.run(["add", "-A"], in: repo)
        try await fixture.run(["commit", "-q", "-m", "many"], in: repo)
        var before = stat()
        stat(repo + "/.git/index", &before)

        _ = try await fixture.client.status(of: repo)
        _ = try await fixture.client.worktrees(of: repo)
        _ = try await fixture.client.branches(of: repo)

        var after = stat()
        stat(repo + "/.git/index", &after)
        #expect(after.st_ino == before.st_ino)
        #expect(after.st_mtimespec.tv_sec == before.st_mtimespec.tv_sec)
        #expect(after.st_mtimespec.tv_nsec == before.st_mtimespec.tv_nsec)
    }

    @Test func failuresAreTyped() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let plain = fixture.root + "/not-a-repo"
        try FileManager.default.createDirectory(atPath: plain, withIntermediateDirectories: true)

        let notRepo = await #expect(throws: GitError.self) { try await fixture.client.status(of: plain) }
        guard case .commandFailed(let failure) = notRepo else {
            Issue.record("expected commandFailed, got \(String(describing: notRepo))")
            return
        }
        #expect(failure.status == .exited(128))
        #expect(!failure.message.isEmpty)

        let relative = await #expect(throws: GitError.self) { try await fixture.client.status(of: "relative/path") }
        guard case .invalidArgument = relative else {
            Issue.record("expected invalidArgument, got \(String(describing: relative))")
            return
        }
    }

    @Test(arguments: ["-x", "main...other", "main..x", "a b", "", "x)%(refname", "x\n"])
    func revisionsThatCouldBeOptionsOrRangesAreRejected(revision: String) async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let repo = try await fixture.repository()
        let error = await #expect(throws: GitError.self) { try await fixture.client.aheadBehind(in: repo, against: revision) }
        guard case .invalidArgument = error else {
            Issue.record("expected invalidArgument, got \(String(describing: error))")
            return
        }
        let listing = await #expect(throws: GitError.self) { try await fixture.client.branches(of: repo, base: revision) }
        guard case .invalidArgument = listing else {
            Issue.record("expected invalidArgument, got \(String(describing: listing))")
            return
        }
    }
}

@Suite struct GitClientCommandLineTests {
    /// A stand-in git that records its arguments and environment, then prints a clean status.
    private func recordingGit(_ directory: TemporaryDirectory) throws -> (git: String, log: String) {
        let log = directory.path + "/log"
        let git = directory.path + "/git"
        try """
        #!/bin/sh
        printf '%s\\n' "$*" >> '\(log)'
        printf 'GIT_OPTIONAL_LOCKS=%s GIT_TERMINAL_PROMPT=%s GIT_DIR=%s GIT_WORK_TREE=%s KEEP=%s\\n' \
          "$GIT_OPTIONAL_LOCKS" "$GIT_TERMINAL_PROMPT" "${GIT_DIR-unset}" "${GIT_WORK_TREE-unset}" "$KEEP" >> '\(log)'
        printf '# branch.oid (initial)\\0# branch.head main\\0'
        """.write(toFile: git, atomically: true, encoding: .utf8)
        chmod(git, 0o755)
        return (git, log)
    }

    @Test func everyReadDisablesFsmonitorAndOptionalLocks() async throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let (git, log) = try recordingGit(directory)
        let client = GitClient(git: git, environment: [
            "GIT_DIR": "/elsewhere/.git", "GIT_WORK_TREE": "/elsewhere", "GIT_OPTIONAL_LOCKS": "1", "KEEP": "yes",
        ])

        _ = try await client.status(of: directory.path)
        let lines = try String(contentsOfFile: log, encoding: .utf8).split(separator: "\n").map(String.init)
        #expect(lines == [
            "-C \(directory.path) -c core.fsmonitor=false status --porcelain=v2 --branch -z --untracked-files=normal --show-stash",
            "GIT_OPTIONAL_LOCKS=0 GIT_TERMINAL_PROMPT=0 GIT_DIR=unset GIT_WORK_TREE=unset KEEP=yes",
        ])
    }

    @Test func clientNeedsGitFromTheResolvedTools() {
        let missing = ResolvedTools(git: nil, wt: "/opt/wt", searchPath: [], environment: [:], source: .fallback(reason: "test"))
        #expect(throws: GitError.toolNotFound("git")) { try GitClient(tools: missing) }
        let found = ResolvedTools(git: "/usr/bin/git", wt: "/opt/wt", searchPath: [], environment: ["A": "1"], source: .loginShell("/bin/zsh"))
        let client = try? GitClient(tools: found)
        #expect(client?.git == "/usr/bin/git")
        #expect(client?.wt == "/opt/wt")
    }
}
