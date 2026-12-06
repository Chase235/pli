import Foundation
import Testing
import PliProtocol

private let epoch = Epoch(UUID(uuid: (1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16)))
private let session = SessionID(UUID(uuid: (0xAB, 0xCD, 0xEF, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13)))

private func stamp(_ sequence: UInt64) -> EventStamp {
    EventStamp(epoch: epoch, sequence: sequence)
}

let sizes: [TerminalSize] = [
    TerminalSize(columns: 120, rows: 40, cellWidth: 16, cellHeight: 31),
    TerminalSize(columns: 1, rows: 1),
    TerminalSize(columns: TerminalSize.maxColumns, rows: TerminalSize.maxRows, cellWidth: .max, cellHeight: .max),
].compactMap { $0 }

/// Every message type, several with edge values.
let samples: [Message] = [
    .hello(Hello(build: "pli 0.1.0", capabilities: ["resume", "snapshot.ghostty"], role: .interactive)),
    .hello(Hello(build: "pli-helper 0.1.0")),
    .hello(Hello(version: 9, build: "", capabilities: [], role: .events)),
    .unsupported(Unsupported(type: MessageType(rawValue: 0x7001), sequence: UInt32.max)),
    .refused(Refused(type: .resize, sequence: 3, reason: .sizeOwner)),
    .refused(Refused(type: .input, sequence: 0, reason: RefusalReason(rawValue: "from-a-newer-peer"))),
    .attach(Attach()),
    .attach(Attach(output: false, formats: [], ghosttyBuild: nil)),
    .attach(Attach(output: true, formats: [.ghosttySnapshot, .vtReplay], ghosttyBuild: "1.0.1+108cacb1")),
    .attach(Attach(output: true, formats: [.vtReplay], resume: OutputPosition(epoch: epoch, offset: UInt64.max))),
    .snapshot(SnapshotChunk(format: .vtReplay, offset: 0, index: 0, isLast: true, data: [])),
    .snapshot(SnapshotChunk(format: .ghosttySnapshot, offset: UInt64.max, index: 7, isLast: false, data: [0, 1, 2, 255])),
    .output(Output(offset: 0, bytes: [])),
    .output(Output(offset: UInt64.max - 1, bytes: Array("\u{1B}[31mred\u{1B}[0m".utf8))),
    .input(Input(sequence: 1, bytes: [0x03])),
    .input(Input(sequence: UInt64.max, bytes: [])),
    .inputAck(sequence: 0),
    .inputAck(sequence: UInt64.max),
    .resync,
    .close,
    .event(Event(stamp: stamp(1), change: .agent(.working, revision: 1, since: Timestamp(milliseconds: 1_763_700_000_000)))),
    .event(Event(stamp: stamp(2), change: .agent(.blocked(.permission), revision: 2, since: Timestamp(milliseconds: 0)))),
    .event(Event(stamp: stamp(3), change: .agent(.blocked(.unspecified), revision: 3, since: Timestamp(milliseconds: -1)))),
    .event(Event(stamp: stamp(4), change: .agent(.done(seen: false), revision: 4, since: Timestamp(milliseconds: .max)))),
    .event(Event(stamp: stamp(5), change: .agent(.error(seen: true), revision: 5, since: Timestamp(milliseconds: .min)))),
    .event(Event(stamp: stamp(6), change: .agent(.alerted, revision: 6, since: Timestamp(milliseconds: 1)))),
    .event(Event(stamp: stamp(7), change: .agent(.exited(.code(-1)), revision: 7, since: Timestamp(milliseconds: 2)))),
    .event(Event(stamp: stamp(8), change: .agent(.exited(.signal(9)), revision: UInt64.max, since: Timestamp(milliseconds: 3)))),
    .event(Event(stamp: stamp(9), change: .title("✳ fix the parser: ünïcode 🧵"))),
    .event(Event(stamp: stamp(10), change: .title(""))),
    .event(Event(stamp: stamp(11), change: .workingDirectory("/Users/me/repo/.claude/worktrees/a b"))),
    .event(Event(stamp: stamp(12), change: .bell)),
    .event(Event(stamp: stamp(13), change: .notification(DesktopNotification(title: "Claude Code", body: "Needs your permission")))),
    .event(Event(stamp: stamp(14), change: .progress(ProgressReport(state: .normal, percent: 40)))),
    .event(Event(stamp: stamp(15), change: .progress(ProgressReport(state: .indeterminate, percent: nil)))),
    .event(Event(stamp: stamp(16), change: .progress(nil))),
    .event(Event(stamp: stamp(17), change: .foreground("vim"))),
    .event(Event(stamp: stamp(18), change: .foreground(nil))),
    .state(SessionState(
        stamp: stamp(0), session: session, agent: .idle, agentRevision: 0, agentSince: Timestamp(milliseconds: 0),
        title: "", workingDirectory: nil, progress: nil, foreground: nil, outputOffset: 0, inputAcked: 0, size: nil)),
    .state(SessionState(
        stamp: stamp(UInt64.max), session: session, agent: .blocked(.question), agentRevision: 12,
        agentSince: Timestamp(milliseconds: .min), title: "zsh", workingDirectory: "/tmp",
        progress: ProgressReport(state: .paused, percent: 100), foreground: "claude", outputOffset: UInt64.max,
        inputAcked: 99, size: sizes.first)),
    .ack(Ack(revision: 0)),
    .ack(Ack(revision: UInt64.max)),
    .key(KeyInput(sequence: 1, key: 20, action: .press, text: "a", unshiftedCodepoint: "a")),
    .key(KeyInput(
        sequence: UInt64.max, key: UInt32.max, action: .repeat, modifiers: [.control, .alt, .rightAlt],
        consumedModifiers: [], text: "", unshiftedCodepoint: nil, isComposing: true, optionAsAlt: .left)),
    .key(KeyInput(sequence: 2, key: 0, action: .release, modifiers: .shift, text: "🧵é", unshiftedCodepoint: "\u{10FFFF}")),
    .paste(PasteInput(sequence: 3, text: "ls -la\nrm -rf /tmp/x\u{1B}[201~", source: .clipboard, allowUnsafe: true)),
    .paste(PasteInput(sequence: 4, text: "", source: .text)),
    .focus(FocusChange(focused: true)),
    .focus(FocusChange(focused: false)),
    .mouse(MouseInput(
        action: .press, button: .left, x: 0, y: 0,
        geometry: MouseInput.Geometry(screenWidth: 1, screenHeight: 1, cellWidth: 1, cellHeight: 1))),
    .mouse(MouseInput(
        action: .motion, button: nil, modifiers: [.shift, .super], x: -3.25, y: 1e9, isAnyButtonPressed: true,
        geometry: MouseInput.Geometry(
            screenWidth: .max, screenHeight: 600, cellWidth: 16, cellHeight: 31, paddingTop: 31, paddingBottom: .max,
            paddingLeft: 4, paddingRight: 0))),
] + sizes.map(Message.resize)

private func roundTrip(_ message: Message, channel: UInt16 = 0) throws -> Message {
    var encoder = FrameEncoder()
    try encoder.encode(message, channel: channel)
    let frames = try decodeAll(Array(encoder.pending), chunks: [encoder.pendingCount])
    try #require(frames.count == 1)
    #expect(frames[0].header.type == message.type)
    #expect(frames[0].header.channel == channel)
    return try Message(decoding: frames[0])
}

private func frame(_ type: MessageType, _ payload: [UInt8]) -> Frame {
    Frame(header: FrameHeader(length: UInt32(payload.count), type: type, channel: 0, sequence: 4), payload: payload[...])
}

private func frame(_ type: MessageType, json: String) -> Frame {
    frame(type, Array(json.utf8))
}

/// SPEC 7.2 and 7.3 give these binary payloads or none.
private let jsonSamples = samples.filter { ![.snapshot, .output, .input, .inputAck, .resync, .close].contains($0.type) }

private func expectMalformed(_ frame: Frame, _ comment: Comment, sourceLocation: SourceLocation = #_sourceLocation) {
    do {
        let read = try Message(decoding: frame)
        Issue.record("accepted \(read): \(comment.rawValue)", sourceLocation: sourceLocation)
    } catch {
        guard case .malformed(let type, let detail) = error else {
            Issue.record("wrong error \(error): \(comment.rawValue)", sourceLocation: sourceLocation)
            return
        }
        #expect(type == frame.header.type, comment, sourceLocation: sourceLocation)
        #expect(!detail.isEmpty, comment, sourceLocation: sourceLocation)
    }
}

@Suite struct MessageRoundTripTests {
    @Test func samplesCoverEveryRegisteredTypeButAppearance() {
        #expect(sizes.count == 3)
        #expect(Set(samples.map(\.type)).union([.appearance]) == Set(MessageType.registry))
    }

    @Test(arguments: samples)
    func roundTrips(message: Message) throws {
        #expect(try roundTrip(message) == message)
        #expect(try roundTrip(message, channel: 0xFFFF) == message)
    }

    @Test func manyMessagesShareOneStream() throws {
        var encoder = FrameEncoder()
        for message in samples { try encoder.encode(message, channel: 3) }
        let stream = Array(encoder.pending)
        var rng = SeededGenerator(seed: 2026)
        let chunks = (0 ..< 1000).map { _ in Int.random(in: 1 ... 40, using: &rng) }
        let decoded = try decodeAll(stream, chunks: chunks).map { frame throws(MessageError) in try Message(decoding: frame) }
        #expect(decoded == samples)
    }

    @Test func outputBytesStartAfterTheOffset() throws {
        guard case .output(let output) = try roundTrip(.output(Output(offset: 5, bytes: [9, 8, 7]))) else {
            Issue.record("not output")
            return
        }
        #expect(Array(output.bytes) == [9, 8, 7])
        #expect(output.bytes.first == 9)
    }
}

@Suite struct MessageDecodingTests {
    @Test func unknownTypesAreReportedNotGuessed() {
        #expect(throws: MessageError.unknownType(MessageType(rawValue: 0x0999))) {
            try Message(decoding: frame(MessageType(rawValue: 0x0999), [1, 2, 3]))
        }
        #expect(throws: MessageError.unknownType(MessageType(rawValue: 0))) {
            try Message(decoding: frame(MessageType(rawValue: 0), []))
        }
    }

    @Test func unsupportedNamesTheFrameItAnswers() {
        let header = FrameHeader(length: 0, type: MessageType(rawValue: 0x0444), channel: 1, sequence: 77)
        #expect(Unsupported(replyingTo: header) == Unsupported(type: MessageType(rawValue: 0x0444), sequence: 77))
        #expect(Refused(replyingTo: header, reason: .order) == Refused(type: MessageType(rawValue: 0x0444), sequence: 77, reason: .order))
    }

    @Test(arguments: [MessageType.output, .input, .inputAck])
    func binaryPayloadsShorterThanTheirHeaderAreMalformed(type: MessageType) {
        for count in 0 ..< 8 {
            #expect(throws: MessageError.self) { try Message(decoding: frame(type, [UInt8](repeating: 0, count: count))) }
        }
    }

    @Test func snapshotChunksNeedTheirHeaderAndAKnownFormat() throws {
        for count in 0 ..< SnapshotChunk.headerSize {
            #expect(throws: MessageError.self) { try Message(decoding: frame(.snapshot, [UInt8](repeating: 1, count: count))) }
        }
        let unknownFormat = [UInt8](repeating: 0, count: SnapshotChunk.headerSize)
        #expect(throws: MessageError.self) { try Message(decoding: frame(.snapshot, unknownFormat)) }
    }

    @Test func snapshotChunkLayout() throws {
        var encoder = FrameEncoder(writesPreface: false)
        let chunk = SnapshotChunk(format: .ghosttySnapshot, offset: 0x0102, index: 3, isLast: true, data: [0xEE])
        try encoder.encode(.snapshot(chunk))
        #expect(hex(encoder.pending) == "11 00 00 00 02 01 00 00 00 00 00 00 02 01 00 00 03 00 00 00 02 01 00 00 00 00 00 00 ee")
    }

    @Test func snapshotReservedBitsAreIgnored() throws {
        let payload = bytes("01 ff ff ff 00 00 00 00 05 00 00 00 00 00 00 00 aa")
        let message = try Message(decoding: frame(.snapshot, payload))
        #expect(message == .snapshot(SnapshotChunk(format: .vtReplay, offset: 5, index: 0, isLast: true, data: [0xAA])))
    }

    @Test func binaryTrailingBytesAfterAnAckAreIgnored() throws {
        let message = try Message(decoding: frame(.inputAck, bytes("02 00 00 00 00 00 00 00 ff")))
        #expect(message == .inputAck(sequence: 2))
    }

    @Test func emptyMessagesIgnoreTheirPayload() throws {
        #expect(try Message(decoding: frame(.resync, json: "{}")) == .resync)
        #expect(try Message(decoding: frame(.close, [1, 2])) == .close)
    }

    /// A message queued for later would otherwise keep the decoder's whole buffer alive with it.
    @Test func decodedBytesNeverShareTheDecodersBuffer() throws {
        var encoder = FrameEncoder()
        encoder.encodeOutput(offset: 1, bytes: [1, 2, 3])
        try encoder.encodeInput(sequence: 2, bytes: [4, 5])
        try encoder.encode(.snapshot(SnapshotChunk(format: .vtReplay, offset: 3, index: 0, isLast: true, data: [6])))
        var decoder = FrameDecoder()
        decoder.append(encoder.pending)
        var checked: [MessageType] = []
        while let frame = try decoder.next() {
            let bytes: ArraySlice<UInt8>
            switch try Message(decoding: frame) {
            case .output(let output): bytes = output.bytes
            case .input(let input): bytes = input.bytes
            case .snapshot(let chunk): bytes = chunk.data
            default: continue
            }
            let buffer = frame.payload.withUnsafeBytes { UInt(bitPattern: $0.baseAddress) ..< UInt(bitPattern: $0.baseAddress) + UInt($0.count) }
            #expect(!buffer.contains(bytes.withUnsafeBytes { UInt(bitPattern: $0.baseAddress) }), "\(frame.header.type)")
            checked.append(frame.header.type)
        }
        #expect(checked == [.output, .input, .snapshot])
    }

    @Test(arguments: [
        (MessageType.hello, "{"),
        (.hello, "[]"),
        (.hello, "{\"build\":\"x\"}"),
        (.hello, "{\"version\":70000}"),
        (.hello, "{\"version\":1,\"role\":\"admin\"}"),
        (.attach, "{\"output\":\"yes\"}"),
        (.resize, "{\"columns\":0,\"rows\":10,\"cellWidth\":1,\"cellHeight\":1}"),
        (.resize, "{\"columns\":10,\"rows\":0,\"cellWidth\":1,\"cellHeight\":1}"),
        (.resize, "{\"columns\":-1,\"rows\":10,\"cellWidth\":1,\"cellHeight\":1}"),
        (.resize, "{\"columns\":65535,\"rows\":65535,\"cellWidth\":65535,\"cellHeight\":65535}"),
        (.resize, "{\"columns\":2049,\"rows\":10,\"cellWidth\":1,\"cellHeight\":1}"),
        (.resize, "{\"columns\":10,\"rows\":1025,\"cellWidth\":1,\"cellHeight\":1}"),
        (.ack, "{}"),
        (.ack, "{\"revision\":-2}"),
        (.unsupported, "{\"type\":1}"),
        (.refused, "{\"type\":1,\"sequence\":2}"),
        (.event, "{\"stamp\":{\"epoch\":\"not-a-uuid\",\"sequence\":1},\"change\":{\"kind\":\"bell\"}}"),
        (.event, "{\"stamp\":{\"epoch\":\"01020304-0506-0708-090A-0B0C0D0E0F10\",\"sequence\":1},\"change\":{\"kind\":\"teleport\"}}"),
        (.event, "{\"stamp\":{\"epoch\":\"01020304-0506-0708-090A-0B0C0D0E0F10\",\"sequence\":1},\"change\":{\"kind\":\"agent\",\"revision\":1}}"),
        (.event, "{\"stamp\":{\"epoch\":\"01020304-0506-0708-090A-0B0C0D0E0F10\",\"sequence\":1},\"change\":{\"kind\":\"agent\",\"agent\":{\"state\":\"dreaming\"},\"revision\":1}}"),
        (.event, "{\"stamp\":{\"epoch\":\"01020304-0506-0708-090A-0B0C0D0E0F10\",\"sequence\":1},\"change\":{\"kind\":\"agent\",\"agent\":{\"state\":\"exited\"},\"revision\":1}}"),
        (.event, "{\"stamp\":{\"epoch\":\"01020304-0506-0708-090A-0B0C0D0E0F10\",\"sequence\":1},\"change\":{\"kind\":\"agent\",\"agent\":{\"state\":\"idle\"},\"revision\":1}}"),
        (.event, "{\"stamp\":{\"epoch\":\"01020304-0506-0708-090A-0B0C0D0E0F10\",\"sequence\":1},\"change\":{\"kind\":\"agent\",\"agent\":{\"state\":\"idle\"},\"revision\":1,\"since\":\"soon\"}}"),
        (.state, "{\"stamp\":{\"epoch\":\"01020304-0506-0708-090A-0B0C0D0E0F10\",\"sequence\":1}}"),
        (.state, "{\"stamp\":{\"epoch\":\"01020304-0506-0708-090A-0B0C0D0E0F10\",\"sequence\":1},\"session\":\"abcdef01-0203-0405-0607-08090a0b0c0d\",\"agent\":{\"state\":\"idle\"},\"agentRevision\":0,\"outputOffset\":0,\"inputAcked\":0}"),
        (.state, "\u{FF}\u{FE}"),
    ])
    func malformedControlPayloadsAreTyped(type: MessageType, json: String) {
        do {
            _ = try Message(decoding: frame(type, json: json))
            Issue.record("accepted \(json)")
        } catch {
            guard case .malformed(let reportedType, let detail) = error else {
                Issue.record("wrong error \(error)")
                return
            }
            #expect(reportedType == type)
            #expect(!detail.isEmpty)
        }
    }

    @Test func helloGoldenJSON() throws {
        var encoder = FrameEncoder(writesPreface: false)
        try encoder.encode(.hello(Hello(build: "pli 0.1.0", capabilities: ["a"], role: .viewer)))
        let json = String(decoding: encoder.pending.dropFirst(FrameHeader.size), as: UTF8.self)
        #expect(json == #"{"build":"pli 0.1.0","capabilities":["a"],"role":"viewer","version":1}"#)
    }

    @Test func helloReadsMissingListsAsEmptyAndIgnoresUnknownKeys() throws {
        let message = try Message(decoding: frame(.hello, json: #"{"version":1,"future":{"x":[1,2]},"role":"events"}"#))
        #expect(message == .hello(Hello(build: "", capabilities: [], role: .events)))
    }

    @Test func attachSkipsFormatsItDoesNotKnow() throws {
        let message = try Message(decoding: frame(.attach, json: #"{"formats":["frames-v9","vt-replay"]}"#))
        #expect(message == .attach(Attach(output: true, formats: [.vtReplay], ghosttyBuild: nil)))
    }

    @Test func blockedWithAnUnknownKindIsUnspecified() throws {
        let json = #"{"stamp":{"epoch":"01020304-0506-0708-090A-0B0C0D0E0F10","sequence":1},"change":{"kind":"agent","agent":{"state":"blocked","kind":"payment"},"revision":2,"since":9}}"#
        let message = try Message(decoding: frame(.event, json: json))
        let change = Event.Change.agent(.blocked(.unspecified), revision: 2, since: Timestamp(milliseconds: 9))
        #expect(message == .event(Event(stamp: stamp(1), change: change)))
    }

    @Test func agentEventGoldenJSON() throws {
        var encoder = FrameEncoder(writesPreface: false)
        let change = Event.Change.agent(.done(seen: false), revision: 7, since: Timestamp(milliseconds: 1_763_700_000_123))
        try encoder.encode(.event(Event(stamp: stamp(3), change: change)))
        let json = String(decoding: encoder.pending.dropFirst(FrameHeader.size), as: UTF8.self)
        let expected = #"{"change":{"agent":{"seen":false,"state":"done"},"kind":"agent","revision":7,"since":1763700000123},"#
            + #""stamp":{"epoch":"01020304-0506-0708-090a-0b0c0d0e0f10","sequence":3}}"#
        #expect(json == expected)
    }

    @Test func sessionStateCarriesWhenTheAgentEnteredItsState() throws {
        let state = SessionState(
            stamp: stamp(4), session: session, agent: .blocked(.permission), agentRevision: 2,
            agentSince: Timestamp(milliseconds: 1_763_700_000_456), title: "", workingDirectory: nil, progress: nil,
            foreground: nil, outputOffset: 0, inputAcked: 0, size: nil)
        var encoder = FrameEncoder(writesPreface: false)
        try encoder.encode(.state(state))
        let json = String(decoding: encoder.pending.dropFirst(FrameHeader.size), as: UTF8.self)
        #expect(json.contains(#""agentSince":1763700000456"#))
    }

    @Test func progressPercentIsClampedToOneHundred() throws {
        #expect(ProgressReport(state: .normal, percent: 250).percent == 100)
        let json = #"{"stamp":{"epoch":"01020304-0506-0708-090A-0B0C0D0E0F10","sequence":1},"change":{"kind":"progress","progress":{"state":"normal","percent":101}}}"#
        let message = try Message(decoding: frame(.event, json: json))
        #expect(message == .event(Event(stamp: stamp(1), change: .progress(ProgressReport(state: .normal, percent: 100)))))
    }

    @Test func terminalSizeRefusesZeroColumnsOrRows() {
        #expect(TerminalSize(columns: 0, rows: 10) == nil)
        #expect(TerminalSize(columns: 10, rows: 0) == nil)
        #expect(TerminalSize(columns: 1, rows: 1)?.cellWidth == 0)
    }

    /// The helper's terminal takes the size it is sent, and a full-screen redraw touches every cell of it.
    @Test func terminalSizeRefusesAGridNoDisplayCouldShow() {
        #expect(TerminalSize(columns: 2049, rows: 10) == nil)
        #expect(TerminalSize(columns: 10, rows: 1025) == nil)
        #expect(TerminalSize(columns: .max, rows: .max) == nil)
        #expect(TerminalSize(columns: 2048, rows: 1024, cellWidth: .max, cellHeight: .max) != nil)
        #expect(TerminalSize.maxColumns == 2048 && TerminalSize.maxRows == 1024)
    }

    @Test func snapshotFormatChoice() {
        let both = Attach(output: true, formats: [.ghosttySnapshot, .vtReplay], ghosttyBuild: "1.0.1")
        #expect(both.format(helperBuild: "1.0.1") == .ghosttySnapshot)
        #expect(both.format(helperBuild: "1.0.2") == .vtReplay)
        #expect(both.format(helperBuild: nil) == .vtReplay)
        let noBuild = Attach(output: true, formats: [.ghosttySnapshot], ghosttyBuild: nil)
        #expect(noBuild.format(helperBuild: nil) == .vtReplay)
        let replayOnly = Attach(output: true, formats: [.vtReplay], ghosttyBuild: "1.0.1")
        #expect(replayOnly.format(helperBuild: "1.0.1") == .vtReplay)
    }
}

@Suite struct MessageTextTests {
    private func title(after message: Message) throws -> String {
        guard case .event(let event) = try roundTrip(message), case .title(let title) = event.change else { return "?" }
        return title
    }

    @Test func longProgramTextIsCutAtACharacterBoundary() throws {
        let long = String(repeating: "\u{E9}", count: 3000) + "tail"
        let cut = try title(after: .event(Event(stamp: stamp(1), change: .title(long))))
        #expect(cut.utf8.count <= Wire.maxTextBytes)
        #expect(cut.utf8.count == Wire.maxTextBytes)
        #expect(long.hasPrefix(cut))
        #expect(cut.allSatisfy { $0 == "\u{E9}" })
    }

    @Test func clusterWiderThanTheRoomIsDroppedWhole() throws {
        let family = "👩‍👩‍👧‍👦"
        let long = String(repeating: "a", count: Wire.maxTextBytes - 3) + family
        let cut = try title(after: .event(Event(stamp: stamp(1), change: .title(long))))
        #expect(cut == String(repeating: "a", count: Wire.maxTextBytes - 3))
    }

    @Test func shortTextIsUntouched() throws {
        #expect(try title(after: .event(Event(stamp: stamp(1), change: .title("zsh")))) == "zsh")
    }

    @Test func stateTextIsCutToo() throws {
        let long = String(repeating: "x", count: Wire.maxTextBytes * 3)
        let state = SessionState(
            stamp: stamp(1), session: session, agent: .idle, agentRevision: 0, agentSince: Timestamp(milliseconds: 0),
            title: long, workingDirectory: long, progress: nil, foreground: long, outputOffset: 0, inputAcked: 0, size: nil)
        guard case .state(let back) = try roundTrip(.state(state)) else {
            Issue.record("not state")
            return
        }
        #expect(back.title.utf8.count == Wire.maxTextBytes)
        #expect(back.workingDirectory?.utf8.count == Wire.maxTextBytes)
        #expect(back.foreground?.utf8.count == Wire.maxTextBytes)
    }

    @Test func notificationTextIsCutToo() throws {
        let long = String(repeating: "n", count: Wire.maxTextBytes + 1)
        let sent = Message.event(Event(stamp: stamp(1), change: .notification(DesktopNotification(title: long, body: long))))
        guard case .event(let event) = try roundTrip(sent), case .notification(let note) = event.change else {
            Issue.record("not a notification")
            return
        }
        #expect(note.title.utf8.count == Wire.maxTextBytes)
        #expect(note.body.utf8.count == Wire.maxTextBytes)
    }

    /// Written by hand, as a peer that never cuts its text would send it, so only the reading side can cut.
    @Test func textFromAPeerThatDoesNotCutIsCutWhenRead() throws {
        let long = String(repeating: "\u{E9}", count: 3000)
        let head = #"{"stamp":{"epoch":"01020304-0506-0708-090A-0B0C0D0E0F10","sequence":1},"change":"#
        let titled = try Message(decoding: frame(.event, json: head + #"{"kind":"title","title":""# + long + #""}}"#))
        let named = try Message(decoding: frame(.event, json: head + #"{"kind":"foreground","name":""# + long + #""}}"#))
        guard case .event(let first) = titled, case .title(let title) = first.change,
              case .event(let second) = named, case .foreground(let name?) = second.change
        else {
            Issue.record("not the events sent")
            return
        }
        #expect(title.utf8.count == Wire.maxTextBytes && title.allSatisfy { $0 == "\u{E9}" })
        #expect(name.utf8.count == Wire.maxTextBytes)
    }

    /// Measured on the wire, before any reader cuts it.
    @Test func longTextIsCutBeforeItIsSent() throws {
        let long = String(repeating: "x", count: Wire.maxTextBytes * 3)
        for change in [Event.Change.title(long), .foreground(long)] {
            var encoder = FrameEncoder(writesPreface: false)
            try encoder.encode(.event(Event(stamp: stamp(1), change: change)))
            let json = String(decoding: encoder.pending.dropFirst(FrameHeader.size), as: UTF8.self)
            #expect(json.contains(String(repeating: "x", count: Wire.maxTextBytes)))
            #expect(!json.contains(String(repeating: "x", count: Wire.maxTextBytes + 1)))
        }
    }
}

@Suite struct ControlPayloadTextTests {
    @Test(arguments: OtherEncoding.allCases)
    func controlPayloadsReadOnlyAsUTF8WithoutAByteOrderMark(encoding: OtherEncoding) throws {
        for message in jsonSamples {
            var encoder = FrameEncoder(writesPreface: false)
            try encoder.encode(message)
            let json = String(decoding: encoder.pending.dropFirst(FrameHeader.size), as: UTF8.self)
            expectMalformed(frame(message.type, encoding.bytes(of: json)), "\(message.type) in \(encoding)")
        }
    }

    @Test func invalidUTF8IsMalformedEvenInAValueNothingReads() throws {
        let head = Array(#"{"build":"pli 0.1.0","future":""#.utf8)
        let tail = Array(#"","version":1}"#.utf8)
        #expect(try Message(decoding: frame(.hello, head + Array("é🧵".utf8) + tail)) == .hello(Hello(build: "pli 0.1.0")))
        for broken: [UInt8] in [[0xC0, 0x80], [0xED, 0xA0, 0x80], [0xF4, 0x90, 0x80, 0x80], [0xE2, 0x82], [0x80], [0xFF]] {
            expectMalformed(frame(.hello, head + broken + tail), "\(hex(broken))")
        }
    }
}
