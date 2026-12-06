import Darwin
import Foundation
import PliClient
import PliProtocol
import PliTerminal
import Testing
@testable import PliHelperCore

/// A screen rebuilt from what a client received: a snapshot, then the output after it.
private func screen(from client: TestClient, size: TerminalSize) throws -> Terminal {
    let terminal = try Terminal(columns: Int(size.columns), rows: Int(size.rows), scrollbackLimitBytes: 10 << 20)
    let snapshot = try #require(client.snapshots.last)
    if snapshot.format == .vtReplay {
        terminal.write(snapshot.data)
    }
    return terminal
}

@Suite(.timeLimit(.minutes(2))) struct HelperSessionTests {
    @Test func attachWriteReadDetachAndResumeInsideTheRing() throws {
        let home = try TestPaths.scratch("home")
        defer { TestPaths.remove(home) }
        let helper = try RunningHelper.shell(home: home)
        defer { helper.end() }
        #expect(helper.waitUntilReady())

        let first = try TestClient(helper, role: .interactive)
        try first.attach()
        let state = try #require(first.states.first)
        #expect(state.session == helper.spec.session)
        #expect(state.size == TerminalSize.standard)
        #expect(first.snapshots.count == 1)
        let typed = try first.type("echo one-$((1+1))\n")
        #expect(try first.pump(untilText: "one-2"))
        #expect(try first.pump(until: { $0.acks.contains(typed) }))
        let held = try #require(first.outputEnd)
        first.close()

        let second = try TestClient(helper, role: .interactive)
        try second.attach(output: false)
        try second.type("echo two-$((2+2))\n")
        let watcher = try TestClient(helper, role: .viewer)
        try watcher.attach()
        #expect(try watcher.pump(until: { ($0.snapshots.last.map { String(decoding: $0.data, as: UTF8.self) } ?? "").contains("two-4") || $0.text.contains("two-4") }))
        second.close()
        watcher.close()

        let back = try TestClient(helper, role: .viewer)
        try back.attach(resume: OutputPosition(epoch: state.stamp.epoch, offset: held))
        #expect(try back.pump(untilText: "two-4"))
        #expect(back.snapshots.isEmpty)
        #expect(back.outputStart == held)
        back.close()
    }

    @Test func resumingOutsideTheRingOrFromAnotherEpochGetsASnapshot() throws {
        let home = try TestPaths.scratch("home")
        defer { TestPaths.remove(home) }
        let helper = try RunningHelper.shell(home: home)
        defer { helper.end() }
        #expect(helper.waitUntilReady())

        let first = try TestClient(helper, role: .interactive)
        try first.attach()
        try first.type("echo mark-$((3*3))\n")
        #expect(try first.pump(untilText: "mark-9"))
        let held = try #require(first.outputEnd)
        let epoch = try #require(first.states.first).stamp.epoch
        first.close()

        let writer = try TestClient(helper, role: .interactive)
        try writer.attach()
        try writer.type("head -c 400000 /dev/zero | tr '\\0' z; echo; echo past-$((4*4))\n")
        #expect(try writer.pump(untilText: "past-16", timeout: 30))
        writer.close()

        let late = try TestClient(helper, role: .viewer)
        try late.attach(resume: OutputPosition(epoch: epoch, offset: held))
        #expect(late.snapshots.count == 1)
        let restored = try screen(from: late, size: .standard)
        #expect(try restored.screenText().contains("past-16"))
        late.close()

        let stranger = try TestClient(helper, role: .viewer)
        try stranger.attach(resume: OutputPosition(epoch: Epoch(), offset: try #require(late.snapshots.first).offset))
        #expect(stranger.snapshots.count == 1)
        stranger.close()
    }

    @Test func aResumeFromBeforeAResizeGetsASnapshotOfTheScreenAsItIs() throws {
        let home = try TestPaths.scratch("home")
        defer { TestPaths.remove(home) }
        let helper = try RunningHelper.shell(home: home)
        defer { helper.end() }
        #expect(helper.waitUntilReady())
        let narrow = try #require(TerminalSize(columns: 40, rows: 24, cellWidth: 8, cellHeight: 16))

        let away = try TestClient(helper, role: .viewer)
        try away.attach()
        let owner = try TestClient(helper, role: .interactive)
        try owner.attach()
        try owner.type("echo before-$((1+1))\n")
        #expect(try away.pump(untilText: "before-2"))
        try away.drain(for: 0.2)
        let epoch = try #require(away.states.first).stamp.epoch
        let held = try #require(away.outputEnd)
        away.close()

        try owner.type("echo between-$((5+5)) and enough text to wrap once at forty columns\n")
        #expect(try owner.pump(untilText: "between-10 and"))
        try owner.drain(for: 0.2)
        try owner.send(.resize(narrow))
        try owner.type("echo after-$((2+2)) and enough text to wrap at forty columns\n")
        #expect(try owner.pump(untilText: "after-4 and"))
        try owner.drain(for: 0.2)

        let back = try TestClient(helper, role: .viewer)
        try back.attach(resume: OutputPosition(epoch: epoch, offset: held))
        try back.drain(for: 0.2)
        #expect(back.snapshots.count == 1, "\(back.log.prefix(4))")
        let fresh = try TestClient(helper, role: .viewer)
        try fresh.attach()
        let restored = try screen(from: back, size: narrow)
        #expect(try restored.screenText() == screen(from: fresh, size: narrow).screenText())
        #expect(try restored.screenText().contains("after-4"))
    }

    @Test func aResumeFromAfterTheLastResizeStillGetsOnlyTheGap() throws {
        let home = try TestPaths.scratch("home")
        defer { TestPaths.remove(home) }
        let helper = try RunningHelper.shell(home: home)
        defer { helper.end() }
        #expect(helper.waitUntilReady())
        let narrow = try #require(TerminalSize(columns: 40, rows: 24, cellWidth: 8, cellHeight: 16))

        let owner = try TestClient(helper, role: .interactive)
        try owner.attach()
        try owner.send(.resize(narrow))
        try owner.type("echo resized-$((3+3))\n")
        #expect(try owner.pump(untilText: "resized-6"))
        try owner.drain(for: 0.2)

        let away = try TestClient(helper, role: .viewer)
        try away.attach()
        try away.drain(for: 0.2)
        let epoch = try #require(away.states.first).stamp.epoch
        let held = try #require(away.snapshots.first).offset + UInt64(away.output.count)
        away.close()
        try owner.type("echo later-$((4+4))\n")
        #expect(try owner.pump(untilText: "later-8"))

        let back = try TestClient(helper, role: .viewer)
        try back.attach(resume: OutputPosition(epoch: epoch, offset: held))
        #expect(try back.pump(untilText: "later-8"))
        #expect(back.snapshots.isEmpty)
        #expect(back.outputStart == held)
    }

    @Test func aSnapshotMatchesTheScreenAClientBuiltFromOutput() throws {
        let home = try TestPaths.scratch("home")
        defer { TestPaths.remove(home) }
        let helper = try RunningHelper.shell(home: home)
        defer { helper.end() }
        #expect(helper.waitUntilReady())

        let mirror = try TestClient(helper, role: .interactive)
        try mirror.attach()
        try mirror.type("printf '\\033[1;31mred\\033[0m plain\\n'; i=0; while [ $i -lt 40 ]; do echo line $i; i=$((i+1)); done; echo end-$((5*5))\n")
        #expect(try mirror.pump(untilText: "end-25"))
        try mirror.drain(for: 0.3)
        let built = try screen(from: mirror, size: .standard)
        built.write(mirror.output)

        let replay = try TestClient(helper, role: .viewer)
        try replay.attach(formats: [.vtReplay])
        #expect(try screen(from: replay, size: .standard).screenText() == built.screenText())

        let native = try TestClient(helper, role: .viewer)
        try native.attach(formats: [.ghosttySnapshot, .vtReplay], ghosttyBuild: Terminal.libraryVersion)
        let snapshot = try #require(native.snapshots.first)
        #expect(snapshot.format == .ghosttySnapshot)
        let restored = try Terminal(snapshot: snapshot.data, scrollbackLimitBytes: 10 << 20)
        #expect(try restored.screenText() == built.screenText())
        #expect(snapshot.offset == native.states.first?.outputOffset)

        let other = try TestClient(helper, role: .viewer)
        try other.attach(formats: [.ghosttySnapshot, .vtReplay], ghosttyBuild: "0.0.1")
        #expect(other.snapshots.first?.format == .vtReplay)
    }

    @Test func twoClientsShareOneSizeOwner() throws {
        let home = try TestPaths.scratch("home")
        defer { TestPaths.remove(home) }
        let helper = try RunningHelper.shell(home: home)
        defer { helper.end() }
        #expect(helper.waitUntilReady())

        let owner = try TestClient(helper, role: .interactive)
        try owner.attach()
        let second = try TestClient(helper, role: .interactive)
        try second.attach()
        let viewer = try TestClient(helper, role: .viewer)
        try viewer.attach()

        let wide = try #require(TerminalSize(columns: 100, rows: 30, cellWidth: 8, cellHeight: 16))
        try second.send(.resize(wide))
        #expect(try second.pump(until: { $0.refusals.contains { $0.type == .resize && $0.reason == .sizeOwner } }))
        try viewer.send(.resize(wide))
        #expect(try viewer.pump(until: { $0.refusals.contains { $0.type == .resize && $0.reason == .role } }))

        try owner.send(.resize(wide))
        #expect(try second.pump(until: { $0.states.last?.size == wide }))
        try owner.type("stty size\n")
        #expect(try owner.pump(untilText: "30 100"))

        owner.close()
        // The helper sees the owner leave when it reads the end of that stream, so the next owner retries. A
        // second Hello is always refused, and its refusal marks the Resize before it as handled.
        let narrow = try #require(TerminalSize(columns: 90, rows: 20))
        var accepted = false
        for _ in 0 ..< 100 where !accepted {
            let refusedBefore = second.refusals.count
            let hellosBefore = second.refusals.filter { $0.type == .hello }.count
            try second.send(.resize(narrow))
            try second.send(.hello(Hello(build: "test", role: .interactive)))
            let answered = try second.pump(until: { $0.refusals.filter { $0.type == .hello }.count > hellosBefore }, timeout: 10)
            try #require(answered)
            accepted = !second.refusals.dropFirst(refusedBefore).contains { $0.type == .resize }
            if !accepted { usleep(20_000) }
        }
        #expect(accepted)
        #expect(try viewer.pump(until: { $0.states.last?.size == narrow }))
        try second.type("stty size\n")
        #expect(try second.pump(untilText: "20 90"))
    }

    @Test func viewersCannotWriteResizeAckOrClose() throws {
        let home = try TestPaths.scratch("home")
        defer { TestPaths.remove(home) }
        let helper = try RunningHelper.shell(home: home)
        defer { helper.end() }
        #expect(helper.waitUntilReady())

        let viewer = try TestClient(helper, role: .viewer)
        try viewer.attach()
        try viewer.type("echo never\n")
        try viewer.send(.ack(Ack(revision: 0)))
        try viewer.send(.close)
        #expect(try viewer.pump(until: { $0.refusals.count == 3 }))
        #expect(viewer.refusals.map(\.reason) == [.role, .role, .role])
        #expect(viewer.refusals.map(\.type) == [.input, .ack, .close])
        #expect(helper.waitForExit(timeout: 0.2) == nil)
    }

    @Test func framesBeforeHelloAreRefusedAndUnknownTypesAnswered() throws {
        let home = try TestPaths.scratch("home")
        defer { TestPaths.remove(home) }
        let helper = try RunningHelper.shell(home: home)
        defer { helper.end() }
        #expect(helper.waitUntilReady())

        let client = try TestClient(helper, role: .interactive, handshake: false)
        try client.send(.attach(Attach()))
        try client.connection.handshake(role: .interactive)
        #expect(try client.pump(until: { $0.refusals.first?.reason == .order }))
        var unknown: [UInt8] = []
        FrameHeader(length: 2, type: MessageType(rawValue: 0x0177), channel: 0, sequence: 9).append(to: &unknown)
        unknown += [1, 2]
        #expect(unknown.withUnsafeBytes { Darwin.write(client.connection.fd, $0.baseAddress, $0.count) } == unknown.count)
        #expect(try client.pump(until: { !$0.unsupported.isEmpty }))
        #expect(client.unsupported.first == Unsupported(type: MessageType(rawValue: 0x0177), sequence: 9))
        try client.attach()
        #expect(client.states.count == 1)
    }

    @Test func aClientThatStopsReadingGetsResyncAndAFreshSnapshot() throws {
        let home = try TestPaths.scratch("home")
        defer { TestPaths.remove(home) }
        let helper = try RunningHelper.shell(home: home)
        defer { helper.end() }
        #expect(helper.waitUntilReady())

        let stalled = try TestClient(helper, role: .viewer)
        try stalled.attach()
        let reader = try TestClient(helper, role: .viewer)
        try reader.attach()
        let writer = try TestClient(helper, role: .interactive)
        try writer.attach(output: false)
        // Paced in pieces, so a reader slowed by other suites running beside this one still keeps up.
        try writer.type("i=0; while [ $i -lt 70 ]; do head -c 100000 /dev/zero | tr '\\0' q; sleep 0.02; i=$((i+1)); done; echo; echo flood-$((6+1))\n")
        #expect(try reader.pump(untilText: "flood-7", timeout: 60))
        #expect(reader.resyncs == 0)

        #expect(try stalled.pump(untilText: "flood-7", timeout: 30))
        #expect(stalled.resyncs == 1, "\(stalled.log.suffix(5))")
        let resync = try #require(stalled.log.firstIndex(of: .resync))
        let after = stalled.log[(resync + 1)...]
        #expect(after.first == .state)
        guard case .snapshot(let covered)? = after.dropFirst().first else {
            Issue.record("no snapshot after the resync: \(Array(after.prefix(3)))")
            return
        }
        guard case .output(let next, _)? = after.dropFirst(2).first else {
            Issue.record("no output after the snapshot")
            return
        }
        #expect(next == covered)
    }

    @Test func closeEndsTheChildAndRemovesTheFiles() throws {
        let home = try TestPaths.scratch("home")
        defer { TestPaths.remove(home) }
        let helper = try RunningHelper.shell(home: home)
        defer { helper.end() }
        #expect(helper.waitUntilReady())
        #expect(helper.filesExist == (true, true, true))

        let client = try TestClient(helper, role: .interactive)
        try client.attach()
        try client.type("echo pid-$$-end\n")
        #expect(try client.pump(until: { $0.text.range(of: #"pid-\d+-end"#, options: .regularExpression) != nil }))
        let match = try #require(client.text.range(of: #"pid-\d+-end"#, options: .regularExpression))
        let pid = try #require(pid_t(client.text[match].dropFirst(4).dropLast(4)))
        #expect(kill(pid, 0) == 0)

        try client.send(.close)
        let outcome = try #require(helper.waitForExit())
        #expect((try? outcome.get()) != nil)
        #expect(helper.filesExist == (false, false, false))
        #expect(kill(pid, 0) == -1 && errno == ESRCH)
    }

    @Test func aChildThatExitsLeavesTheHelperUpUntilClose() throws {
        let home = try TestPaths.scratch("home")
        defer { TestPaths.remove(home) }
        let helper = try RunningHelper.shell(home: home)
        defer { helper.end() }
        #expect(helper.waitUntilReady())

        let client = try TestClient(helper, role: .interactive)
        try client.attach()
        try client.type("exit 3\n")
        #expect(try client.pump(until: { $0.agentStates.contains(.exited(.code(3))) }))
        #expect(helper.waitForExit(timeout: 0.3) == nil)
        #expect(helper.filesExist.socket)

        let later = try TestClient(helper, role: .interactive)
        try later.attach()
        #expect(later.states.first?.agent == .exited(.code(3)))
        try later.type("echo too late\n")
        #expect(try later.pump(until: { $0.refusals.first?.reason == .exited }))

        try later.send(.close)
        #expect(helper.waitForExit().map { (try? $0.get()) != nil } == true)
        #expect(helper.filesExist == (false, false, false))
    }

    /// The app starts a session's next helper as soon as the last one hangs up after Close, so the socket and the
    /// info file must be gone by then, or the last helper could remove the next one's.
    @Test func aClosedSessionsFilesAreGoneBeforeItsClientsSeeTheEnd() throws {
        let home = try TestPaths.scratch("home")
        defer { TestPaths.remove(home) }
        for _ in 0 ..< 20 {
            let helper = try RunningHelper.shell(home: home)
            defer { helper.end() }
            #expect(helper.waitUntilReady())
            let client = try TestClient(helper, role: .interactive)
            try client.attach()
            try client.type("exit 0\n")
            #expect(try client.pump(until: { $0.agentStates.contains(.exited(.code(0))) }))
            try client.send(.close)
            #expect(try client.pump(until: { $0.isClosed }))
            let left = helper.filesExist
            #expect(left == (false, false, false), "\(left)")
        }
    }

    @Test func aCloseFollowedByMoreFramesInOneWriteEndsCleanly() throws {
        let home = try TestPaths.scratch("home")
        defer { TestPaths.remove(home) }
        let helper = try RunningHelper.shell(home: home)
        defer { helper.end() }
        #expect(helper.waitUntilReady())

        let client = try TestClient(helper, role: .interactive)
        try client.attach()
        try client.type("exit 0\n")
        #expect(try client.pump(until: { $0.agentStates.contains(.exited(.code(0))) }))
        let watcher = try TestClient(helper, role: .events)
        try watcher.attach(output: false)
        try client.connection.enqueue(.close)
        try client.connection.enqueue(.ack(Ack(revision: 1)))
        try client.connection.enqueue(.input(Input(sequence: 99, bytes: Array("late\n".utf8))))
        try client.connection.enqueue(.resize(TerminalSize(columns: 70, rows: 20) ?? .standard))
        try client.connection.flushAvailable()
        #expect(helper.waitForExit().map { (try? $0.get()) != nil } == true)
        #expect(try watcher.pump(until: { $0.isClosed }))
        #expect(helper.filesExist == (false, false, false))
    }

    @Test func aHelloWithoutARoleIsAViewer() throws {
        let home = try TestPaths.scratch("home")
        defer { TestPaths.remove(home) }
        let helper = try RunningHelper.shell(home: home)
        defer { helper.end() }
        #expect(helper.waitUntilReady())

        let client = try TestClient(helper, role: .viewer, handshake: false)
        try client.send(.hello(Hello(build: "test")))
        try client.attach()
        try client.type("echo no\n")
        #expect(try client.pump(until: { $0.refusals.first?.reason == .role }))
    }

    @Test(arguments: 0 ..< 5)
    func aChildThatExitsAtOnceIsStillSeenToExit(round: Int) throws {
        let home = try TestPaths.scratch("home")
        defer { TestPaths.remove(home) }
        let shell = home + "/quick"
        try TestPaths.writeScript(shell, "#!/bin/sh\nexit 5\n")
        let helper = try RunningHelper.shell(home: home, shell: shell)
        defer { helper.end() }
        #expect(helper.waitUntilReady())
        let client = try TestClient(helper, role: .events)
        try client.attach(output: false)
        #expect(try client.pump(until: { $0.states.last?.agent == .exited(.code(5)) || $0.agentStates.contains(.exited(.code(5))) }))
    }

    @Test func aStopFromAnotherThreadClosesTheSession() throws {
        let home = try TestPaths.scratch("home")
        defer { TestPaths.remove(home) }
        let helper = try RunningHelper.shell(home: home)
        #expect(helper.waitUntilReady())
        helper.stop()
        #expect(helper.waitForExit().map { (try? $0.get()) != nil } == true)
        #expect(helper.filesExist == (false, false, false))
    }

    @Test func aSecondHelperForTheSameSessionIsRefused() throws {
        let home = try TestPaths.scratch("home")
        defer { TestPaths.remove(home) }
        let first = try RunningHelper.shell(home: home)
        defer { first.end() }
        #expect(first.waitUntilReady())
        let second = try RunningHelper(spec: first.spec, environment: RunningHelper.environment(home: home))
        let outcome = try #require(second.waitForExit())
        #expect(throws: HelperError.alreadyRunning(socket: first.socket)) { try outcome.get() }
        #expect(first.filesExist == (true, true, true))
    }

    @Test func aMissingWorktreeFailsToStartAndLeavesNoSocket() throws {
        let home = try TestPaths.scratch("home")
        defer { TestPaths.remove(home) }
        let helper = try RunningHelper.shell(home: home, worktree: home + "/missing")
        let outcome = try #require(helper.waitForExit())
        #expect(throws: HelperError.spawn(.failed(.directory, errno: ENOENT))) { try outcome.get() }
        #expect(!helper.filesExist.socket)
        #expect(!helper.filesExist.info)
        try? FileManager.default.removeItem(atPath: helper.log)
    }
}
