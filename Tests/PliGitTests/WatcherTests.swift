import Darwin
import Foundation
import os
import Testing
@testable import PliGit

final class BatchLog: Sendable {
    struct Entry: Sendable {
        let batch: ChangeBatch
        let at: ContinuousClock.Instant
    }

    private let state = OSAllocatedUnfairLock(initialState: [Entry]())

    func record(_ batch: ChangeBatch) {
        let now = ContinuousClock.now
        state.withLock { $0.append(Entry(batch: batch, at: now)) }
    }

    var entries: [Entry] { state.withLock { $0 } }
    var count: Int { state.withLock { $0.count } }

    func wait(for count: Int, within limit: Duration) async -> Bool {
        let deadline = ContinuousClock.now + limit
        while ContinuousClock.now < deadline {
            if self.count >= count { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return self.count >= count
    }
}

private final class WatcherBox: Sendable {
    let watcher = OSAllocatedUnfairLock<ChangeWatcher?>(initialState: nil)
}

/// Descriptors this process holds on `folder` or anything inside it. Suites running beside this one never open
/// a test's own temporary folder, so the count is this test's alone.
private func descriptors(inside folder: String) -> Int {
    let bytes = proc_pidinfo(getpid(), PROC_PIDLISTFDS, 0, nil, 0)
    guard bytes > 0 else { return 0 }
    var list = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(bytes) / MemoryLayout<proc_fdinfo>.stride + 64)
    let filled = list.withUnsafeMutableBytes { proc_pidinfo(getpid(), PROC_PIDLISTFDS, 0, $0.baseAddress, Int32($0.count)) }
    var path = [CChar](repeating: 0, count: Int(MAXPATHLEN))
    return list.prefix(max(0, Int(filled)) / MemoryLayout<proc_fdinfo>.stride).filter { info in
        guard info.proc_fdtype == UInt32(PROX_FDTYPE_VNODE), fcntl(info.proc_fd, F_GETPATH, &path) != -1 else { return false }
        return PathText.contains(folder, path.withUnsafeBufferPointer { String(cString: $0.baseAddress!) })
    }.count
}

/// FSEvents timing is shared machine state, so these run one at a time.
@Suite(.serialized, .enabled(if: gitAvailable)) struct WatcherTests {
    /// Lets the setup's own writes drain out of fseventsd before a stream starts.
    private func settle() async throws { try await Task.sleep(for: .milliseconds(400)) }

    @Test func nothingChangedNothingFiresEvenWhileGitReads() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let repo = try await fixture.repository(remote: true)
        try await settle()
        let log = BatchLog()
        let tree = try ChangeWatcher(root: repo, kind: .worktree) { log.record($0) }
        let gitDirectory = try ChangeWatcher(root: repo + "/.git", kind: .gitDirectory) { log.record($0) }
        defer {
            tree.stop()
            gitDirectory.stop()
        }

        _ = try await fixture.client.status(of: repo)
        _ = try await fixture.client.repository(containing: repo)
        _ = try await fixture.client.branches(of: repo, base: "main")
        _ = try await fixture.client.removalReport(forWorktreeAt: repo, inRepositoryAt: repo)
        try await Task.sleep(for: .milliseconds(1500))

        #expect(log.count == 0)
        #expect(!tree.hasPendingTimer)
        #expect(!gitDirectory.hasPendingTimer)
    }

    @Test func aBurstInAWorktreeFiresOnceAfterItsQuietPeriod() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let repo = try await fixture.repository()
        try await settle()
        let log = BatchLog()
        let watcher = try ChangeWatcher(root: repo, kind: .worktree) { log.record($0) }
        defer { watcher.stop() }

        let start = ContinuousClock.now
        for index in 0..<60 { try fixture.write(repo + "/burst é/file-\(index).txt") }
        let lastWrite = ContinuousClock.now
        try await Task.sleep(for: .milliseconds(150))
        #expect(watcher.hasPendingTimer)

        #expect(await log.wait(for: 1, within: .seconds(4)))
        try await Task.sleep(for: .milliseconds(900))
        let entries = log.entries
        #expect(entries.count == 1)
        guard let first = entries.first else { return }
        #expect(first.batch.kind == .worktree)
        #expect(first.batch.changes == [.files, .folders])
        #expect(first.batch.root == repo)
        #expect(first.at - lastWrite >= .milliseconds(290))
        #expect(first.at - start <= .seconds(3) + .milliseconds(800))
        #expect(!watcher.hasPendingTimer)
    }

    @Test func aCommitFiresOneGitDirectoryBatchNamingWhatMoved() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let repo = try await fixture.repository()
        try fixture.write(repo + "/README.md", "changed\n")
        try await settle()
        let log = BatchLog()
        let watcher = try ChangeWatcher(root: repo + "/.git", kind: .gitDirectory) { log.record($0) }
        defer { watcher.stop() }

        try await fixture.run(["commit", "-q", "-a", "-m", "edit"], in: repo)
        #expect(await log.wait(for: 1, within: .seconds(3)))
        try await Task.sleep(for: .milliseconds(600))
        let entries = log.entries
        #expect(entries.count == 1)
        guard let batch = entries.first?.batch else { return }
        #expect(batch.changes.isSuperset(of: [.refs, .index]))
        #expect(batch.mainWorktree)
        #expect(batch.linkedWorktrees.isEmpty)
    }

    @Test func aLinkedWorktreeCommitNamesItsAdminFolder() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let repo = try await fixture.repository()
        let side = fixture.root + "/side"
        try await fixture.run(["worktree", "add", "-q", "-b", "side", side], in: repo)
        try fixture.write(side + "/README.md", "side edit\n")
        try await settle()
        let log = BatchLog()
        let watcher = try ChangeWatcher(root: repo + "/.git", kind: .gitDirectory) { log.record($0) }
        defer { watcher.stop() }

        try await fixture.run(["commit", "-q", "-a", "-m", "side"], in: side)
        #expect(await log.wait(for: 1, within: .seconds(3)))
        guard let batch = log.entries.first?.batch else { return }
        #expect(batch.linkedWorktrees == ["side"])
        #expect(batch.changes.isSuperset(of: [.refs, .index]))
        #expect(!batch.mainWorktree)
    }

    @Test func continuousWritesAreDeliveredAtTheCap() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let repo = try await fixture.repository()
        try await settle()
        let log = BatchLog()
        let watcher = try ChangeWatcher(root: repo + "/.git", kind: .gitDirectory) { log.record($0) }
        defer { watcher.stop() }

        let start = ContinuousClock.now
        var step = 0
        while ContinuousClock.now - start < .milliseconds(2600) {
            try fixture.write(repo + "/.git/pli-noise", "\(step)\n")
            step += 1
            try await Task.sleep(for: .milliseconds(40))
        }
        #expect(await log.wait(for: 2, within: .seconds(2)))
        let entries = log.entries
        guard let first = entries.first else { return }
        #expect(first.at - start >= .milliseconds(850))
        #expect(first.at - start <= .milliseconds(1700))
        #expect(first.batch.changes == .other)
        #expect(entries.count <= 4)
    }

    /// Metadata-only filtering is covered by the flag tests: fseventsd folds a recent
    /// creation's flags into a later xattr event, so a live xattr check here would be flaky.
    @Test func excludedFoldersStaySilent() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let repo = try await fixture.repository()
        try fixture.write(repo + "/.gitignore", ".build/\nnode_modules/\n")
        try FileManager.default.createDirectory(atPath: repo + "/packages/a/node_modules", withIntermediateDirectories: true)
        try FileManager.default.createDirectory(atPath: repo + "/.build/debug", withIntermediateDirectories: true)
        try FileManager.default.createDirectory(atPath: repo + "/.git/wt/cache", withIntermediateDirectories: true)
        let ignored = try await fixture.client.ignoredDirectories(in: repo)
        try await settle()
        let log = BatchLog()
        let tree = try ChangeWatcher(root: repo, kind: .worktree, excluding: ignored) { log.record($0) }
        let gitDirectory = try ChangeWatcher(root: repo + "/.git", kind: .gitDirectory) { log.record($0) }
        defer {
            tree.stop()
            gitDirectory.stop()
        }

        for index in 0..<150 {
            try fixture.write(repo + "/node_modules/pkg/file-\(index).js")
            try fixture.write(repo + "/.build/debug/obj-\(index).o")
            try fixture.write(repo + "/packages/a/node_modules/dep-\(index).js")
        }
        for index in 0..<50 { try fixture.write(repo + "/.git/wt/cache/entry-\(index)") }
        try await Task.sleep(for: .milliseconds(1500))

        #expect(log.count == 0, "\(log.entries.map(\.batch))")
    }

    /// SPEC 10.2: exclusions are the only lever on delivered volume. The callback drops the same paths, so only the
    /// stream's own count can show that the kernel kept them out.
    @Test func excludedChurnNeverWakesAStream() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let repo = try await fixture.repository()
        try fixture.write(repo + "/.gitignore", ".build/\n")
        for folder in ["/node_modules/pkg", "/.build/debug", "/.git/wt/cache"] {
            try FileManager.default.createDirectory(atPath: repo + folder, withIntermediateDirectories: true)
        }
        let ignored = try await fixture.client.ignoredDirectories(in: repo)
        try await settle()
        let tree = try ChangeWatcher(root: repo, kind: .worktree, excluding: ignored) { _ in }
        let gitDirectory = try ChangeWatcher(root: repo + "/.git", kind: .gitDirectory) { _ in }
        defer {
            tree.stop()
            gitDirectory.stop()
        }

        for index in 0..<200 {
            try fixture.write(repo + "/node_modules/pkg/file-\(index).js")
            try fixture.write(repo + "/.build/debug/obj-\(index).o")
        }
        for index in 0..<50 { try fixture.write(repo + "/.git/wt/cache/entry-\(index)") }
        try await Task.sleep(for: .milliseconds(1000))

        #expect(tree.delivered.callbacks == 0, "\(tree.delivered)")
        #expect(gitDirectory.delivered.callbacks == 0, "\(gitDirectory.delivered)")
    }

    /// FSEvents takes eight exclusions at most, and a ninth turns every one of them off.
    @Test func pastEightExclusionsTheKernelKeepsTheFirstEightAndTheCallbackTheRest() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let repo = try await fixture.repository()
        let names = (1...12).map { String(format: "out-%02d", $0) }
        try fixture.write(repo + "/.gitignore", names.map { $0 + "/\n" }.joined())
        for name in names + ["node_modules"] {
            try FileManager.default.createDirectory(atPath: repo + "/" + name, withIntermediateDirectories: true)
        }
        let ignored = try await fixture.client.ignoredDirectories(in: repo)
        try #require(ignored.count == names.count)
        try await settle()
        let log = BatchLog()
        let tree = try ChangeWatcher(root: repo, kind: .worktree, excluding: ignored) { log.record($0) }
        defer { tree.stop() }

        for index in 0..<200 {
            try fixture.write(repo + "/node_modules/file-\(index).js")
            try fixture.write(ignored[0] + "/file-\(index).o")
        }
        try await Task.sleep(for: .milliseconds(800))
        #expect(tree.delivered.callbacks == 0, "\(tree.delivered)")

        for index in 0..<50 { try fixture.write(ignored[ignored.count - 1] + "/file-\(index).o") }
        try await Task.sleep(for: .milliseconds(800))
        #expect(tree.delivered.callbacks > 0, "a folder past the eighth slot has no kernel exclusion")
        #expect(log.count == 0)
    }

    /// A fresh worktree's first build: .build is ignored and does not exist when the watcher starts.
    @Test func buildOutputThatAppearsAfterTheWatcherStartsStaysOut() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let repo = try await fixture.repository()
        try fixture.write(repo + "/.gitignore", ".build/\n")
        try await fixture.run(["add", ".gitignore"], in: repo)
        try await fixture.run(["commit", "-q", "-m", "ignore build output"], in: repo)
        let ignored = try await fixture.client.ignoredDirectories(in: repo)
        try await settle()
        let log = BatchLog()
        let watcher = try ChangeWatcher(root: repo, kind: .worktree, excluding: ignored) { log.record($0) }
        defer { watcher.stop() }

        for index in 0..<300 { try fixture.write(repo + "/.build/debug/obj-\(index).o") }
        try await Task.sleep(for: .milliseconds(1200))
        #expect(log.count == 0, "\(log.entries.map(\.batch))")
        #expect(try await fixture.client.status(of: repo).dirty.isClean)
    }

    /// A folder no ignore file names ahead may still be ignored build output, which only a fresh listing shows.
    @Test func aNewFolderIsFlaggedSoItsExclusionsCanBeListedAgain() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let repo = try await fixture.repository()
        try await settle()
        let log = BatchLog()
        let watcher = try ChangeWatcher(root: repo, kind: .worktree) { log.record($0) }
        defer { watcher.stop() }

        try fixture.write(repo + "/README.md", "edited\n")
        #expect(await log.wait(for: 1, within: .seconds(4)))
        #expect(log.entries.first?.batch.changes == .files)

        try fixture.write(repo + "/generated/schema.json")
        #expect(await log.wait(for: 2, within: .seconds(4)))
        #expect(log.entries.last?.batch.changes == [.files, .folders])
    }

    /// A package's own node_modules is dropped by name, so only its arrival can tell the app to list the ignored
    /// folders again, and only the watcher built from that listing keeps its churn out in the kernel.
    @Test func aNestedNodeModulesIsFlaggedOnceAndThenKeptOutInTheKernel() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let repo = try await fixture.repository()
        try fixture.write(repo + "/.gitignore", "node_modules/\n")
        try fixture.write(repo + "/packages/a/package.json", "{}\n")
        try await fixture.run(["add", "-A"], in: repo)
        try await fixture.run(["commit", "-q", "-m", "workspace"], in: repo)
        let ignored = try await fixture.client.ignoredDirectories(in: repo)
        try await settle()
        let log = BatchLog()
        let watcher = try ChangeWatcher(root: repo, kind: .worktree, excluding: ignored) { log.record($0) }
        defer { watcher.stop() }

        for index in 0..<500 { try fixture.write(repo + "/packages/a/node_modules/pkg/file-\(index).js") }
        #expect(await log.wait(for: 1, within: .seconds(4)), "\(watcher.delivered)")
        try await Task.sleep(for: .milliseconds(500))
        #expect(log.entries.map(\.batch.changes) == [.folders])

        let relisted = try await fixture.client.ignoredDirectories(in: repo)
        #expect(relisted.contains(repo + "/packages/a/node_modules"))
        watcher.stop()
        let rebuilt = try ChangeWatcher(root: repo, kind: .worktree, excluding: relisted) { log.record($0) }
        defer { rebuilt.stop() }
        for index in 0..<500 { try fixture.write(repo + "/packages/a/node_modules/pkg/next-\(index).js") }
        try await Task.sleep(for: .milliseconds(800))
        #expect(rebuilt.delivered.callbacks == 0, "\(rebuilt.delivered)")
    }

    /// Rebuilding a watcher with new exclusions must not lose what changed while the old one was stopping.
    @Test func aWatcherStartedFromABatchsLastEventReplaysWhatFollowed() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let repo = try await fixture.repository()
        try await settle()
        let first = BatchLog()
        let old = try ChangeWatcher(root: repo, kind: .worktree) { first.record($0) }
        try fixture.write(repo + "/before.txt")
        #expect(await first.wait(for: 1, within: .seconds(4)))
        old.stop()
        let saved = try #require(first.entries.last?.batch.lastEventID)
        #expect(saved > 0)

        try fixture.write(repo + "/during the gap.txt")
        try await Task.sleep(for: .milliseconds(500))
        let fresh = BatchLog()
        let fromNow = try ChangeWatcher(root: repo, kind: .worktree) { fresh.record($0) }
        let replayed = BatchLog()
        let rebuilt = try ChangeWatcher(root: repo, kind: .worktree, since: saved) { replayed.record($0) }
        defer {
            fromNow.stop()
            rebuilt.stop()
        }

        #expect(await replayed.wait(for: 1, within: .seconds(4)))
        #expect(replayed.entries.first?.batch.changes == .files)
        #expect((replayed.entries.first?.batch.lastEventID ?? 0) > saved)
        try await Task.sleep(for: .milliseconds(500))
        #expect(fresh.count == 0)
    }

    /// A tracked file under dist/ or src/build/ changes what status reports, so it must reach the row.
    @Test func editsInTrackedFoldersNamedLikeBuildOutputArrive() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let repo = try await fixture.repository()
        try fixture.write(repo + "/dist/index.js", "module.exports = 1\n")
        try fixture.write(repo + "/src/build/plan.ts", "export const plan = 1\n")
        try fixture.write(repo + "/target/arch.c", "int arch;\n")
        try await fixture.run(["add", "-A"], in: repo)
        try await fixture.run(["commit", "-q", "-m", "tracked bundles"], in: repo)
        let ignored = try await fixture.client.ignoredDirectories(in: repo)
        try await settle()

        for path in ["dist/index.js", "src/build/plan.ts", "target/arch.c"] {
            let log = BatchLog()
            let watcher = try ChangeWatcher(root: repo, kind: .worktree, excluding: ignored) { log.record($0) }
            try fixture.write(repo + "/" + path, "edited\n")
            #expect(await log.wait(for: 1, within: .seconds(4)), "\(path) never reached the stream")
            watcher.stop()
        }
        #expect(try await fixture.client.status(of: repo).dirty.changedPaths == 3)
    }

    /// A tracked file an ignore line names stays in the index, so its restore changes what status reports.
    @Test func aTrackedFileAnIgnoreLineNamesStaysWatchedWhileItIsDeleted() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let repo = try await fixture.repository()
        try fixture.write(repo + "/.gitignore", "/config.json\n")
        try fixture.write(repo + "/config.json", "{}\n")
        try await fixture.run(["add", "-f", ".gitignore", "config.json"], in: repo)
        try await fixture.run(["commit", "-q", "-m", "default config"], in: repo)
        try FileManager.default.removeItem(atPath: repo + "/config.json")
        let ignored = try await fixture.client.ignoredDirectories(in: repo)
        try await settle()
        let log = BatchLog()
        let watcher = try ChangeWatcher(root: repo, kind: .worktree, excluding: ignored) { log.record($0) }
        defer { watcher.stop() }

        try await fixture.run(["checkout", "--", "config.json"], in: repo)
        #expect(await log.wait(for: 1, within: .seconds(4)), "the restore never reached the handler")
        #expect(try await fixture.client.status(of: repo).dirty.isClean)
    }

    @Test func aNewFileInAFolderOfIgnoredFilesArrives() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let repo = try await fixture.repository()
        try fixture.write(repo + "/.gitignore", "*.log\n")
        try fixture.write(repo + "/logs/today.log")
        let ignored = try await fixture.client.ignoredDirectories(in: repo)
        try await settle()
        let log = BatchLog()
        let watcher = try ChangeWatcher(root: repo, kind: .worktree, excluding: ignored) { log.record($0) }
        defer { watcher.stop() }

        try fixture.write(repo + "/logs/notes.md")
        #expect(await log.wait(for: 1, within: .seconds(4)))
    }

    @Test func nestedWorktreesAreExcludedFromTheMainRoot() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let repo = try await fixture.repository()
        let nested = repo + "/.claude/worktrees/inner"
        try await fixture.run(["worktree", "add", "-q", "-b", "inner", nested], in: repo)
        try await settle()
        let log = BatchLog()
        let repository = try await fixture.client.repository(containing: repo)
        let watcher = try ChangeWatcher(
            root: repo, kind: .worktree, excluding: repository.worktrees(nestedIn: repo).map(\.path)
        ) { log.record($0) }
        defer { watcher.stop() }

        for index in 0..<40 { try fixture.write(nested + "/agent-\(index).txt") }
        try await Task.sleep(for: .milliseconds(1000))
        #expect(log.count == 0)

        try fixture.write(repo + "/main-edit.txt")
        #expect(await log.wait(for: 1, within: .seconds(3)))
    }

    /// Core-app keeps its worktrees under an ignored .claude/worktrees. Listed one by one ahead of that folder, the
    /// worktrees took the kernel's slots and the folder covering them all fell past the eighth.
    @Test func anIgnoredFolderCoversTheWorktreesInsideItInTheKernel() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let repo = try await fixture.repository()
        try fixture.write(repo + "/.gitignore", ".claude/worktrees/\n")
        try fixture.write(repo + "/.claude/settings.json", "{}\n")
        try await fixture.run(["add", "-A"], in: repo)
        try await fixture.run(["commit", "-q", "-m", "layout"], in: repo)
        for index in 1...8 {
            try await fixture.run(["worktree", "add", "-q", "-b", "w\(index)", repo + "/.claude/worktrees/w\(index)"], in: repo)
        }
        let nested = try await fixture.client.repository(containing: repo).worktrees(nestedIn: repo).map(\.path)
        let ignored = try await fixture.client.ignoredDirectories(in: repo)
        try #require(nested.count == 8)
        try await settle()
        let watcher = try ChangeWatcher(root: repo, kind: .worktree, excluding: nested + ignored) { _ in }
        defer { watcher.stop() }

        for index in 0..<300 { try fixture.write(nested[7] + "/agent-\(index).txt") }
        try await Task.sleep(for: .milliseconds(1000))
        #expect(watcher.delivered.callbacks == 0, "\(watcher.delivered)")
    }

    @Test func foldersInsideAnotherExcludedFolderGiveUpTheirKernelSlot() {
        let worktrees = (1...20).map { ".claude/worktrees/w\($0)" }
        let folders = worktrees + [".claude/worktrees", "sites/studio/dist", "sites/work/dist"]
        #expect(WatchStream.kernelFolders(folders) == [".git", "node_modules", ".claude/worktrees", "sites/studio/dist", "sites/work/dist"])
        #expect(WatchStream.kernelFolders(["node_modules/.cache", "a/b", "a", "a", ".git/x"]) == [".git", "node_modules", "a"])
    }

    /// git status lists an ignored folder once under each parent it does not ignore, so a Python tree with a
    /// __pycache__ in every package lists thousands, and the app rebuilds its watcher on every .folders batch.
    @Test func thousandsOfListedFoldersFindTheirKernelSlotsInOnePass() {
        let caches = (0..<4_000).map { "packages/pkg-\($0)/src/__pycache__" }
        let clock = ContinuousClock()
        let start = clock.now
        let kept = WatchStream.kernelFolders(caches)
        let elapsed = clock.now - start
        #expect(kept == [".git", "node_modules"] + caches.prefix(6))
        #expect(elapsed < .milliseconds(500), "\(elapsed)")
    }

    @Test func stopCancelsAPendingBatchAndWorksFromTheHandler() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let repo = try await fixture.repository()
        try await settle()

        let silent = BatchLog()
        let early = try ChangeWatcher(root: repo, kind: .worktree) { silent.record($0) }
        try fixture.write(repo + "/pending.txt")
        try await Task.sleep(for: .milliseconds(120))
        early.stop()
        early.stop()
        try await Task.sleep(for: .milliseconds(900))
        #expect(silent.count == 0)

        let log = BatchLog()
        let box = WatcherBox()
        let watcher = try ChangeWatcher(root: repo, kind: .worktree) { batch in
            log.record(batch)
            box.watcher.withLock { $0?.stop() }
        }
        box.watcher.withLock { $0 = watcher }
        try fixture.write(repo + "/first.txt")
        #expect(await log.wait(for: 1, within: .seconds(3)))
        try fixture.write(repo + "/second.txt")
        try await Task.sleep(for: .milliseconds(1000))
        #expect(log.count == 1)
    }

    /// The watcher's queue reads the stop flag and then calls the handler, so a stop between the two would return
    /// before that call starts unless it waits for the queue.
    @Test func stopFromAnotherThreadWaitsForTheHandlerCallInFlight() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        usleep(400_000)
        let entered = DispatchSemaphore(value: 0)
        let release = DispatchSemaphore(value: 0)
        let watcher = try ChangeWatcher(
            root: directory.path, kind: .worktree, timing: DebounceTiming(quiet: .milliseconds(20), cap: .milliseconds(200))
        ) { _ in
            entered.signal()
            release.wait()
        }
        defer { release.signal() }
        try "x\n".write(toFile: directory.path + "/edit.txt", atomically: false, encoding: .utf8)
        try #require(entered.wait(timeout: .now() + 4) == .success, "the edit never reached the handler")

        let returned = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            watcher.stop()
            returned.signal()
        }
        #expect(returned.wait(timeout: .now() + 0.3) == .timedOut, "stop returned while the handler was still running")
        release.signal()
        #expect(returned.wait(timeout: .now() + 2) == .success)
    }

    @Test func removingTheRootIsReported() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let repo = try await fixture.repository()
        let side = fixture.root + "/side"
        try await fixture.run(["worktree", "add", "-q", "-b", "side", side], in: repo)
        try await settle()
        let log = BatchLog()
        let watcher = try ChangeWatcher(root: side, kind: .worktree) { log.record($0) }
        defer { watcher.stop() }

        try FileManager.default.removeItem(atPath: side)
        #expect(await log.wait(for: 1, within: .seconds(4)))
        #expect(log.entries.contains { $0.batch.rootChanged })
    }

    @Test func renamingTheRootIsReported() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let repo = try await fixture.repository()
        let side = fixture.root + "/side"
        try await fixture.run(["worktree", "add", "-q", "-b", "side", side], in: repo)
        try await settle()
        let log = BatchLog()
        let watcher = try ChangeWatcher(root: side, kind: .worktree) { log.record($0) }
        defer { watcher.stop() }

        #expect(rename(side, fixture.root + "/side moved") == 0)
        #expect(await log.wait(for: 1, within: .seconds(4)))
        #expect(log.entries.contains { $0.batch.rootChanged })
    }

    /// SPEC 10.2: WatchRoot holds a descriptor on each folder above the root, and a Dock-launched app starts
    /// with 256, so only a git directory's stream may take it.
    @Test func worktreeStreamsHoldNothingOpenOnTheFoldersAboveTheirRoot() async throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let deep = directory.path + "/a/b/c/d"
        try FileManager.default.createDirectory(atPath: deep, withIntermediateDirectories: true)

        let trees = try (0..<10).map { _ in try ChangeWatcher(root: deep, kind: .worktree) { _ in } }
        try await Task.sleep(for: .milliseconds(100))
        #expect(descriptors(inside: directory.path) == 0)

        let gitDirectory = try ChangeWatcher(root: deep, kind: .gitDirectory) { _ in }
        #expect(descriptors(inside: directory.path) > 0, "a git directory's stream should hold its root's path open")
        gitDirectory.stop()
        trees.forEach { $0.stop() }
    }

    @Test func adminFolderNamesMapBackToWorktreePaths() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let repo = try await fixture.repository()
        let spaced = fixture.root + "/wt one é"
        try await fixture.run(["worktree", "add", "-q", "-b", "one", spaced], in: repo)
        let twin = fixture.root + "/elsewhere/wt one é"
        try await fixture.run(["worktree", "add", "-q", "-b", "two", twin], in: repo)
        let gone = fixture.root + "/gone"
        try await fixture.run(["worktree", "add", "-q", "--detach", gone], in: repo)
        try FileManager.default.removeItem(atPath: gone)
        let relative = fixture.root + "/relative"
        try await fixture.run(["worktree", "add", "-q", "--relative-paths", "-b", "rel", relative], in: repo)
        let pointer = try String(contentsOfFile: repo + "/.git/worktrees/relative/gitdir", encoding: .utf8)
        #expect(!pointer.hasPrefix("/"))
        let repository = try await fixture.client.repository(containing: repo)

        let byID = repository.linkedWorktreePathsByAdminID()
        #expect(byID.count == 4)
        #expect(Set(byID.values) == [spaced, twin, gone, relative])
        #expect(byID["gone"] == gone)
        #expect(byID["relative"] == relative)
        #expect(byID.keys.allSatisfy { !$0.contains("/") })
    }

    @Test func textNormalizationOfPaths() {
        #expect(PathText.normalized("/a/b/../c/./d") == "/a/c/d")
        #expect(PathText.normalized("/a/b/c/worktrees/x/../../../../wt/.git") == "/a/wt/.git")
        #expect(PathText.normalized("/../x") == "/x")
        #expect(PathText.normalized("//a//b/") == "/a/b")
    }

    @Test func startRefusesWhatIsNotADirectory() throws {
        #expect(throws: WatchError.notADirectory("/nonexistent/pli-watch")) {
            try ChangeWatcher(root: "/nonexistent/pli-watch", kind: .worktree) { _ in }
        }
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let file = directory.path + "/file"
        try "x".write(toFile: file, atomically: true, encoding: .utf8)
        #expect(throws: WatchError.notADirectory(file)) {
            try ChangeWatcher(root: file, kind: .gitDirectory) { _ in }
        }
    }
}
