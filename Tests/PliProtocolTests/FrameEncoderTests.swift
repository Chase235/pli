import Foundation
import Testing
import PliProtocol

private let preface = "70 6c 69 00 01 00 00 00"

private func frames(in encoder: FrameEncoder, expectsPreface: Bool = true) throws -> [Frame] {
    try decodeAll(Array(encoder.pending), chunks: [encoder.pendingCount], expectsPreface: expectsPreface)
}

@Suite struct FrameEncoderTests {
    @Test func startsWithThePreface() {
        #expect(hex(FrameEncoder().pending) == preface)
        #expect(FrameEncoder(writesPreface: false).pendingCount == 0)
    }

    @Test func outputLayoutIsOffsetThenBytes() {
        var encoder = FrameEncoder(writesPreface: false)
        encoder.encodeOutput(offset: 0x0102_0304_0506_0708, bytes: [0xAA, 0xBB])
        #expect(hex(encoder.pending) == "0a 00 00 00 03 01 00 00 00 00 00 00 08 07 06 05 04 03 02 01 aa bb")
    }

    @Test func inputLayoutIsSequenceThenBytes() throws {
        var encoder = FrameEncoder(writesPreface: false)
        try encoder.encodeInput(sequence: 5, bytes: [0x79], channel: 2)
        #expect(hex(encoder.pending) == "09 00 00 00 04 01 02 00 00 00 00 00 05 00 00 00 00 00 00 00 79")
    }

    @Test func inputAckIsEightBytes() {
        var encoder = FrameEncoder(writesPreface: false)
        encoder.encodeInputAck(sequence: 0x0100)
        #expect(hex(encoder.pending) == "08 00 00 00 05 01 00 00 00 00 00 00 00 01 00 00 00 00 00 00")
    }

    @Test func emptyMessagesHaveEmptyPayloads() throws {
        var encoder = FrameEncoder(writesPreface: false)
        try encoder.encode(.resync)
        try encoder.encode(.close)
        #expect(hex(encoder.pending) == "00 00 00 00 07 01 00 00 00 00 00 00 00 00 00 00 08 01 00 00 01 00 00 00")
    }

    @Test func numbersFramesFromZero() throws {
        var encoder = FrameEncoder()
        try encoder.encode(.close)
        encoder.encodeOutput(offset: 0, bytes: [1])
        try encoder.encodeInput(sequence: 1, bytes: [2])
        encoder.encodeInputAck(sequence: 1)
        #expect(try frames(in: encoder).map(\.header.sequence) == [0, 1, 2, 3])
        #expect(encoder.nextSequence == 4)
    }

    @Test func outputOverTheBoundSplitsWithContinuousOffsets() throws {
        var encoder = FrameEncoder()
        let data = (0 ..< (Wire.maxPayload * 2 + 777)).map { UInt8(truncatingIfNeeded: $0 &* 31) }
        let end = encoder.encodeOutput(offset: 1000, bytes: data)
        #expect(end == 1000 + UInt64(data.count))
        var rebuilt: [UInt8] = []
        var expectedOffset: UInt64 = 1000
        for frame in try frames(in: encoder) {
            #expect(frame.payload.count <= Wire.maxPayload)
            guard case .output(let output) = try Message(decoding: frame) else {
                Issue.record("not output")
                continue
            }
            #expect(output.offset == expectedOffset)
            expectedOffset += UInt64(output.bytes.count)
            rebuilt += output.bytes
        }
        #expect(rebuilt == data)
    }

    @Test func acceptsAnyCollectionOfBytes() throws {
        let bytes: [UInt8] = Array(0 ... 200)
        var reference = FrameEncoder(writesPreface: false)
        reference.encodeOutput(offset: 3, bytes: bytes)
        try reference.encodeInput(sequence: 4, bytes: bytes)
        let expected = Array(reference.pending)

        var lazy = FrameEncoder(writesPreface: false)
        lazy.encodeOutput(offset: 3, bytes: bytes.lazy.map { $0 })
        try lazy.encodeInput(sequence: 4, bytes: bytes.lazy.map { $0 })
        #expect(Array(lazy.pending) == expected)

        var raw = FrameEncoder(writesPreface: false)
        try bytes.withUnsafeBytes { buffer in
            raw.encodeOutput(offset: 3, bytes: buffer)
            try raw.encodeInput(sequence: 4, bytes: buffer)
        }
        #expect(Array(raw.pending) == expected)

        var data = FrameEncoder(writesPreface: false)
        data.encodeOutput(offset: 3, bytes: Data(bytes))
        try data.encodeInput(sequence: 4, bytes: Data(bytes))
        #expect(Array(data.pending) == expected)
    }

    @Test func outputOfNothingWritesNothing() {
        var encoder = FrameEncoder(writesPreface: false)
        #expect(encoder.encodeOutput(offset: 9, bytes: [UInt8]()) == 9)
        #expect(encoder.pendingCount == 0)
        #expect(encoder.nextSequence == 0)
    }

    @Test func inputAtTheBoundFits() throws {
        var encoder = FrameEncoder(writesPreface: false)
        try encoder.encodeInput(sequence: 1, bytes: [UInt8](repeating: 1, count: Input.maxBytes))
        #expect(encoder.pendingCount == FrameHeader.size + Wire.maxPayload)
    }

    @Test func oversizedFramesThrowAndWriteNothing() throws {
        var encoder = FrameEncoder()
        try encoder.encode(.close)
        let before = Array(encoder.pending)
        let big = [UInt8](repeating: 1, count: Input.maxBytes + 1)
        #expect(throws: EncodeError.payloadTooLarge(.input, Wire.maxPayload + 1)) {
            try encoder.encodeInput(sequence: 1, bytes: big)
        }
        #expect(throws: EncodeError.payloadTooLarge(.output, Wire.maxPayload + 1)) {
            try encoder.encode(.output(Output(offset: 0, bytes: big)))
        }
        let chunk = SnapshotChunk(format: .vtReplay, offset: 0, index: 0, isLast: true, data: big[...])
        #expect(throws: EncodeError.payloadTooLarge(.snapshot, SnapshotChunk.headerSize + big.count)) {
            try encoder.encode(.snapshot(chunk))
        }
        #expect(Array(encoder.pending) == before)
        #expect(encoder.nextSequence == 1)
    }

    @Test func consumeDropsSentBytes() throws {
        var encoder = FrameEncoder()
        encoder.encodeOutput(offset: 0, bytes: [1, 2, 3])
        let all = Array(encoder.pending)
        encoder.consume(5)
        #expect(Array(encoder.pending) == Array(all.dropFirst(5)))
        encoder.consume(0)
        encoder.consume(-3)
        #expect(encoder.pendingCount == all.count - 5)
        encoder.consume(1000)
        #expect(encoder.pendingCount == 0)
        encoder.encodeOutput(offset: 3, bytes: [4])
        let frame = try #require(try decodeAll(Array(encoder.pending), chunks: [100], expectsPreface: false).first)
        #expect(frame.header.sequence == 1)
    }

    @Test func reusesItsBufferAcrossManyFrames() throws {
        var encoder = FrameEncoder(writesPreface: false)
        for round in 0 ..< 2000 {
            encoder.encodeOutput(offset: UInt64(round), bytes: [UInt8(truncatingIfNeeded: round)])
            let sent = encoder.pendingCount
            encoder.consume(sent)
            #expect(encoder.pendingCount == 0)
        }
        #expect(encoder.nextSequence == 2000)
    }

    @Test func discardUnsentKeepsAFramePartlyWritten() throws {
        var encoder = FrameEncoder()
        encoder.encodeOutput(offset: 0, bytes: [UInt8](repeating: 7, count: 100))
        encoder.encodeOutput(offset: 100, bytes: [UInt8](repeating: 8, count: 100))
        encoder.encodeOutput(offset: 200, bytes: [UInt8](repeating: 9, count: 100))
        let firstFrameEnd = Preface.size + FrameHeader.size + 8 + 100
        var sent = Array(encoder.pending.prefix(firstFrameEnd + 30))
        encoder.consume(sent.count)
        encoder.discardUnsent()
        sent += encoder.pending
        let decoded = try decodeAll(sent, chunks: [sent.count])
        #expect(decoded.count == 2)
        #expect(decoded.map(\.header.sequence) == [0, 1])
        #expect(encoder.pendingCount == FrameHeader.size + 8 + 100 - 30)
    }

    @Test func discardUnsentAtABoundaryDropsEverythingUnsent() throws {
        var encoder = FrameEncoder()
        encoder.encodeOutput(offset: 0, bytes: [1, 2])
        let firstEnd = encoder.pendingCount
        encoder.encodeOutput(offset: 2, bytes: [3, 4])
        encoder.consume(firstEnd)
        encoder.discardUnsent()
        #expect(encoder.pendingCount == 0)
        encoder.encodeOutput(offset: 2, bytes: [5])
        let frames = try decodeAll(Array(encoder.pending), chunks: [64], expectsPreface: false)
        #expect(frames.count == 1)
        #expect(frames[0].header.sequence == 2)
    }

    @Test func discardUnsentNeverDropsThePreface() throws {
        var encoder = FrameEncoder()
        encoder.encodeOutput(offset: 0, bytes: [1])
        encoder.discardUnsent()
        #expect(hex(encoder.pending) == preface)
        encoder.consume(3)
        encoder.discardUnsent()
        #expect(encoder.pendingCount == Preface.size - 3)
    }

    @Test func discardUnsentCanKeepChosenTypesInTheirOrder() throws {
        var encoder = FrameEncoder()
        encoder.encodeOutput(offset: 0, bytes: [UInt8](repeating: 7, count: 100))
        encoder.encodeInputAck(sequence: 1)
        encoder.encodeOutput(offset: 100, bytes: [8])
        try encoder.encode(.refused(Refused(type: .input, sequence: 4, reason: .busy)))
        try encoder.encode(.resync)
        encoder.encodeInputAck(sequence: 2)
        var sent = Array(encoder.pending.prefix(Preface.size + 30))
        encoder.consume(sent.count)
        encoder.discardUnsent(keeping: { $0 == .inputAck || $0 == .refused })
        try encoder.encode(.close)
        sent += encoder.pending
        let decoded = try decodeAll(sent, chunks: [sent.count])
        #expect(decoded.map(\.header.type) == [.output, .inputAck, .refused, .inputAck, .close])
        #expect(decoded.map(\.header.sequence) == [0, 1, 3, 5, 6])
        #expect(try decoded.dropFirst().dropLast().map { try Message(decoding: $0) } == [
            .inputAck(sequence: 1), .refused(Refused(type: .input, sequence: 4, reason: .busy)), .inputAck(sequence: 2),
        ])
    }

    @Test func discardUnsentKeepingSomeTypesAfterManyConsumes() throws {
        var encoder = FrameEncoder()
        var sent: [UInt8] = []
        var acked: [UInt64] = []
        var rng = SeededGenerator(seed: 7)
        for round in 0 ..< 400 {
            if round % 3 == 0 {
                encoder.encodeInputAck(sequence: UInt64(round))
                acked.append(UInt64(round))
            } else {
                encoder.encodeOutput(offset: UInt64(round), bytes: [UInt8](repeating: 1, count: Int.random(in: 1 ... 500, using: &rng)))
            }
            let take = Int.random(in: 0 ... encoder.pendingCount, using: &rng)
            sent += encoder.pending.prefix(take)
            encoder.consume(take)
            if round % 5 == 0 { encoder.discardUnsent(keeping: { $0 == .inputAck }) }
        }
        sent += encoder.pending
        let messages = try decodeAll(sent, chunks: [613]).map { try Message(decoding: $0) }
        let received = messages.compactMap { message -> UInt64? in
            if case .inputAck(let sequence) = message { return sequence }
            return nil
        }
        #expect(received == acked)
    }

    @Test func discardUnsentAfterManyConsumes() throws {
        var encoder = FrameEncoder()
        var sent: [UInt8] = []
        var rng = SeededGenerator(seed: 42)
        for round in 0 ..< 300 {
            encoder.encodeOutput(offset: UInt64(round), bytes: [UInt8](repeating: 1, count: Int.random(in: 1 ... 500, using: &rng)))
            let take = Int.random(in: 0 ... encoder.pendingCount, using: &rng)
            sent += encoder.pending.prefix(take)
            encoder.consume(take)
            if round % 7 == 0 { encoder.discardUnsent() }
        }
        sent += encoder.pending
        let frames = try decodeAll(sent, chunks: [977])
        let sequences = frames.map(\.header.sequence)
        #expect(sequences == sequences.sorted())
        #expect(!frames.isEmpty)
        #expect(frames.allSatisfy { $0.header.type == .output })
    }
}
