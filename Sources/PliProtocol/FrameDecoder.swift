/// Reads frames from a byte stream that arrives in chunks of any size. A chunk may end inside a frame or hold many.
///
/// Call ``append(_:)`` with each chunk read, then ``next()`` until it returns nil.
/// A declared payload over ``Wire/maxPayload`` is refused from its header alone, before any of it is buffered.
/// Every error is final: once the framing is lost, each later call to ``next()`` throws the same error.
public struct FrameDecoder: Sendable {
    public let major: UInt16
    /// The peer's major version, once its preface has been read.
    public private(set) var remoteMajor: UInt16?
    /// The error that ended the stream, if any.
    public private(set) var failure: FrameError?

    private var storage: [UInt8] = []
    private var start = 0
    private var needsPreface: Bool

    /// Storage capacity kept across an empty buffer. Anything larger is released as soon as its last frame is
    /// read, so one large frame does not pin a megabyte for the life of a connection that then goes quiet.
    private static let retainedCapacity = 256 * 1024

    public init(major: UInt16 = Wire.major, expectsPreface: Bool = true) {
        self.major = major
        needsPreface = expectsPreface
    }

    /// Unread bytes held, including any partial frame.
    public var bufferedCount: Int { storage.count - start }

    public mutating func append(_ bytes: some Collection<UInt8>) {
        guard failure == nil else { return }
        compact()
        storage.append(contentsOf: bytes)
    }

    /// The next whole frame, or nil when more bytes are needed.
    public mutating func next() throws(FrameError) -> Frame? {
        if let failure { throw failure }
        do {
            return try parse()
        } catch {
            failure = error
            storage = []
            start = 0
            throw error
        }
    }

    private mutating func parse() throws(FrameError) -> Frame? {
        if needsPreface {
            let available = storage[start...]
            guard Preface.couldStart(available) else { throw .badMagic }
            guard available.count >= Preface.size else { return nil }
            let preface = try Preface(decoding: available)
            guard preface.major == major else { throw .majorMismatch(local: major, remote: preface.major) }
            remoteMajor = preface.major
            start += Preface.size
            needsPreface = false
        }
        guard bufferedCount >= FrameHeader.size else { return nil }
        let header = FrameHeader(reading: storage, at: start)
        guard header.length <= Wire.maxPayload else { throw .payloadTooLarge(header.length) }
        let end = start + FrameHeader.size + Int(header.length)
        guard end <= storage.count else { return nil }
        let payload = storage[(start + FrameHeader.size) ..< end]
        start = end
        if start == storage.count, storage.capacity > Self.retainedCapacity {
            storage = []
            start = 0
        }
        return Frame(header: header, payload: payload)
    }

    private mutating func compact() {
        guard start > 0 else { return }
        if start == storage.count {
            storage.removeAll(keepingCapacity: storage.capacity <= Self.retainedCapacity)
            start = 0
        } else if start >= storage.count / 2 {
            storage.removeSubrange(0 ..< start)
            start = 0
        }
    }
}
