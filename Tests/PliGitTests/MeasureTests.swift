import Darwin
import Foundation
import Testing
@testable import PliGit

private let measureEnabled = ProcessInfo.processInfo.environment["PLI_MEASURE"] != nil

private func median(_ samples: [Duration]) -> Duration {
    let sorted = samples.sorted()
    return sorted.isEmpty ? .zero : sorted[sorted.count / 2]
}

private func milliseconds(_ duration: Duration) -> String {
    let (seconds, attoseconds) = duration.components
    let value = Double(seconds) * 1_000 + Double(attoseconds) / 1e15
    return String(format: "%.2f ms", value)
}

private func time(_ body: () async throws -> Void) async rethrows -> Duration {
    let clock = ContinuousClock()
    let start = clock.now
    try await body()
    return clock.now - start
}

private func cpuTime() -> Duration {
    var usage = rusage()
    getrusage(RUSAGE_SELF, &usage)
    let micros = (usage.ru_utime.tv_sec + usage.ru_stime.tv_sec) * 1_000_000
        + Int(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec)
    return .microseconds(micros)
}

/// Run with `PLI_MEASURE=1 swift test -c release --filter MeasureTests`. Prints, asserts nothing tight.
@Suite(.serialized, .enabled(if: measureEnabled && gitAvailable)) struct MeasureTests {
    @Test func spawnCostThroughTheResolvedBinaryAndTheShim() async throws {
        let runner = Runner()
        let git = try #require(testGit)
        for (label, path) in [("resolved", git), ("shim", "/usr/bin/git")] where FileCheck.isExecutableFile(path) {
            var samples: [Duration] = []
            for _ in 0..<60 {
                samples.append(try await time { _ = try await runner.run(Command(path, ["--version"])) })
            }
            print("measure: git --version through \(label) \(path): median \(milliseconds(median(samples)))")
        }
    }

    @Test func statusParserThroughput() throws {
        var records = ["# branch.oid \(oidA)", "# branch.head main", "# branch.upstream origin/main", "# branch.ab +1 -2"]
        for index in 0..<100_000 {
            records.append("1 .M N... \(modes) \(hashes) Sources/Module \(index % 97)/File \(index) é.swift")
        }
        let bytes = nulTerminated(records)
        var samples: [Duration] = []
        for _ in 0..<7 {
            let clock = ContinuousClock()
            let start = clock.now
            let status = try BranchStatus.parse(bytes)
            samples.append(clock.now - start)
            #expect(status.dirty.changedPaths == 100_000)
        }
        let best = median(samples)
        let megabytes = Double(bytes.count) / 1_048_576
        let (seconds, attoseconds) = best.components
        let elapsed = Double(seconds) + Double(attoseconds) / 1e18
        print("measure: status parse, 100,000 entries, \(String(format: "%.1f", megabytes)) MiB: median \(milliseconds(best)), \(String(format: "%.0f", megabytes / elapsed)) MiB/s")
    }

    @Test func readsOnATwoThousandFileRepository() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let repo = try await fixture.repository(remote: true)
        for index in 0..<2_000 { try fixture.write(repo + "/src/dir-\(index % 40)/file-\(index).txt", "\(index)\n") }
        try await fixture.run(["add", "-A"], in: repo)
        try await fixture.run(["commit", "-q", "-m", "files"], in: repo)
        try await fixture.run(["update-index", "-q", "--refresh"], in: repo)
        let tree = fixture.root + "/linked"
        try await fixture.run(["worktree", "add", "-q", "-b", "linked", tree], in: repo)
        for index in 0..<5 { try fixture.write(tree + "/new-\(index).txt") }
        let client = fixture.client

        var status: [Duration] = []
        var listing: [Duration] = []
        var refs: [Duration] = []
        var report: [Duration] = []
        for _ in 0..<15 {
            status.append(try await time { _ = try await client.status(of: repo) })
            listing.append(try await time { _ = try await client.repository(containing: repo) })
            refs.append(try await time { _ = try await client.branches(of: repo, base: "main") })
            report.append(try await time { _ = try await client.removalReport(forWorktreeAt: tree, inRepositoryAt: repo) })
        }
        print("measure: status, 2,000 files: median \(milliseconds(median(status)))")
        print("measure: repository (rev-parse and worktree list together): median \(milliseconds(median(listing)))")
        print("measure: for-each-ref with base counts: median \(milliseconds(median(refs)))")

        var racy: [Duration] = []
        for _ in 0..<9 { racy.append(try await time { _ = try await client.status(of: tree) }) }
        try await client.refreshIndex(at: tree)
        var repaired: [Duration] = []
        var repairedReport: [Duration] = []
        for _ in 0..<9 {
            repaired.append(try await time { _ = try await client.status(of: tree) })
            repairedReport.append(try await time { _ = try await client.removalReport(forWorktreeAt: tree, inRepositoryAt: repo) })
        }
        print("measure: removal report on a fresh linked worktree, 5 untracked files: median \(milliseconds(median(report)))")
        print("measure: status on that worktree, racy index: median \(milliseconds(median(racy))); after the birth refresh: \(milliseconds(median(repaired)))")
        print("measure: removal report after the birth refresh: median \(milliseconds(median(repairedReport)))")

        try fixture.write(repo + "/.gitignore", "node_modules/\nbuild/\n*.log\n")
        for index in 0..<40 {
            try fixture.write(repo + "/src/dir-\(index)/build/out.o")
            try fixture.write(repo + "/src/dir-\(index)/debug.log")
        }
        try fixture.write(repo + "/node_modules/pkg/index.js")
        var ignored: [Duration] = []
        var folders = 0
        for _ in 0..<15 { ignored.append(try await time { folders = try await client.ignoredDirectories(in: repo).count }) }
        print("measure: ignored folders a pattern matches, 2,000 files, \(folders) folders: median \(milliseconds(median(ignored)))")
    }

    @Test func watcherDeliveryAfterTheLastWriteAndIdleCost() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let repo = try await fixture.repository()
        try await Task.sleep(for: .milliseconds(400))
        let treeLog = BatchLog()
        let gitLog = BatchLog()
        let tree = try ChangeWatcher(root: repo, kind: .worktree) { treeLog.record($0) }
        let gitDirectory = try ChangeWatcher(root: repo + "/.git", kind: .gitDirectory) { gitLog.record($0) }
        defer {
            tree.stop()
            gitDirectory.stop()
        }

        var treeLatency: [Duration] = []
        var gitLatency: [Duration] = []
        for round in 0..<5 {
            for index in 0..<30 { try fixture.write(repo + "/round-\(round)/file-\(index).txt") }
            let lastTreeWrite = ContinuousClock.now
            _ = await treeLog.wait(for: round + 1, within: .seconds(5))
            if let entry = treeLog.entries.last { treeLatency.append(entry.at - lastTreeWrite) }

            try fixture.write(repo + "/.git/pli-measure", "\(round)\n")
            let lastGitWrite = ContinuousClock.now
            _ = await gitLog.wait(for: round + 1, within: .seconds(5))
            if let entry = gitLog.entries.last { gitLatency.append(entry.at - lastGitWrite) }
            try await Task.sleep(for: .milliseconds(200))
        }
        print("measure: worktree batch after the last write: median \(milliseconds(median(treeLatency)))")
        print("measure: git directory batch after the last write: median \(milliseconds(median(gitLatency)))")

        try await Task.sleep(for: .milliseconds(500))
        let batchesBefore = treeLog.count + gitLog.count
        let cpuBefore = cpuTime()
        try await Task.sleep(for: .seconds(5))
        let cpuAfter = cpuTime()
        print("measure: idle 5 s with two streams armed: \(treeLog.count + gitLog.count - batchesBefore) batches, process CPU \(milliseconds(cpuAfter - cpuBefore)), timers armed \(tree.hasPendingTimer || gitDirectory.hasPendingTimer)")
    }

    @Test func loginShellResolution() async {
        var samples: [Duration] = []
        var tools: ResolvedTools?
        for _ in 0..<3 {
            samples.append(await time { tools = await ToolResolver().resolve() })
        }
        print("measure: login shell resolution, cold each time: median \(milliseconds(median(samples))); git \(tools?.git ?? "none"), wt \(tools?.wt ?? "none"), source \(tools.map { "\($0.source)" } ?? "none")")
    }

}
