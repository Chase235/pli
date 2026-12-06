import Darwin
import Foundation
import os
import PliProtocol
import Testing
@testable import PliHelperCore

private let size = TerminalSize(columns: 80, rows: 24, cellWidth: 8, cellHeight: 16) ?? TerminalSize(columns: 1, rows: 1)!

private func spawn(
    _ arguments: [String], environment: [String] = ["PATH=/usr/bin:/bin"], directory: String = "/", size: TerminalSize = size
) throws(SpawnError) -> PTYChild {
    try PTY.spawn(PTYRequest(
        executable: arguments[0], arguments: arguments, environment: environment, directory: directory, size: size))
}

/// Runs `arguments` to the end in a PTY and returns its output and wait status.
private func run(_ arguments: [String], environment: [String] = ["PATH=/usr/bin:/bin"], directory: String = "/") throws -> (String, Int32) {
    let child = try spawn(arguments, environment: environment, directory: directory)
    defer { close(child.master) }
    let reader = MasterReader(child.master)
    reader.read(until: { _ in false }, timeout: 3)
    let status = try #require(reap(child.pid))
    return (reader.text, status)
}

@Suite struct SpawnTests {
    @Test func runsAProgramWithThePTYAsItsTerminalAtTheGivenSize() throws {
        let (output, status) = try run(["/bin/sh", "-c", "tty; stty size; echo done"])
        #expect(exitCode(status) == 0)
        #expect(output.contains("/dev/ttys"))
        #expect(output.contains("24 80"))
        #expect(output.contains("done"))
    }

    @Test func theChildLeadsItsOwnSessionWithThePTYInFront() throws {
        let child = try spawn(["/bin/sleep", "10"])
        defer {
            kill(child.pid, SIGKILL)
            close(child.master)
            _ = reap(child.pid)
        }
        #expect(getsid(child.pid) == child.pid)
        #expect(getpgid(child.pid) == child.pid)
        #expect(tcgetpgrp(child.master) == child.pid)
    }

    /// Opens of `/dev/ptmx` that race fail about once in a hundred on macOS 27 without a retry. Real threads race;
    /// the cooperative pool is too narrow to.
    @Test func manySessionsStartingAtOnceAllGetATerminal() throws {
        let failures = OSAllocatedUnfairLock(initialState: [SpawnError]())
        let group = DispatchGroup()
        for _ in 0 ..< 40 {
            group.enter()
            let thread = Thread {
                for _ in 0 ..< 10 {
                    do throws(SpawnError) {
                        let child = try spawn(["/usr/bin/true"])
                        close(child.master)
                        _ = reap(child.pid)
                    } catch {
                        failures.withLock { $0.append(error) }
                    }
                }
                group.leave()
            }
            thread.start()
        }
        group.wait()
        #expect(failures.withLock { $0 }.isEmpty, "\(failures.withLock { $0 })")
    }

    @Test func theMasterIsNonBlockingAndClosedOnExec() throws {
        let child = try spawn(["/bin/sleep", "10"])
        defer {
            kill(child.pid, SIGKILL)
            close(child.master)
            _ = reap(child.pid)
        }
        #expect(fcntl(child.master, F_GETFL) & O_NONBLOCK != 0)
        #expect(fcntl(child.master, F_GETFD) & FD_CLOEXEC != 0)
    }

    @Test func utf8InputModeIsOn() throws {
        let (output, _) = try run(["/bin/stty", "-a"])
        #expect(output.contains(" iutf8"))
        #expect(!output.contains("-iutf8"))
    }

    @Test func passesTheEnvironmentExactly() throws {
        let (output, _) = try run(["/usr/bin/env"], environment: ["A=1", "B=two words", "C=ünï"])
        let lines = output.split(whereSeparator: \.isNewline).map(String.init)
        #expect(lines == ["A=1", "B=two words", "C=ünï"])
    }

    @Test func startsInTheGivenDirectory() throws {
        let scratch = try TestPaths.scratch("dir")
        defer { TestPaths.remove(scratch) }
        let directory = scratch + "/a dir 'q' \"dq\" ü"
        try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        let (output, _) = try run(["/bin/pwd", "-P"], directory: directory)
        #expect(output.trimmingCharacters(in: .whitespacesAndNewlines) == directory)
    }

    @Test func whatTheParentIgnoresIsDefaultInTheChild() throws {
        let previous = signal(SIGPIPE, SIG_IGN)
        defer { signal(SIGPIPE, previous) }
        let (output, status) = try run(["/bin/sh", "-c", "kill -PIPE $$; echo survived"])
        #expect(terminatingSignal(status) == SIGPIPE)
        #expect(!output.contains("survived"))
    }

    @Test func whatTheSpawningThreadBlocksIsUnblockedInTheChild() throws {
        var blocked = sigset_t()
        var previous = sigset_t()
        sigemptyset(&blocked)
        sigaddset(&blocked, SIGUSR1)
        pthread_sigmask(SIG_BLOCK, &blocked, &previous)
        defer { pthread_sigmask(SIG_SETMASK, &previous, nil) }
        let (output, status) = try run(["/bin/sh", "-c", "kill -USR1 $$; echo survived"])
        #expect(terminatingSignal(status) == SIGUSR1)
        #expect(!output.contains("survived"))
    }

    @Test func closesEveryDescriptorButTheStandardStreams() throws {
        var made: [Int32] = [-1, -1]
        try #require(pipe(&made) == 0)
        let leaked = made.map { fcntl($0, F_DUPFD, 200) }
        made.forEach { close($0) }
        defer { leaked.forEach { close($0) } }
        try #require(leaked.allSatisfy { $0 >= 200 })
        let (output, _) = try run(["/bin/ls", "-1", "/dev/fd"])
        let open = Set(output.split(whereSeparator: \.isNewline).compactMap { Int32($0) })
        #expect(open.contains(0) && open.contains(1) && open.contains(2))
        #expect(open.allSatisfy { $0 < 8 })
        #expect(open.isDisjoint(with: leaked))
    }

    @Test func aMissingProgramIsReportedFromTheChild() {
        #expect(throws: SpawnError.failed(.exec, errno: ENOENT)) { _ = try spawn(["/nonexistent/program"]) }
    }

    @Test func aMissingDirectoryIsReportedFromTheChild() {
        #expect(throws: SpawnError.failed(.directory, errno: ENOENT)) {
            _ = try spawn(["/bin/echo", "x"], directory: "/nonexistent/directory")
        }
    }

    @Test(arguments: [
        PTYRequest(executable: "relative", arguments: ["relative"], environment: [], directory: "/", size: size),
        PTYRequest(executable: "/bin/echo", arguments: [], environment: [], directory: "/", size: size),
        PTYRequest(executable: "/bin/echo", arguments: ["/bin/echo", "a\u{0}b"], environment: [], directory: "/", size: size),
        PTYRequest(executable: "/bin/echo", arguments: ["/bin/echo"], environment: ["NOEQUALS"], directory: "/", size: size),
        PTYRequest(executable: "/bin/echo", arguments: ["/bin/echo"], environment: ["A=\u{0}"], directory: "/", size: size),
        PTYRequest(executable: "/bin/echo", arguments: ["/bin/echo"], environment: [], directory: "relative", size: size),
    ])
    func refusesARequestItCannotPassToExec(_ request: PTYRequest) {
        #expect(throws: SpawnError.self) { _ = try PTY.spawn(request) }
    }

    @Test func kqueueSeesOutputOnTheMaster() throws {
        let child = try spawn(["/bin/sh", "-c", "sleep 0.2; echo ready; sleep 5"])
        defer {
            kill(child.pid, SIGKILL)
            // A child cannot finish exiting while its last output sits unread in the PTY.
            close(child.master)
            _ = reap(child.pid)
        }
        let queue = kqueue()
        defer { close(queue) }
        var change = kevent(ident: UInt(child.master), filter: Int16(EVFILT_READ), flags: UInt16(EV_ADD), fflags: 0, data: 0, udata: nil)
        var event = kevent()
        var wait = timespec(tv_sec: 5, tv_nsec: 0)
        #expect(kevent(queue, &change, 1, &event, 1, &wait) == 1)
        #expect(event.ident == UInt(child.master))
        #expect(event.filter == Int16(EVFILT_READ))
    }
}
