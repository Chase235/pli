/// Cuts one snapshot into chunks that each fit a frame. An empty snapshot is still one chunk, so the client
/// learns the offset it covers.
public struct SnapshotChunks: Sequence, Sendable {
    public static let defaultChunkSize = 64 * 1024

    public let format: SnapshotFormat
    public let offset: UInt64
    public let data: ArraySlice<UInt8>
    public let chunkSize: Int

    public init(format: SnapshotFormat, offset: UInt64, data: ArraySlice<UInt8>, chunkSize: Int = defaultChunkSize) {
        self.format = format
        self.offset = offset
        self.data = data
        self.chunkSize = Swift.min(Swift.max(chunkSize, 1), SnapshotChunk.maxData)
    }

    public init(format: SnapshotFormat, offset: UInt64, data: [UInt8], chunkSize: Int = defaultChunkSize) {
        self.init(format: format, offset: offset, data: data[...], chunkSize: chunkSize)
    }

    public var count: Int { Swift.max(1, (data.count + chunkSize - 1) / chunkSize) }

    public func makeIterator() -> Iterator {
        Iterator(chunks: self)
    }

    public struct Iterator: IteratorProtocol, Sendable {
        let chunks: SnapshotChunks
        var index = 0

        public mutating func next() -> SnapshotChunk? {
            guard index < chunks.count else { return nil }
            let lower = chunks.data.startIndex + index * chunks.chunkSize
            let upper = Swift.min(chunks.data.endIndex, lower + chunks.chunkSize)
            let chunk = SnapshotChunk(
                format: chunks.format, offset: chunks.offset, index: UInt32(truncatingIfNeeded: index),
                isLast: index == chunks.count - 1, data: chunks.data[lower ..< upper])
            index += 1
            return chunk
        }
    }
}

/// Checks a client's incoming snapshot chunk by chunk without buffering it. A `vt-replay` chunk's data can go
/// straight to the terminal. A `ghostty-snapshot` restores only from its whole bytes, so the client collects its
/// chunks until the last. Chunk zero always starts a new snapshot. After an error the receiver waits for a new
/// chunk zero.
public struct SnapshotReceiver: Hashable, Sendable {
    public enum Step: Hashable, Sendable {
        case more
        case complete(offset: UInt64)
    }

    private struct Progress: Hashable, Sendable {
        var format: SnapshotFormat
        var offset: UInt64
        var next: UInt32
    }

    /// Never the chunk itself, whose data can run to a megabyte.
    private var progress: Progress?

    public init() {}

    public var isReceiving: Bool { progress != nil }

    public mutating func reset() {
        progress = nil
    }

    public mutating func accept(_ chunk: SnapshotChunk) throws(SnapshotError) -> Step {
        if chunk.index != 0 {
            guard let progress, chunk.index == progress.next else {
                let wanted = progress?.next ?? 0
                reset()
                throw .outOfOrder(expected: wanted, received: chunk.index)
            }
            guard chunk.format == progress.format, chunk.offset == progress.offset else {
                reset()
                throw .inconsistent
            }
        }
        if chunk.isLast {
            reset()
            return .complete(offset: chunk.offset)
        }
        progress = Progress(format: chunk.format, offset: chunk.offset, next: chunk.index &+ 1)
        return .more
    }
}

/// `inconsistent` is a chunk whose format or offset differs from its snapshot's first chunk.
public enum SnapshotError: Error, Hashable, Sendable {
    case outOfOrder(expected: UInt32, received: UInt32)
    case inconsistent
}
