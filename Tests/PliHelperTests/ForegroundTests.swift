import Darwin
import Foundation
import PliProtocol
import Testing
@testable import PliHelperCore

private let size = TerminalSize(columns: 80, rows: 24) ?? TerminalSize(columns: 1, rows: 1)!

private func spawn(_ arguments: [String]) throws -> PTYChild {
    try PTY.spawn(PTYRequest(
        executable: arguments[0], arguments: arguments, environment: ["PATH=/usr/bin:/bin", "HOME=/tmp", "PS1=$ "],
        directory: "/", size: size))
}

private func end(_ child: PTYChild) {
    kill(-child.pid, SIGKILL)
    kill(child.pid, SIGKILL)
    close(child.master)
    _ = reap(child.pid)
}

/// Probes until `done` holds or the deadline passes. Tests may poll; the helper probes only on events.
private func probe(_ child: PTYChild, until done: (Foreground?) -> Bool) -> Foreground? {
    var probe = ForegroundProbe(master: child.master, shell: child.pid)
    let deadline = Date().addingTimeInterval(5)
    var last = probe.read()
    while !done(last), Date() < deadline {
        usleep(20_000)
        last = probe.read()
    }
    return last
}

@Suite struct ForegroundTests {
    @Test func aChildOfAShellWithoutJobControlIsInFront() throws {
        let child = try spawn(["/bin/sh", "-c", "/bin/sleep 5; true"])
        defer { end(child) }
        let found = probe(child) { $0?.name == "sleep" }
        #expect(found?.name == "sleep")
        #expect(found?.pid != nil && found?.pid != child.pid)
    }

    @Test func aJobInItsOwnGroupIsInFront() throws {
        let child = try spawn(["/bin/bash", "--noprofile", "--norc", "-i"])
        defer { end(child) }
        let reader = MasterReader(child.master)
        #expect(reader.read(untilContains: "$ "))
        _ = "sleep 5\n".withCString { write(child.master, $0, 8) }
        let found = probe(child) { $0?.name == "sleep" }
        #expect(found?.name == "sleep")
        #expect(found.flatMap(\.pid).map { getpgid($0) == $0 } == true)
    }

    @Test func anIdleShellIsTheShell() throws {
        let child = try spawn(["/bin/bash", "--noprofile", "--norc", "-i"])
        defer { end(child) }
        let reader = MasterReader(child.master)
        #expect(reader.read(untilContains: "$ "))
        let found = probe(child) { $0 == Foreground.shell }
        #expect(found == Foreground.shell)
    }

    @Test func aProgramThatIsItselfTheSessionLeaderCountsAsTheShell() throws {
        let child = try spawn(["/bin/sleep", "5"])
        defer { end(child) }
        #expect(probe(child) { $0 == Foreground.shell } == Foreground.shell)
    }

    @Test func aTerminalWhoseSessionEndedHasNoForeground() throws {
        let child = try spawn(["/bin/sleep", "5"])
        defer { close(child.master) }
        kill(child.pid, SIGKILL)
        _ = reap(child.pid)
        var probe = ForegroundProbe(master: child.master, shell: child.pid)
        #expect(probe.read() == nil)
    }
}
