import Foundation

/// Writes frames into one reusable buffer that is also the connection's send queue.
///
/// Write ``pending`` to the socket, then ``consume(_:)`` the count it took. ``discardUnsent()`` drops every frame
/// not yet started, for a client that fell behind, and keeps a frame already partly written, so the stream keeps
/// its framing. Sequence numbers of dropped frames are not reused. A frame that cannot be encoded leaves the buffer
/// and the sequence as they were.
public struct FrameEncoder: Sendable {
    public let major: UInt16
    public private(set) var nextSequence: UInt32 = 0

    private var storage: [UInt8] = []
    private var start = 0
    private var unitStart = 0
    private var holdsPreface: Bool

    private static let retainedCapacity = 256 * 1024

    public init(major: UInt16 = Wire.major, writesPreface: Bool = true) {
        self.major = major
        holdsPreface = writesPreface
        if writesPreface {
            Preface(major: major).append(to: &storage)
        }
    }

    public var pendingCount: Int { storage.count - start }

    /// Unsent bytes. Holding this slice across a later call makes that call copy the buffer.
    public var pending: ArraySlice<UInt8> { storage[start...] }

    public mutating func consume(_ count: Int) {
        guard count > 0 else { return }
        start += min(count, pendingCount)
        while unitStart < start {
            let end = unitStart + unitSize(at: unitStart)
            guard end <= start else { break }
            unitStart = end
        }
        compact()
    }

    public mutating func discardUnsent() {
        discardUnsent(keeping: { _ in false })
    }

    /// Drops unstarted frames the same way but keeps those whose type `kept` accepts, in their order, so a client
    /// that fell behind still gets the replies to its own frames.
    public mutating func discardUnsent(keeping kept: (MessageType) -> Bool) {
        var end = unitStart < start ? unitStart + unitSize(at: unitStart) : start
        if holdsPreface {
            end = max(end, Preface.size)
        }
        var next = end
        while next < storage.count {
            let size = unitSize(at: next)
            if kept(MessageType(rawValue: storage.littleEndian(at: next + 4, as: UInt16.self))) {
                if next != end {
                    storage.withUnsafeMutableBytes { raw in
                        guard let base = raw.baseAddress else { return }
                        memmove(base + end, base + next, size)
                    }
                }
                end += size
            }
            next += size
        }
        storage.removeSubrange(end...)
        compact()
    }

    public mutating func encode(_ message: Message, channel: UInt16 = 0) throws(EncodeError) {
        switch message {
        case .hello(let hello): try appendJSON(hello, .hello, channel)
        case .unsupported(let unsupported): try appendJSON(unsupported, .unsupported, channel)
        case .refused(let refused): try appendJSON(refused, .refused, channel)
        case .attach(let attach): try appendJSON(attach, .attach, channel)
        case .resize(let size): try appendJSON(size, .resize, channel)
        case .event(let event): try appendJSON(event, .event, channel)
        case .state(let state): try appendJSON(state, .state, channel)
        case .ack(let ack): try appendJSON(ack, .ack, channel)
        case .key(let key): try appendJSON(key, .key, channel)
        case .paste(let paste): try appendJSON(paste, .paste, channel)
        case .focus(let focus): try appendJSON(focus, .focus, channel)
        case .mouse(let mouse): try appendJSON(mouse, .mouse, channel)
        case .snapshot(let chunk): try appendSnapshot(chunk, channel)
        case .output(let output):
            guard output.bytes.count <= Output.maxBytes else { throw .payloadTooLarge(.output, 8 + output.bytes.count) }
            output.bytes.withUnsafeBytes { appendCounted(.output, channel, output.offset, $0) }
        case .input(let input): try encodeInput(sequence: input.sequence, bytes: input.bytes, channel: channel)
        case .inputAck(let sequence): encodeInputAck(sequence: sequence, channel: channel)
        case .resync: appendHeader(.resync, channel, length: 0)
        case .close: appendHeader(.close, channel, length: 0)
        }
    }

    public mutating func encode(_ colors: TerminalColors, channel: UInt16 = 0) throws(EncodeError) {
        try appendJSON(colors, .appearance, channel)
    }

    /// Writes `bytes` as Output frames, split at the frame bound, and returns the offset after the last byte.
    @discardableResult
    public mutating func encodeOutput(offset: UInt64, bytes: some Collection<UInt8>, channel: UInt16 = 0) -> UInt64 {
        let written = bytes.withContiguousStorageIfAvailable { buffer in
            encodeOutput(offset: offset, raw: UnsafeRawBufferPointer(buffer), channel: channel)
        }
        if let written { return written }
        return Array(bytes).withUnsafeBytes { encodeOutput(offset: offset, raw: $0, channel: channel) }
    }

    public mutating func encodeInput(sequence: UInt64, bytes: some Collection<UInt8>, channel: UInt16 = 0) throws(EncodeError) {
        let count = bytes.count
        guard count <= Input.maxBytes else { throw .payloadTooLarge(.input, 8 + count) }
        let written: Void? = bytes.withContiguousStorageIfAvailable { buffer in
            appendCounted(.input, channel, sequence, UnsafeRawBufferPointer(buffer))
        }
        if written == nil {
            Array(bytes).withUnsafeBytes { appendCounted(.input, channel, sequence, $0) }
        }
    }

    public mutating func encodeInputAck(sequence: UInt64, channel: UInt16 = 0) {
        appendHeader(.inputAck, channel, length: 8)
        storage.appendLittleEndian(sequence)
    }

    private mutating func appendHeader(_ type: MessageType, _ channel: UInt16, length: Int) {
        FrameHeader(length: UInt32(length), type: type, channel: channel, sequence: nextSequence).append(to: &storage)
        nextSequence &+= 1
    }

    /// Generic collections reach here as raw bytes, so a caller in another module copies with one memcpy
    /// instead of an unspecialized element loop.
    private mutating func encodeOutput(offset: UInt64, raw bytes: UnsafeRawBufferPointer, channel: UInt16) -> UInt64 {
        var offset = offset
        var rest = bytes[...]
        while !rest.isEmpty {
            let piece = UnsafeRawBufferPointer(rebasing: rest.prefix(Output.maxBytes))
            appendCounted(.output, channel, offset, piece)
            offset &+= UInt64(piece.count)
            rest = rest.dropFirst(piece.count)
        }
        return offset
    }

    private mutating func appendCounted(_ type: MessageType, _ channel: UInt16, _ count: UInt64, _ bytes: UnsafeRawBufferPointer) {
        appendHeader(type, channel, length: 8 + bytes.count)
        storage.appendLittleEndian(count)
        storage.append(contentsOf: bytes)
    }

    private mutating func appendSnapshot(_ chunk: SnapshotChunk, _ channel: UInt16) throws(EncodeError) {
        let length = SnapshotChunk.headerSize + chunk.data.count
        guard length <= Wire.maxPayload else { throw .payloadTooLarge(.snapshot, length) }
        appendHeader(.snapshot, channel, length: length)
        storage.append(chunk.format.code)
        storage.append(chunk.isLast ? 1 : 0)
        storage.appendLittleEndian(UInt16(0))
        storage.appendLittleEndian(chunk.index)
        storage.appendLittleEndian(chunk.offset)
        storage.append(contentsOf: chunk.data)
    }

    private mutating func appendJSON(_ value: some Encodable, _ type: MessageType, _ channel: UInt16) throws(EncodeError) {
        let data: Data
        do {
            data = try Coding.encoder.encode(value)
        } catch {
            throw .json(type, Coding.describe(error))
        }
        guard data.count <= Wire.maxPayload else { throw .payloadTooLarge(type, data.count) }
        appendHeader(type, channel, length: data.count)
        storage.append(contentsOf: data)
    }

    private func unitSize(at index: Int) -> Int {
        if holdsPreface, index == 0 { return Preface.size }
        return FrameHeader.size + Int(storage.littleEndian(at: index, as: UInt32.self))
    }

    private mutating func compact() {
        if start == storage.count {
            storage.removeAll(keepingCapacity: storage.capacity <= Self.retainedCapacity)
            start = 0
            unitStart = 0
            holdsPreface = false
        } else if unitStart > 0, unitStart >= storage.count / 2 {
            storage.removeSubrange(0 ..< unitStart)
            start -= unitStart
            unitStart = 0
            holdsPreface = false
        }
    }
}

/// The size in `payloadTooLarge` is the payload the frame would have carried.
public enum EncodeError: Error, Hashable, Sendable {
    case payloadTooLarge(MessageType, Int)
    case json(MessageType, String)
}
