import Darwin
import Foundation
import PliClient
import PliProtocol
import Testing
@testable import PliHelperCore

private func waitForFile(_ path: String, timeout: Double) -> Bool {
    let deadline = Date().addingTimeInterval(timeout)
    while Date() < deadline {
        if FileManager.default.fileExists(atPath: path) { return true }
        usleep(20_000)
    }
    return FileManager.default.fileExists(atPath: path)
}

/// A helper that never runs, with one client on a socket pair, for checks of a client's queue alone.
private final class QueueBench {
    let helper: Helper
    let client: Client
    let peer: Int32
    let limit: Int

    init(home: String, limit: Int, role: Role = .events, output: Bool = false) throws {
        var options = HelperOptions(environment: RunningHelper.environment(home: home), runtime: TestPaths.runtime)
        options.clientQueueLimit = limit
        self.limit = limit
        helper = try Helper(spec: LaunchSpec(session: SessionID(), kind: .shell, worktree: home, size: .standard), options: options)
        var pair: [Int32] = [-1, -1]
        guard socketpair(AF_UNIX, SOCK_STREAM, 0, &pair) == 0 else { throw POSIXError(.EMFILE) }
        try UnixSocket.configure(pair[0], nonblocking: true)
        try UnixSocket.configure(pair[1], nonblocking: true)
        peer = pair[1]
        client = Client(id: 1, fd: pair[0])
        client.role = role
        client.isAttached = true
        client.wantsOutput = output
        helper.clients[pair[0]] = client
    }

    deinit {
        close(client.fd)
        close(peer)
    }

    /// Every message the helper has written to the socket so far.
    func received() throws -> [Message] {
        var decoder = FrameDecoder()
        var buffer = [UInt8](repeating: 0, count: 64 << 10)
        while true {
            let count = Darwin.read(peer, &buffer, buffer.count)
            guard count > 0 else { break }
            decoder.append(buffer[0 ..< count])
        }
        var messages: [Message] = []
        while let frame = try decoder.next() {
            messages.append(try Message(decoding: frame))
        }
        return messages
    }
}

/// Message types in order, with repeats run together, so a failure prints a line rather than every message.
private func summary(_ messages: [Message]) -> String {
    var runs: [(String, Int)] = []
    for message in messages {
        let name = message.type.description
        if let last = runs.last, last.0 == name {
            runs[runs.count - 1].1 += 1
        } else {
            runs.append((name, 1))
        }
    }
    return runs.map { $0.1 == 1 ? $0.0 : "\($0.0) x\($0.1)" }.joined(separator: ", ")
}

@Suite(.timeLimit(.minutes(2))) struct ClientBoundTests {
    @Test func aClientWithoutOutputPastTheLimitGetsResyncAndStateInPlaceOfItsEvents() throws {
        let home = try TestPaths.scratch("home")
        defer { TestPaths.remove(home) }
        let bench = try QueueBench(home: home, limit: 4 << 10)
        for _ in 0 ..< 3 { bench.helper.emit(.bell) }
        #expect(bench.client.flush() == .drained)
        var emitted = 0
        while bench.client.writtenAtResync == nil, emitted < 10_000 {
            bench.helper.emit(.bell)
            emitted += 1
        }
        let alive = !bench.client.isDead
        #expect(alive)
        let flushed = bench.client.flush() == .drained
        #expect(flushed)
        let kinds = try summary(bench.received())
        #expect(kinds == "Event x3, Resync, State")
    }

    @Test func aClientWithoutOutputThatReadsNothingAfterItsResyncIsDropped() throws {
        let home = try TestPaths.scratch("home")
        defer { TestPaths.remove(home) }
        let bench = try QueueBench(home: home, limit: 4 << 10)
        var emitted = 0
        var mostQueued: UInt64 = 0
        while !bench.client.isDead, emitted < 10_000 {
            bench.helper.emit(.title("a title long enough to fill the queue quickly"))
            emitted += 1
            if !bench.client.isDead { mostQueued = max(mostQueued, bench.client.backlog) }
        }
        let dead = bench.client.isDead
        let queued = bench.client.backlog
        #expect(dead, "still attached after \(emitted) events with \(queued) bytes queued")
        #expect(mostQueued <= UInt64(bench.limit))
    }

    @Test func aResyncKeepsTheRepliesToTheClientsOwnFrames() throws {
        let home = try TestPaths.scratch("home")
        defer { TestPaths.remove(home) }
        let bench = try QueueBench(home: home, limit: 4 << 10, role: .interactive, output: true)
        bench.client.send(.hello(Hello(build: "test")))
        bench.client.send(.inputAck(sequence: 5))
        bench.client.send(.refused(Refused(type: .input, sequence: 9, reason: .busy)))
        let line = Array("output the client is too slow to read\r\n".utf8)
        var delivered = 0
        while bench.client.writtenAtResync == nil, delivered < 10_000 {
            line.withUnsafeBytes { bench.helper.deliver($0) }
            delivered += 1
        }
        let flushed = bench.client.flush() == .drained
        #expect(flushed)
        let messages = try bench.received()
        #expect(summary(messages) == "Hello, InputAck, Refused, Resync, State, Snapshot")
        #expect(messages.dropFirst().prefix(2) == [
            .inputAck(sequence: 5), .refused(Refused(type: .input, sequence: 9, reason: .busy)),
        ])
    }

    /// The terminal runs repeated bells and titles together within one read, so the flood alternates them.
    @Test func anEventsClientThatStopsReadingIsDroppedInAnEventFlood() throws {
        let home = try TestPaths.scratch("home")
        defer { TestPaths.remove(home) }
        let helper = try RunningHelper.shell(home: home) { $0.clientQueueLimit = 16 << 10 }
        defer { helper.end() }
        #expect(helper.waitUntilReady())
        let stalled = try TestClient(helper, role: .events)
        try stalled.attach(output: false)
        let writer = try TestClient(helper, role: .interactive)
        let done = home + "/flooded"
        try writer.type("yes \"$(printf '\\033]2;a\\007\\007\\033]2;b\\007\\007')\" | head -n 20000; touch \(done)\n")
        #expect(waitForFile(done, timeout: 30))
        #expect(waitForLog(helper, "fell behind twice without reading", count: 1).count == 1)
        #expect(try stalled.pump(until: { $0.isClosed }, timeout: 10))
    }

    @Test func anEventsClientThatStopsReadingIsDroppedInAResizeFlood() throws {
        let home = try TestPaths.scratch("home")
        defer { TestPaths.remove(home) }
        let helper = try RunningHelper.shell(home: home) {
            $0.clientQueueLimit = 16 << 10
            $0.resizeHold = .zero
        }
        defer { helper.end() }
        #expect(helper.waitUntilReady())
        let stalled = try TestClient(helper, role: .events)
        try stalled.attach(output: false)
        let owner = try TestClient(helper, role: .interactive)
        let sizes = try [(100, 30), (90, 20)].map { try #require(TerminalSize(columns: $0.0, rows: $0.1, cellWidth: 8, cellHeight: 16)) }
        for round in 0 ..< 4_000 {
            try owner.connection.enqueue(.resize(sizes[round % 2]))
            if round % 200 == 199 { try owner.connection.send(.resize(sizes[1])) }
        }
        #expect(waitForLog(helper, "fell behind twice without reading", count: 1).count == 1)
        #expect(try stalled.pump(until: { $0.isClosed }, timeout: 10))
    }

    @Test func aClientThatSendsFramesAndNeverReadsTheRepliesIsDropped() throws {
        let home = try TestPaths.scratch("home")
        defer { TestPaths.remove(home) }
        let helper = try RunningHelper.shell(home: home) { $0.clientQueueLimit = 16 << 10 }
        defer { helper.end() }
        #expect(helper.waitUntilReady())
        let flooder = try TestClient(helper, role: .viewer)
        var dropped = false
        var sequence: UInt64 = 0
        for _ in 0 ..< 400 where !dropped {
            for _ in 0 ..< 500 {
                sequence += 1
                try flooder.connection.enqueue(.input(Input(sequence: sequence, bytes: [0x61])))
            }
            do {
                try flooder.connection.send(.ack(Ack(revision: 0)))
            } catch .closed {
                dropped = true
            }
        }
        #expect(dropped, "the helper kept every refusal for \(sequence) frames")
        #expect(waitForLog(helper, "fell behind twice without reading", count: 1).count == 1)
    }
}
