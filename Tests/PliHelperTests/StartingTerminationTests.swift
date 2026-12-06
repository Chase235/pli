import Darwin
import Foundation
import PliProtocol
import Testing
@testable import PliHelperCore

/// Whether the kernel has `pid` ignoring `signal`, which shows how far a helper's start has got.
private func ignores(_ pid: pid_t, _ signal: Int32) -> Bool {
    var info = kinfo_proc()
    var size = MemoryLayout<kinfo_proc>.stride
    var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
    guard sysctl(&mib, 4, &info, &size, nil, 0) == 0, size > 0 else { return false }
    return info.kp_proc.p_sigignore & (1 << UInt32(signal - 1)) != 0
}

private func waitUntil(timeout: Double = 10, _ condition: () -> Bool) -> Bool {
    let deadline = Date().addingTimeInterval(timeout)
    while !condition() {
        if Date() >= deadline { return false }
        usleep(2_000)
    }
    return true
}

/// The app ends a helper that has not answered yet with SIGTERM (SPEC 6.4), so one that arrives at any point in the
/// helper's start must end it, and no session may run on without a leaf.
@Suite(.serialized, .timeLimit(.minutes(2))) struct StartingTerminationTests {
    private struct Files {
        let socket: String
        let info: String
        let log: String

        init(_ session: SessionID) throws {
            let runtime = TestPaths.runtime
            socket = try runtime.socketPath(for: session)
            info = runtime.infoPath(for: session)
            log = runtime.path + "/" + session.short + ".log"
        }

        var left: [String] {
            [socket, info, log].filter { path in
                var info = stat()
                return lstat(path, &info) == 0
            }
        }

        func remove() {
            for path in [socket, info, log] { unlink(path) }
        }
    }

    private func spec(home: String) -> LaunchSpec {
        LaunchSpec(session: SessionID(), kind: .shell, worktree: home, size: .standard, environment: RunningHelper.environment(home: home))
    }

    private func start() throws -> ChildProgram {
        try ChildProgram(ChildProgram.products + "/pli-helper", [], environment: [:], newSession: true)
    }

    @Test func aHelperToldToEndWhileItWaitsForItsSpecNeverStarts() throws {
        let home = try TestPaths.scratch("term")
        defer { TestPaths.remove(home) }
        let spec = spec(home: home)
        let files = try Files(spec.session)
        defer { files.remove() }
        let program = try start()
        // It ignores SIGHUP once it has set itself up, and then waits on standard input, which holds nothing yet.
        #expect(waitUntil { ignores(program.pid, SIGHUP) })
        usleep(100_000)
        program.signal(SIGTERM)
        _ = fcntl(program.input, F_SETNOSIGPIPE, 1)
        program.write(try spec.encoded())
        program.closeInput()
        #expect(program.wait(timeout: 5) != nil, "the helper started the session it was told to end")
        #expect(files.left.isEmpty, "\(files.left)")
    }

    @Test func aHelperToldToEndPartWayThroughItsStartEndsItsSession() throws {
        let home = try TestPaths.scratch("term")
        defer { TestPaths.remove(home) }
        let spec = spec(home: home)
        let files = try Files(spec.session)
        defer { files.remove() }
        // The helper opens its log early in its start, before it listens, and opening a FIFO for writing waits for a
        // reader, which holds the helper there.
        try #require(mkfifo(files.log, 0o600) == 0)
        let program = try start()
        program.write(try spec.encoded())
        program.closeInput()
        #expect(waitUntil { ignores(program.pid, SIGTERM) })
        usleep(100_000)
        program.signal(SIGTERM)
        let reader = open(files.log, O_RDONLY | O_NONBLOCK)
        try #require(reader >= 0)
        defer { close(reader) }
        let status = program.wait(timeout: 10)
        #expect(status.flatMap(exitCode) == 0, "the helper ran on after SIGTERM: \(String(describing: status))")
        #expect(files.left.isEmpty, "\(files.left)")
    }
}
