import Testing
import PliProtocol

private func frameBytes(type: UInt16, channel: UInt16 = 0, sequence: UInt32 = 0, payload: [UInt8]) -> [UInt8] {
    var out: [UInt8] = []
    FrameHeader(length: UInt32(payload.count), type: MessageType(rawValue: type), channel: channel, sequence: sequence)
        .append(to: &out)
    out += payload
    return out
}

private let preface: [UInt8] = bytes("70 6c 69 00 01 00 00 00")

/// The buffer is private, and its capacity is what the decoder's memory promise is about.
private func storageCapacity(_ decoder: FrameDecoder) -> Int? {
    (Mirror(reflecting: decoder).descendant("storage") as? [UInt8])?.capacity
}

@Suite struct FrameDecoderTests {
    @Test func returnsNothingUntilAFrameIsWhole() throws {
        var decoder = FrameDecoder()
        #expect(try decoder.next() == nil)
        decoder.append(preface)
        #expect(try decoder.next() == nil)
        let frame = frameBytes(type: 0x0103, payload: [1, 2, 3])
        decoder.append(frame.prefix(11))
        #expect(try decoder.next() == nil)
        decoder.append(frame.dropFirst(11).prefix(2))
        #expect(try decoder.next() == nil)
        decoder.append(frame.dropFirst(13))
        let decoded = try #require(try decoder.next())
        #expect(decoded.header.type == .output)
        #expect(Array(decoded.payload) == [1, 2, 3])
        #expect(try decoder.next() == nil)
    }

    @Test func readsTheHeaderFields() throws {
        let stream = preface + frameBytes(type: 0x0201, channel: 9, sequence: 0xDEAD_BEEF, payload: [7])
        let frames = try decodeAll(stream, chunks: [stream.count])
        #expect(frames.count == 1)
        #expect(frames[0].header == FrameHeader(length: 1, type: .event, channel: 9, sequence: 0xDEAD_BEEF))
    }

    @Test func manyFramesInOneChunk() throws {
        var stream = preface
        for index in 0 ..< 50 {
            stream += frameBytes(type: 0x0103, sequence: UInt32(index), payload: Array(repeating: UInt8(index), count: index))
        }
        let frames = try decodeAll(stream, chunks: [stream.count])
        #expect(frames.count == 50)
        for (index, frame) in frames.enumerated() {
            #expect(frame.header.sequence == UInt32(index))
            #expect(Array(frame.payload) == Array(repeating: UInt8(index), count: index))
        }
    }

    @Test func oneByteAtATime() throws {
        var stream = preface
        for index in 0 ..< 10 {
            stream += frameBytes(type: 0x0104, sequence: UInt32(index), payload: [UInt8](repeating: 0xAB, count: index * 3))
        }
        let frames = try decodeAll(stream, chunks: Array(repeating: 1, count: stream.count))
        #expect(frames.map(\.header.sequence) == Array(0 ..< 10))
    }

    @Test func emptyPayloadIsAFrame() throws {
        let frames = try decodeAll(preface + frameBytes(type: 0x0108, payload: []), chunks: [100])
        #expect(frames.count == 1)
        #expect(frames[0].payload.isEmpty)
    }

    @Test func acceptsAPayloadOfExactlyTheBound() throws {
        let payload = [UInt8](repeating: 0x5A, count: Wire.maxPayload)
        let stream = preface + frameBytes(type: 0x0103, payload: payload)
        let frames = try decodeAll(stream, chunks: [4096, 65_536, 1 << 20])
        #expect(frames.count == 1)
        #expect(frames[0].payload.count == Wire.maxPayload)
    }

    @Test func rejectsAPayloadOverTheBoundFromTheHeaderAlone() {
        var decoder = FrameDecoder()
        decoder.append(preface)
        var header: [UInt8] = []
        FrameHeader(length: UInt32(Wire.maxPayload + 1), type: .output, channel: 0, sequence: 0).append(to: &header)
        decoder.append(header)
        #expect(throws: FrameError.payloadTooLarge(UInt32(Wire.maxPayload + 1))) { try decoder.next() }
    }

    @Test(arguments: [UInt32(Wire.maxPayload + 1), 0x7FFF_FFFF, UInt32.max])
    func rejectsEveryOversizedLength(length: UInt32) {
        var decoder = FrameDecoder()
        var stream = preface
        FrameHeader(length: length, type: .input, channel: 0, sequence: 0).append(to: &stream)
        decoder.append(stream)
        #expect(throws: FrameError.payloadTooLarge(length)) { try decoder.next() }
    }

    @Test func failureIsSticky() {
        var decoder = FrameDecoder()
        decoder.append(bytes("41 42 43 44 01 00 00 00"))
        #expect(throws: FrameError.badMagic) { try decoder.next() }
        decoder.append(preface + frameBytes(type: 0x0103, payload: [1]))
        #expect(throws: FrameError.badMagic) { try decoder.next() }
        #expect(decoder.failure == .badMagic)
    }

    @Test func rejectsBadMagicBeforeAllEightBytesArrive() {
        var decoder = FrameDecoder()
        decoder.append([0x47])
        #expect(throws: FrameError.badMagic) { try decoder.next() }
    }

    @Test func rejectsAnotherMajorVersion() {
        var decoder = FrameDecoder()
        decoder.append(bytes("70 6c 69 00 02 00 00 00"))
        #expect(throws: FrameError.majorMismatch(local: 1, remote: 2)) { try decoder.next() }
    }

    @Test func recordsTheRemoteMajorAfterThePreface() throws {
        var decoder = FrameDecoder()
        #expect(decoder.remoteMajor == nil)
        decoder.append(preface)
        #expect(try decoder.next() == nil)
        #expect(decoder.remoteMajor == 1)
    }

    @Test func canSkipThePreface() throws {
        let frames = try decodeAll(frameBytes(type: 0x0001, payload: [9]), chunks: [3, 3, 3, 3, 3], expectsPreface: false)
        #expect(frames.count == 1)
        #expect(frames[0].header.type == .hello)
    }

    @Test func framesSurviveLaterAppends() throws {
        var decoder = FrameDecoder()
        decoder.append(preface + frameBytes(type: 0x0103, payload: [1, 2, 3, 4]))
        let first = try #require(try decoder.next())
        for _ in 0 ..< 64 {
            decoder.append(frameBytes(type: 0x0103, payload: [UInt8](repeating: 9, count: 1000)))
            _ = try decoder.next()
        }
        #expect(Array(first.payload) == [1, 2, 3, 4])
    }

    @Test func buffersOnlyWhatIsUnread() throws {
        var decoder = FrameDecoder()
        decoder.append(preface)
        for _ in 0 ..< 1000 {
            decoder.append(frameBytes(type: 0x0103, payload: [UInt8](repeating: 1, count: 4000)))
            #expect(try decoder.next() != nil)
        }
        #expect(decoder.bufferedCount == 0)
        decoder.append(frameBytes(type: 0x0103, payload: [1, 2]).prefix(5))
        #expect(try decoder.next() == nil)
        #expect(decoder.bufferedCount == 5)
    }

    /// A session that goes quiet after a large frame may never send the read that would release its buffer.
    @Test func aDrainedLargeBufferIsReleasedBeforeTheNextRead() throws {
        var encoder = FrameEncoder()
        encoder.encodeOutput(offset: 0, bytes: [UInt8](repeating: 0x41, count: Output.maxBytes))
        let stream = Array(encoder.pending)
        var decoder = FrameDecoder()
        var frames: [Frame] = []
        for start in stride(from: 0, to: stream.count, by: 64 << 10) {
            decoder.append(stream[start ..< min(stream.count, start + (64 << 10))])
            while let frame = try decoder.next() {
                frames.append(frame)
            }
        }
        let capacity = try #require(storageCapacity(decoder))
        #expect(decoder.bufferedCount == 0)
        #expect(capacity <= 256 << 10)
        #expect(frames.count == 1)
        #expect(frames.first?.payload.dropFirst(8).allSatisfy { $0 == 0x41 } == true)
    }
}

@Suite struct FrameDecoderFuzzTests {
    /// Valid frames, cut at random points, decode to exactly what went in.
    @Test(arguments: 0 ..< 40)
    func randomSplitsOfValidFrames(seed: Int) throws {
        var rng = SeededGenerator(seed: UInt64(seed) &* 0x1234_5678_9ABC_DEF1 &+ 1)
        var stream = preface
        var expected: [(FrameHeader, [UInt8])] = []
        for index in 0 ..< Int.random(in: 1 ... 60, using: &rng) {
            let size = Bool.random(using: &rng) ? Int.random(in: 0 ... 64, using: &rng) : Int.random(in: 0 ... 20_000, using: &rng)
            let payload = (0 ..< size).map { _ in UInt8.random(in: 0 ... 255, using: &rng) }
            let header = FrameHeader(
                length: UInt32(size),
                type: MessageType(rawValue: UInt16.random(in: 0 ... UInt16.max, using: &rng)),
                channel: UInt16.random(in: 0 ... UInt16.max, using: &rng),
                sequence: UInt32(index))
            header.append(to: &stream)
            stream += payload
            expected.append((header, payload))
        }
        let chunks = (0 ..< 400).map { _ in Int.random(in: 1 ... 9000, using: &rng) }
        let frames = try decodeAll(stream, chunks: chunks)
        #expect(frames.count == expected.count)
        for (frame, want) in zip(frames, expected) {
            #expect(frame.header == want.0)
            #expect(Array(frame.payload) == want.1)
        }
    }

    /// Random bytes after a valid preface never crash and never yield a frame over the bound.
    @Test(arguments: 0 ..< 200)
    func randomBytesNeverCrashOrOverflow(seed: Int) {
        var rng = SeededGenerator(seed: UInt64(seed) &+ 0xF00D)
        let count = Int.random(in: 0 ... 30_000, using: &rng)
        var stream = Bool.random(using: &rng) ? preface : []
        stream += (0 ..< count).map { _ in
            // Small lengths keep some random headers decodable.
            UInt8.random(in: 0 ... (Bool.random(using: &rng) ? 3 : 255), using: &rng)
        }
        var decoder = FrameDecoder()
        var index = 0
        var failed = false
        while index < stream.count, !failed {
            let end = min(stream.count, index + Int.random(in: 1 ... 700, using: &rng))
            decoder.append(stream[index ..< end])
            index = end
            do {
                while let frame = try decoder.next() {
                    #expect(frame.payload.count <= Wire.maxPayload)
                    #expect(Int(frame.header.length) == frame.payload.count)
                }
            } catch {
                failed = true
                if case .payloadTooLarge(let length) = error {
                    #expect(Int(length) > Wire.maxPayload)
                }
            }
        }
    }

    /// Oversized declared lengths are refused whatever surrounds them.
    @Test(arguments: 0 ..< 50)
    func oversizedFramesAreNeverAccepted(seed: Int) {
        var rng = SeededGenerator(seed: UInt64(seed) &+ 77)
        var stream = preface
        let leading = Int.random(in: 0 ... 5, using: &rng)
        for _ in 0 ..< leading {
            stream += frameBytes(type: 0x0103, payload: [UInt8](repeating: 1, count: Int.random(in: 0 ... 300, using: &rng)))
        }
        let length = UInt32.random(in: UInt32(Wire.maxPayload + 1) ... UInt32.max, using: &rng)
        FrameHeader(length: length, type: .output, channel: 0, sequence: 0).append(to: &stream)
        stream += (0 ..< Int.random(in: 0 ... 5000, using: &rng)).map { _ in UInt8.random(in: 0 ... 255, using: &rng) }

        var decoder = FrameDecoder()
        var accepted = 0
        var index = 0
        var caught: FrameError?
        while index < stream.count, caught == nil {
            let end = min(stream.count, index + Int.random(in: 1 ... 64, using: &rng))
            decoder.append(stream[index ..< end])
            index = end
            do {
                while try decoder.next() != nil { accepted += 1 }
            } catch {
                caught = error
            }
        }
        #expect(accepted == leading)
        #expect(caught == .payloadTooLarge(length))
    }
}
