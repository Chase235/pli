import Darwin
import Foundation
import PliClient
import PliProtocol

/// A client that records everything a helper sends it.
final class TestClient {
    struct Snapshot {
        var format: SnapshotFormat
        var offset: UInt64
        var data: [UInt8]
    }

    /// Everything in arrival order, for checks on the order of messages.
    enum Received: Equatable {
        case state
        case snapshot(offset: UInt64)
        case output(offset: UInt64, count: Int)
        case resync
        case event
        case refused
        case other
    }

    let connection: HelperConnection
    private(set) var log: [Received] = []
    private(set) var events: [Event] = []
    private(set) var states: [SessionState] = []
    private(set) var snapshots: [Snapshot] = []
    private(set) var output: [UInt8] = []
    private(set) var outputStart: UInt64?
    private(set) var outputEnd: UInt64?
    private(set) var refusals: [Refused] = []
    private(set) var unsupported: [Unsupported] = []
    private(set) var acks: [UInt64] = []
    private(set) var resyncs = 0
    private(set) var isClosed = false
    private var partial: Snapshot?
    private var sequence: UInt64 = 0
    private var searched = 0
    private var found = false

    init(path: String, role: Role, handshake: Bool = true) throws {
        connection = try HelperConnection(path: path)
        if handshake {
            try connection.handshake(role: role)
        }
    }

    convenience init(_ helper: RunningHelper, role: Role, handshake: Bool = true) throws {
        try self.init(path: helper.socket, role: role, handshake: handshake)
    }

    func close() {
        connection.close()
    }

    /// Returns once State arrives and, when output was asked for, a snapshot or the first output after it.
    func attach(output: Bool = true, formats: [SnapshotFormat] = [.vtReplay], ghosttyBuild: String? = nil, resume: OutputPosition? = nil) throws {
        let states = self.states.count
        let snapshots = self.snapshots.count
        let outputs = self.output.count
        try connection.send(.attach(Attach(output: output, formats: formats, ghosttyBuild: ghosttyBuild, resume: resume)))
        guard try pump(until: { $0.states.count > states }) else { throw ClientError.timedOut }
        if output {
            try pump(until: { $0.snapshots.count > snapshots || $0.output.count > outputs }, timeout: 3)
        }
    }

    /// Whether `marker` is in the output, searching only what arrived since the last search.
    func outputContains(_ marker: String) -> Bool {
        let needle = Array(marker.utf8)
        guard !needle.isEmpty else { return true }
        let from = max(0, searched - needle.count)
        searched = output.count
        guard output.count >= needle.count, from <= output.count - needle.count else { return found }
        for start in from ... output.count - needle.count where output[start] == needle[0] {
            if output[start ..< start + needle.count].elementsEqual(needle) {
                found = true
                break
            }
        }
        return found
    }

    /// Sends text as the next Input and returns its sequence.
    @discardableResult
    func type(_ text: String) throws -> UInt64 {
        sequence += 1
        try connection.send(.input(Input(sequence: sequence, bytes: Array(text.utf8))))
        return sequence
    }

    func send(_ message: Message) throws {
        try connection.send(message)
    }

    var text: String { String(decoding: output, as: UTF8.self) }

    var agentStates: [AgentState] {
        events.compactMap { event in
            if case .agent(let state, _, _) = event.change { return state }
            return nil
        }
    }

    /// Reads messages until `done` holds, the connection closes, or `timeout` passes.
    @discardableResult
    func pump(until done: (TestClient) -> Bool, timeout: Double = 15) throws -> Bool {
        let deadline = ContinuousClock.now + .milliseconds(Int(timeout * 1000))
        while !done(self) {
            guard !isClosed else { return false }
            do {
                record(try connection.receive(until: deadline))
            } catch .timedOut {
                return done(self)
            } catch .closed {
                isClosed = true
                return done(self)
            }
        }
        return true
    }

    func pump(untilText marker: String, timeout: Double = 15) throws -> Bool {
        searched = 0
        found = false
        return try pump(until: { $0.outputContains(marker) }, timeout: timeout)
    }

    /// Reads whatever arrives for `seconds`, for checks that nothing more comes.
    func drain(for seconds: Double) throws {
        try pump(until: { _ in false }, timeout: seconds)
    }

    private func record(_ message: Message) {
        switch message {
        case .state(let state):
            states.append(state)
            log.append(.state)
        case .event(let event):
            events.append(event)
            log.append(.event)
        case .output(let chunk):
            if outputStart == nil { outputStart = chunk.offset }
            output += chunk.bytes
            outputEnd = chunk.offset + UInt64(chunk.bytes.count)
            log.append(.output(offset: chunk.offset, count: chunk.bytes.count))
        case .snapshot(let chunk):
            if chunk.index == 0 {
                partial = Snapshot(format: chunk.format, offset: chunk.offset, data: [])
            }
            partial?.data += chunk.data
            if chunk.isLast, let done = partial {
                snapshots.append(done)
                partial = nil
                log.append(.snapshot(offset: done.offset))
            }
        case .resync:
            resyncs += 1
            log.append(.resync)
        case .refused(let refused):
            refusals.append(refused)
            log.append(.refused)
        case .unsupported(let reply):
            unsupported.append(reply)
            log.append(.other)
        case .inputAck(let sequence):
            acks.append(sequence)
            log.append(.other)
        default:
            log.append(.other)
        }
    }
}
