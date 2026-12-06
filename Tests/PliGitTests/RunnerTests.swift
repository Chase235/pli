import Darwin
import Foundation
import os
import Testing
@testable import PliGit

private let shellPath = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin"]

private func sh(_ script: String, timeout: Duration = .seconds(10)) -> Command {
    Command("/bin/sh", ["-c", script], environment: shellPath, timeout: timeout)
}

/// Pipes only, since the runner opens nothing else.
private func openPipeCount() -> Int {
    let bytes = proc_pidinfo(getpid(), PROC_PIDLISTFDS, 0, nil, 0)
    guard bytes > 0 else { return 0 }
    let capacity = Int(bytes) / MemoryLayout<proc_fdinfo>.stride + 256
    var list = [proc_fdinfo](repeating: proc_fdinfo(), count: capacity)
    let filled = list.withUnsafeMutableBytes { proc_pidinfo(getpid(), PROC_PIDLISTFDS, 0, $0.baseAddress, Int32($0.count)) }
    let count = max(0, Int(filled)) / MemoryLayout<proc_fdinfo>.stride
    return list.prefix(count).filter { $0.proc_fdtype == UInt32(PROX_FDTYPE_PIPE) }.count
}

@Suite struct RunnerTests {
    let runner = Runner()

    @Test func capturesOutputErrorAndExitCodeSeparately() async throws {
        let result = try await runner.run(sh("printf out; printf err >&2; exit 3"))
        #expect(result.status == .exited(3))
        #expect(!result.status.isSuccess)
        #expect(result.output == Array("out".utf8))
        #expect(result.errorOutput == Array("err".utf8))
        #expect(result.errorText == "err")
    }

    @Test func passesArgumentsVerbatim() async throws {
        let result = try await runner.run(Command("/usr/bin/printf", ["%s|", "a b", "é 🌊", "--x", "$HOME", ""]))
        #expect(result.status == .exited(0))
        #expect(String(decoding: result.output, as: UTF8.self) == "a b|é 🌊|--x|$HOME||")
    }

    @Test func environmentIsExactlyWhatWasGiven() async throws {
        let result = try await runner.run(Command("/usr/bin/env", environment: ["A": "1", "B": "two words", "C": ""]))
        let lines = String(decoding: result.output, as: UTF8.self).split(separator: "\n").map(String.init).sorted()
        #expect(lines == ["A=1", "B=two words", "C="])
    }

    @Test func standardInputIsEmpty() async throws {
        let result = try await runner.run(Command("/bin/cat"))
        #expect(result.status == .exited(0))
        #expect(result.output.isEmpty)
    }

    @Test func workingDirectory() async throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let result = try await runner.run(Command("/bin/pwd", ["-P"], workingDirectory: directory.path))
        #expect(String(decoding: result.output, as: UTF8.self) == directory.path + "\n")
    }

    @Test func missingWorkingDirectoryFailsToSpawn() async {
        let error = await #expect(throws: RunError.self) {
            try await runner.run(Command("/bin/pwd", workingDirectory: "/nonexistent/pli/dir"))
        }
        #expect(error == .spawnFailed(executable: "/bin/pwd", errno: ENOENT))
    }

    @Test func reportsTheSignalThatEndedTheProcess() async throws {
        let result = try await runner.run(sh("kill -9 $$"))
        #expect(result.status == .signaled(SIGKILL))
    }

    @Test func missingExecutableFailsToSpawn() async {
        let error = await #expect(throws: RunError.self) {
            try await runner.run(Command("/nonexistent/pli-tool"))
        }
        #expect(error == .spawnFailed(executable: "/nonexistent/pli-tool", errno: ENOENT))
    }

    @Test(arguments: [
        Command("git"),
        Command(""),
        Command("/bin/echo", ["a\0b"]),
        Command("/bin/echo\0x"),
        Command("/usr/bin/env", environment: ["A=B": "1"]),
        Command("/usr/bin/env", environment: ["": "1"]),
        Command("/usr/bin/env", environment: ["A": "1\0"]),
        Command("/bin/pwd", workingDirectory: "relative"),
        Command("/bin/echo", outputLimit: -1),
    ])
    func invalidCommandsAreRejectedBeforeSpawning(command: Command) async {
        let error = await #expect(throws: RunError.self) { try await runner.run(command) }
        guard case .invalidCommand = error else {
            Issue.record("expected invalidCommand, got \(String(describing: error))")
            return
        }
    }

    @Test func largeOutputOnBothStreamsDoesNotDeadlock() async throws {
        let result = try await runner.run(sh(
            "dd if=/dev/zero bs=1048576 count=4 2>/dev/null; dd if=/dev/zero bs=65536 count=2 1>&2 2>/dev/null"
        ))
        #expect(result.status == .exited(0))
        #expect(result.output.count == 4 << 20)
    }

    @Test func streamedOutputArrivesWholeAndInOrderAndIsNotKept() async throws {
        let received = OSAllocatedUnfairLock(initialState: [UInt8]())
        var command = sh("seq 1 200000")
        command.outputLimit = 1024
        let result = try await runner.run(command, streamingOutput: { piece in
            let bytes = Array(piece)
            received.withLock { $0.append(contentsOf: bytes) }
        })
        #expect(result.status == .exited(0))
        #expect(result.output.isEmpty)
        let expected = (1...200_000).map(String.init).joined(separator: "\n") + "\n"
        #expect(received.withLock { $0 } == Array(expected.utf8))
    }

    @Test func outputPastTheLimitStopsTheProcess() async {
        let clock = ContinuousClock()
        let start = clock.now
        let error = await #expect(throws: RunError.self) {
            try await runner.run(Command("/usr/bin/yes", outputLimit: 64 << 10))
        }
        #expect(error == .outputTooLarge(limit: 64 << 10))
        #expect(clock.now - start < .seconds(3))
    }

    @Test func errorOutputPastItsLimitIsTruncated() async throws {
        var command = sh("dd if=/dev/zero bs=1024 count=200 1>&2 2>/dev/null; printf done")
        command.errorLimit = 1024
        let result = try await runner.run(command)
        #expect(result.status == .exited(0))
        #expect(result.errorOutput.count == 1024)
        #expect(result.output == Array("done".utf8))
    }

    @Test func timeoutKillsTheWholeProcessGroup() async throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let pidFile = directory.path + "/pid"
        let clock = ContinuousClock()
        let start = clock.now
        let error = await #expect(throws: RunError.self) {
            try await runner.run(sh("sleep 30 & echo $! > '\(pidFile)'; wait", timeout: .milliseconds(300)))
        }
        #expect(error == .timedOut(.milliseconds(300)))
        #expect(clock.now - start < .seconds(3))

        let text = try String(contentsOfFile: pidFile, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
        let grandchild = try #require(pid_t(text))
        var alive = true
        for _ in 0..<50 where alive {
            alive = kill(grandchild, 0) == 0
            if alive { try await Task.sleep(for: .milliseconds(20)) }
        }
        #expect(!alive)
    }

    @Test func aChildThatIgnoresTerminationIsKilled() async {
        var command = sh("trap '' TERM; sleep 30", timeout: .milliseconds(200))
        command.killGrace = .milliseconds(200)
        let clock = ContinuousClock()
        let start = clock.now
        let error = await #expect(throws: RunError.self) { try await runner.run(command) }
        #expect(error == .timedOut(.milliseconds(200)))
        #expect(clock.now - start < .seconds(3))
    }

    @Test func cancellationTerminatesTheProcess() async {
        let clock = ContinuousClock()
        let start = clock.now
        let task = Task { try await runner.run(sh("sleep 30")) }
        try? await Task.sleep(for: .milliseconds(150))
        task.cancel()
        let result = await task.result
        #expect(clock.now - start < .seconds(3))
        guard case .failure(let error) = result else {
            Issue.record("expected cancellation")
            return
        }
        #expect(error as? RunError == .cancelled)
    }

    @Test func aCancelledTaskNeverSpawns() async throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let marker = directory.path + "/marker"
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await runner.run(sh("touch '\(marker)'"))
        }
        let result = await task.result
        guard case .failure(let error) = result else {
            Issue.record("expected cancellation")
            return
        }
        #expect(error as? RunError == .cancelled)
        try await Task.sleep(for: .milliseconds(100))
        #expect(!FileManager.default.fileExists(atPath: marker))
    }

    @Test func aGrandchildHoldingThePipeDoesNotDelayCompletion() async throws {
        let clock = ContinuousClock()
        let start = clock.now
        let result = try await runner.run(sh("sleep 2 & echo hi"))
        #expect(clock.now - start < .milliseconds(1500))
        #expect(result.output == Array("hi\n".utf8))
    }

    @Test func childInheritsOnlyTheThreeStandardDescriptors() async throws {
        let opened = open("/dev/null", O_RDONLY)
        let stray = fcntl(opened, F_DUPFD, 200)
        close(opened)
        #expect(stray >= 200)
        defer { close(stray) }
        let result = try await runner.run(sh("ls /dev/fd"))
        let listed = Set(String(decoding: result.output, as: UTF8.self).split(separator: "\n").compactMap { Int32($0) })
        #expect(listed.isSuperset(of: [0, 1, 2]))
        #expect(!listed.contains(stray))
    }

    @Test func concurrentRunsKeepTheirOwnOutput() async throws {
        let runner = self.runner
        try await withThrowingTaskGroup(of: (Int, [UInt8]).self) { group in
            for index in 0..<24 {
                group.addTask { (index, try await runner.run(Command("/bin/echo", ["run \(index)"])).output) }
            }
            for try await (index, output) in group {
                #expect(output == Array("run \(index)\n".utf8))
            }
        }
    }

    @Test func aLimitedRunnerQueuesRunsBeyondItsWidth() async throws {
        let limited = Runner(maxConcurrent: 2)
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let log = directory.path + "/log"
        let script = "echo start >> '\(log)'; sleep 0.3; echo end >> '\(log)'"
        let clock = ContinuousClock()
        let start = clock.now
        try await withThrowingTaskGroup(of: Void.self) { group in
            for _ in 0..<6 { group.addTask { _ = try await limited.run(sh(script)) } }
            try await group.waitForAll()
        }
        #expect(clock.now - start >= .milliseconds(850))

        var running = 0
        var widest = 0
        for line in try String(contentsOfFile: log, encoding: .utf8).split(separator: "\n") {
            running += line == "start" ? 1 : -1
            widest = max(widest, running)
        }
        #expect(widest == 2)
    }

    @Test func aRunWaitingForASlotCanBeCancelled() async throws {
        let limited = Runner(maxConcurrent: 1)
        let holder = Task { try await limited.run(sh("sleep 5")) }
        try await Task.sleep(for: .milliseconds(100))
        let clock = ContinuousClock()
        let start = clock.now
        let waiter = Task { try await limited.run(Command("/bin/echo", ["late"])) }
        try await Task.sleep(for: .milliseconds(100))
        waiter.cancel()
        let waited = await waiter.result
        #expect(clock.now - start < .seconds(2))
        if case .failure(let error) = waited {
            #expect(error as? RunError == .cancelled)
        } else {
            Issue.record("expected the waiting run to be cancelled")
        }
        holder.cancel()
        _ = await holder.result

        let after = try await limited.run(Command("/bin/echo", ["free"]))
        #expect(after.output == Array("free\n".utf8))
    }

    @MainActor @Test func runsFromTheMainActorWithoutBlockingIt() async throws {
        let result = try await runner.run(Command("/bin/echo", ["main"]))
        #expect(result.output == Array("main\n".utf8))
    }
}

/// The kernel's handle for each pipe end `pid` holds, which names the same end in every process holding it.
private func pipeHandles(of pid: pid_t) -> [UInt64] {
    let bytes = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
    guard bytes > 0 else { return [] }
    var list = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(bytes) / MemoryLayout<proc_fdinfo>.stride + 256)
    let filled = list.withUnsafeMutableBytes { proc_pidinfo(pid, PROC_PIDLISTFDS, 0, $0.baseAddress, Int32($0.count)) }
    return list.prefix(max(0, Int(filled)) / MemoryLayout<proc_fdinfo>.stride).compactMap { entry in
        guard entry.proc_fdtype == UInt32(PROX_FDTYPE_PIPE) else { return nil }
        var info = pipe_fdinfo()
        let size = Int32(MemoryLayout<pipe_fdinfo>.size)
        return proc_pidfdinfo(pid, entry.proc_fd, PROC_PIDFDPIPEINFO, &info, size) == size ? info.pipeinfo.pipe_handle : nil
    }
}

/// Spawns sleep back to back the way SPEC 6.2 spawns a helper, with POSIX_SPAWN_SETSID alone, and counts the
/// pipe ends each one inherited beyond `known`. A child held by POSIX_SPAWN_START_SUSPENDED ignores SIGKILL.
private final class HelperSpawnProbe: @unchecked Sendable {
    private let known: Set<UInt64>
    private let stopping = OSAllocatedUnfairLock(initialState: false)
    private let finished = DispatchSemaphore(value: 0)
    private var spawned = 0
    private var inherited = 0

    init(known: Set<UInt64>) {
        self.known = known
    }

    func start() {
        Thread { self.loop() }.start()
    }

    func stop() -> (spawned: Int, inherited: Int) {
        stopping.withLock { $0 = true }
        finished.wait()
        return (spawned, inherited)
    }

    private func loop() {
        var attributes: posix_spawnattr_t?
        posix_spawnattr_init(&attributes)
        posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETSID))
        let argv: [UnsafeMutablePointer<CChar>?] = [strdup("/bin/sleep"), strdup("30"), nil]
        let envp: [UnsafeMutablePointer<CChar>?] = [nil]
        while !stopping.withLock({ $0 }) {
            var pid: pid_t = 0
            guard posix_spawn(&pid, "/bin/sleep", nil, &attributes, argv, envp) == 0 else { continue }
            spawned += 1
            inherited += Set(pipeHandles(of: pid)).subtracting(known).count
            kill(pid, SIGKILL)
            var status: Int32 = 0
            while waitpid(pid, &status, 0) == -1, errno == EINTR {}
        }
        posix_spawnattr_destroy(&attributes)
        argv.forEach { free($0) }
        finished.signal()
    }
}

private let pipeTwoExists = ProcessInfo.processInfo.isOperatingSystemAtLeast(OperatingSystemVersion(majorVersion: 27, minorVersion: 0, patchVersion: 0))

/// Each test runs in a process of its own, where no other suite opens descriptors.
@Suite struct RunnerDescriptorTests {
    /// SPEC 6.2 spawns pli-helper with POSIX_SPAWN_SETSID alone, so a helper takes every descriptor that lacks
    /// close-on-exec at that instant, and would hold a git run's pipe open for its whole life.
    /// An app might ignore SIGCHLD so exited helpers never linger, and the kernel then discards every child's
    /// status. A run that spawned anyway, a git write among them, could never say whether it worked.
    @Test func aRunRefusesToSpawnWhileChildStatusIsDiscarded() async {
        await #expect(processExitsWith: .success) {
            let directory = try TemporaryDirectory()
            let marker = directory.path + "/ran"
            let touch = Command("/usr/bin/touch", [marker], timeout: .seconds(3))
            var discarding = sigaction()
            discarding.__sigaction_u.__sa_handler = SIG_DFL
            discarding.sa_flags = SA_NOCLDWAIT
            for disposition in [0, 1] {
                if disposition == 0 { signal(SIGCHLD, SIG_IGN) } else { sigaction(SIGCHLD, &discarding, nil) }
                do {
                    _ = try await Runner().run(touch)
                    exit(2)
                } catch {
                    if error as? RunError != .reapingDisabled || FileManager.default.fileExists(atPath: marker) { exit(3) }
                }
                signal(SIGCHLD, SIG_DFL)
            }
            _ = try await Runner().run(touch)
            exit(FileManager.default.fileExists(atPath: marker) ? 0 : 4)
        }
    }

    /// Suites beside this one open and close pipes of their own, which once hid a real leak of 150, so the count
    /// is taken alone and must not move at all. The exit code carries the growth, or 126 for a fall.
    @Test func manyRunsLeakNoDescriptors() async {
        await #expect(processExitsWith: .success) {
            let runner = Runner()
            _ = try await runner.run(Command("/usr/bin/true"))
            let before = openPipeCount()
            for _ in 0..<150 {
                _ = try await runner.run(Command("/usr/bin/true"))
                _ = try? await runner.run(Command("/nonexistent/pli-tool"))
            }
            for _ in 0..<5 { _ = try? await runner.run(sh("sleep 5", timeout: .milliseconds(30))) }
            let grown = openPipeCount() - before
            exit(grown < 0 ? 126 : Int32(min(grown, 125)))
        }
    }

    /// The exit code carries how many spawns took a pipe, or 126 when none ran.
    @Test(.enabled(if: pipeTwoExists)) func aSpawnOnAnotherThreadNeverInheritsARunnersPipe() async {
        await #expect(processExitsWith: .success) {
            let probe = HelperSpawnProbe(known: Set(pipeHandles(of: getpid())))
            probe.start()
            let runner = Runner()
            for _ in 0..<600 { _ = try? await runner.run(Command("/usr/bin/true")) }
            let (spawned, inherited) = probe.stop()
            exit(spawned == 0 ? 126 : Int32(min(inherited, 125)))
        }
    }
}

struct TemporaryDirectory {
    let path: String

    init() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("pli-git-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        guard let resolved = realpath(base.path, nil) else { throw CocoaError(.fileNoSuchFile) }
        defer { free(resolved) }
        path = String(cString: resolved)
    }

    func remove() {
        try? FileManager.default.removeItem(atPath: path)
    }
}
