import Foundation
import Testing
import PliProtocol

private func jsonRoundTrip<T: Codable & Equatable>(_ value: T) throws -> T {
    try JSONDecoder().decode(T.self, from: JSONEncoder().encode(value))
}

@Suite struct NegotiationTests {
    @Test func agreesOnTheCapabilitiesBothSidesList() throws {
        let helper = Hello(build: "pli-helper 0.1.0", capabilities: ["resume", "snapshot.ghostty", "resume"])
        let client = Hello(build: "pli 0.1.0", capabilities: ["snapshot.ghostty", "frames"], role: .interactive)
        let agreement = try helper.agree(with: client)
        #expect(agreement.capabilities == ["snapshot.ghostty"])
        #expect(agreement.role == .interactive)
        #expect(try client.agree(with: helper) == Agreement(capabilities: ["snapshot.ghostty"], role: nil))
    }

    @Test func noCapabilitiesMeansNone() throws {
        let agreement = try Hello(build: "a").agree(with: Hello(build: "b", role: .events))
        #expect(agreement.capabilities.isEmpty)
        #expect(agreement.role == .events)
    }

    /// The Unsupported reply is the helper's to send, and HelperSessionTests checks it against a running helper.
    @Test func anUnknownTypeIsReportedAndTheStreamGoesOn() throws {
        var newer = FrameEncoder()
        try newer.encode(.hello(Hello(build: "pli 9", capabilities: ["teleport"], role: .interactive)))
        var stream = Array(newer.pending)
        FrameHeader(length: 3, type: MessageType(rawValue: 0x0150), channel: 0, sequence: 1).append(to: &stream)
        stream += [1, 2, 3]
        var rest = FrameEncoder(writesPreface: false)
        try rest.encode(.ack(Ack(revision: 4)))
        stream += rest.pending

        var handled: [Message] = []
        var unknown: [FrameHeader] = []
        for frame in try decodeAll(stream, chunks: [5, 9, 17, 100]) {
            do {
                handled.append(try Message(decoding: frame))
            } catch .unknownType(let type) {
                #expect(type == MessageType(rawValue: 0x0150))
                unknown.append(frame.header)
            } catch {
                Issue.record("unexpected \(error)")
            }
        }
        #expect(handled.count == 2)
        #expect(handled.last == .ack(Ack(revision: 4)))
        #expect(unknown.map(\.sequence) == [1])
    }

    @Test func majorVersionsMustMatch() {
        let local = Hello(build: "a")
        #expect(throws: NegotiationError.versionMismatch(local: 1, remote: 2)) {
            try local.agree(with: Hello(version: 2, build: "b", role: .viewer))
        }
    }
}

@Suite struct EventClockTests {
    @Test func countsFromOneUnderOneEpoch() {
        var clock = EventClock()
        #expect(clock.current.sequence == 0)
        let first = clock.tick()
        let second = clock.tick()
        #expect(first.sequence == 1)
        #expect(second.sequence == 2)
        #expect(first.epoch == clock.epoch)
        #expect(clock.current == second)
    }

    @Test func everyHelperMintsItsOwnEpoch() {
        #expect(EventClock().epoch != EventClock().epoch)
    }
}

@Suite struct EventCursorTests {
    private let epoch = Epoch()

    private func at(_ sequence: UInt64, _ epoch: Epoch? = nil) -> EventStamp {
        EventStamp(epoch: epoch ?? self.epoch, sequence: sequence)
    }

    @Test func anEventBeforeAnyStateIsAGap() {
        var cursor = EventCursor()
        #expect(cursor.accept(at(1)) == .gap)
        #expect(cursor.last == nil)
    }

    @Test func appliesEventsInOrderAfterState() {
        var cursor = EventCursor()
        cursor.reset(to: at(4))
        #expect(cursor.accept(at(5)) == .apply)
        #expect(cursor.accept(at(6)) == .apply)
        #expect(cursor.last == at(6))
    }

    @Test func stateAtSequenceZeroExpectsOne() {
        var cursor = EventCursor()
        cursor.reset(to: at(0))
        #expect(cursor.accept(at(1)) == .apply)
    }

    @Test func dropsRepeatsAndOldEvents() {
        var cursor = EventCursor()
        cursor.reset(to: at(10))
        #expect(cursor.accept(at(10)) == .stale)
        #expect(cursor.accept(at(3)) == .stale)
        #expect(cursor.last == at(10))
    }

    @Test func aSkippedSequenceIsAGapAndHoldsTheCursor() {
        var cursor = EventCursor()
        cursor.reset(to: at(10))
        #expect(cursor.accept(at(12)) == .gap)
        #expect(cursor.last == at(10))
        #expect(cursor.accept(at(11)) == .apply)
    }

    @Test func anotherEpochIsAGap() {
        var cursor = EventCursor()
        cursor.reset(to: at(10))
        #expect(cursor.accept(at(11, Epoch())) == .gap)
        #expect(cursor.accept(at(1, Epoch())) == .gap)
    }

    @Test func freshStateAfterAGapResumesTheStream() {
        var cursor = EventCursor()
        cursor.reset(to: at(10))
        #expect(cursor.accept(at(20)) == .gap)
        cursor.reset(to: at(20))
        #expect(cursor.accept(at(21)) == .apply)
    }

    @Test func wrapsWithTheClock() {
        var cursor = EventCursor()
        cursor.reset(to: at(UInt64.max))
        #expect(cursor.accept(at(0)) == .apply)
    }
}

@Suite struct SnapshotChunkingTests {
    @Test func emptySnapshotIsOneLastChunk() {
        let chunks = Array(SnapshotChunks(format: .vtReplay, offset: 42, data: []))
        #expect(chunks == [SnapshotChunk(format: .vtReplay, offset: 42, index: 0, isLast: true, data: [])])
    }

    @Test(arguments: [(1, 1), (100, 1), (4096, 1), (4097, 2), (8192, 2), (8193, 3)])
    func cutsAtTheChunkSize(count: Int, expected: Int) {
        let data = (0 ..< count).map { UInt8(truncatingIfNeeded: $0) }
        let snapshot = SnapshotChunks(format: .ghosttySnapshot, offset: 7, data: data, chunkSize: 4096)
        let chunks = Array(snapshot)
        #expect(chunks.count == expected)
        #expect(snapshot.count == expected)
        #expect(chunks.map(\.index) == (0 ..< UInt32(expected)).map { $0 })
        #expect(chunks.map(\.isLast) == Array(repeating: false, count: expected - 1) + [true])
        #expect(chunks.allSatisfy { $0.offset == 7 && $0.format == .ghosttySnapshot && $0.data.count <= 4096 })
        #expect(chunks.flatMap(\.data) == data)
    }

    @Test func chunkSizeStaysWithinTheFrame() throws {
        let data = [UInt8](repeating: 3, count: SnapshotChunk.maxData + 10)
        let huge = Array(SnapshotChunks(format: .vtReplay, offset: 0, data: data, chunkSize: Int.max))
        #expect(huge.count == 2)
        #expect(huge[0].data.count == SnapshotChunk.maxData)
        var encoder = FrameEncoder(writesPreface: false)
        for chunk in huge { try encoder.encode(.snapshot(chunk)) }
        let frames = try decodeAll(Array(encoder.pending), chunks: [1 << 16], expectsPreface: false)
        #expect(frames.count == 2)
        #expect(frames[0].payload.count == Wire.maxPayload)
        let tiny = Array(SnapshotChunks(format: .vtReplay, offset: 0, data: [1, 2, 3], chunkSize: 0))
        #expect(tiny.count == 3)
    }
}

@Suite struct SnapshotReceiverTests {
    private func chunk(_ index: UInt32, last: Bool = false, offset: UInt64 = 9, format: SnapshotFormat = .vtReplay) -> SnapshotChunk {
        SnapshotChunk(format: format, offset: offset, index: index, isLast: last, data: [UInt8(index)])
    }

    @Test func completesWithTheCoveredOffset() throws {
        var receiver = SnapshotReceiver()
        #expect(!receiver.isReceiving)
        #expect(try receiver.accept(chunk(0)) == .more)
        #expect(receiver.isReceiving)
        #expect(try receiver.accept(chunk(1)) == .more)
        #expect(try receiver.accept(chunk(2, last: true)) == .complete(offset: 9))
        #expect(!receiver.isReceiving)
    }

    @Test func aSingleChunkSnapshot() throws {
        var receiver = SnapshotReceiver()
        #expect(try receiver.accept(chunk(0, last: true, offset: 0)) == .complete(offset: 0))
    }

    @Test func refusesChunksOutOfOrder() throws {
        var receiver = SnapshotReceiver()
        #expect(throws: SnapshotError.outOfOrder(expected: 0, received: 1)) { try receiver.accept(chunk(1)) }
        _ = try receiver.accept(chunk(0))
        #expect(throws: SnapshotError.outOfOrder(expected: 1, received: 2)) { try receiver.accept(chunk(2)) }
        #expect(!receiver.isReceiving)
    }

    @Test func refusesAChangeOfFormatOrOffset() throws {
        var receiver = SnapshotReceiver()
        _ = try receiver.accept(chunk(0))
        #expect(throws: SnapshotError.inconsistent) { try receiver.accept(chunk(1, offset: 10)) }
        _ = try receiver.accept(chunk(0))
        #expect(throws: SnapshotError.inconsistent) { try receiver.accept(chunk(1, format: .ghosttySnapshot)) }
    }

    @Test func chunkZeroStartsANewSnapshot() throws {
        var receiver = SnapshotReceiver()
        _ = try receiver.accept(chunk(0))
        _ = try receiver.accept(chunk(1))
        #expect(try receiver.accept(chunk(0, offset: 50)) == .more)
        #expect(try receiver.accept(chunk(1, last: true, offset: 50)) == .complete(offset: 50))
    }

    @Test func resetDropsAPartialSnapshot() throws {
        var receiver = SnapshotReceiver()
        _ = try receiver.accept(chunk(0))
        receiver.reset()
        #expect(!receiver.isReceiving)
        #expect(throws: SnapshotError.outOfOrder(expected: 0, received: 1)) { try receiver.accept(chunk(1)) }
    }
}

@Suite struct IdentityTests {
    @Test func sessionIDsReadAnyCaseAndWriteLowercase() throws {
        let upper = "ABCDEF01-2345-6789-ABCD-EF0123456789"
        let id = try #require(SessionID(upper))
        #expect(id.description == upper.lowercased())
        #expect(id.short == "abcdef01")
        #expect(SessionID("not a uuid") == nil)
        let json = String(decoding: try JSONEncoder().encode([id]), as: UTF8.self)
        #expect(json == #"["abcdef01-2345-6789-abcd-ef0123456789"]"#)
        #expect(try jsonRoundTrip(id) == id)
        #expect(SessionID() != SessionID())
    }

    @Test func sessionIDsOrderByTheirText() throws {
        let low = try #require(SessionID("00000000-0000-0000-0000-000000000001"))
        let high = try #require(SessionID("F0000000-0000-0000-0000-000000000000"))
        #expect(low < high)
        #expect([high, low].sorted() == [low, high])
    }

    @Test func timestampsKeepTheNearestMillisecond() throws {
        let date = Date(timeIntervalSince1970: 1_795_233_391.319_848)
        let stamp = Timestamp(date)
        #expect(stamp.milliseconds == 1_795_233_391_320)
        #expect(Timestamp(Date(timeIntervalSince1970: 1_795_233_391.319_2)).milliseconds == 1_795_233_391_319)
        #expect(try jsonRoundTrip(stamp) == stamp)
        #expect(Timestamp(stamp.date) == stamp)
        #expect(String(decoding: try JSONEncoder().encode([stamp]), as: UTF8.self) == "[1795233391320]")
    }

    @Test func timestampsOfImpossibleDatesDoNotTrap() {
        #expect(Timestamp(Date(timeIntervalSince1970: .nan)).milliseconds == 0)
        #expect(Timestamp(Date(timeIntervalSince1970: .infinity)).milliseconds == Int64.max)
        #expect(Timestamp(Date(timeIntervalSince1970: -.infinity)).milliseconds == Int64.min)
        #expect(Timestamp(Date(timeIntervalSince1970: -0.0015)).milliseconds == -2)
        #expect(Timestamp(milliseconds: 5) < Timestamp(milliseconds: 6))
    }

    @Test func sessionKindsRoundTrip() throws {
        let claude = SessionKind.claude(session: UUID())
        #expect(try jsonRoundTrip(claude) == claude)
        #expect(try jsonRoundTrip(SessionKind.shell) == .shell)
        let bad = Data(#"{"type":"zsh"}"#.utf8)
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(SessionKind.self, from: bad) }
        let missing = Data(#"{"type":"claude"}"#.utf8)
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(SessionKind.self, from: missing) }
    }
}

@Suite struct RuntimeDirectoryTests {
    private let id = SessionID("ABCDEF01-2345-6789-ABCD-EF0123456789") ?? SessionID()

    @Test func placesSocketsInAPliFolderUnderTheTemporaryDirectory() throws {
        let withSlash = try RuntimeDirectory(temporaryDirectory: "/var/folders/8d/abc/T/")
        let without = try RuntimeDirectory(temporaryDirectory: "/var/folders/8d/abc/T")
        #expect(withSlash == without)
        #expect(withSlash.path == "/var/folders/8d/abc/T/pli")
        #expect(try withSlash.socketPath(for: id) == "/var/folders/8d/abc/T/pli/abcdef01.sock")
        #expect(withSlash.infoPath(for: id) == "/var/folders/8d/abc/T/pli/abcdef01.json")
        #expect(try RuntimeDirectory(temporaryDirectory: "/").path == "/pli")
    }

    /// A relative root resolves against each process's own working directory, and the helper runs in a worktree.
    /// Refused where it is named, it never yields a path, an info file, a socket or a session listing.
    @Test(arguments: ["", "tmp", "./x/../", "relative/dir/"])
    func refusesARootThatIsNotAbsolute(root: String) {
        #expect(throws: PathError.relativeRoot(root)) { try RuntimeDirectory(temporaryDirectory: root) }
    }

    @Test func refusesASocketPathThatDoesNotFitSunPath() throws {
        let fits = String(repeating: "a", count: RuntimeDirectory.maxSocketPathBytes - "/pli/abcdef01.sock".utf8.count)
        #expect(try RuntimeDirectory(temporaryDirectory: "/" + fits.dropFirst()).socketPath(for: id).utf8.count == 103)
        let long = try RuntimeDirectory(temporaryDirectory: "/" + fits)
        #expect(throws: PathError.socketPathTooLong(bytes: 104)) { try long.socketPath(for: id) }
    }

    @Test func helperInfoRoundTrips() throws {
        let info = HelperInfo(
            pid: 4242, version: Wire.major, build: "pli-helper 0.1.0", session: id,
            kind: .claude(session: UUID()), worktree: "/Users/me/repo", started: Timestamp(milliseconds: 1_000))
        #expect(try jsonRoundTrip(info) == info)
    }
}
