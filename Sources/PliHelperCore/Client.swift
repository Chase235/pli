import Darwin
import PliProtocol

/// One connection to the helper. Its encoder is its send queue.
///
/// `enqueued` and `written` count every byte that entered and left the queue, so the bytes still owed are their
/// difference. A snapshot is excluded from what counts as falling behind: its size depends on the screen and the
/// history, not on how far the client lags.
final class Client {
    enum Flush {
        case drained
        case blocked
        case failed
    }

    let id: UInt64
    let fd: Int32
    var decoder = FrameDecoder()
    private var encoder = FrameEncoder()
    var role: Role?
    var isAttached = false
    var wantsOutput = false
    var format: SnapshotFormat = .vtReplay
    var isDead = false
    var isDirty = false
    var writeEnabled = false
    var writtenAtResync: UInt64?
    /// Inputs of this client in the helper's queue, still to be acknowledged.
    var queuedInputs = 0
    private(set) var enqueued = UInt64(Preface.size)
    private(set) var written: UInt64 = 0
    private var snapshot: Range<UInt64> = 0 ..< 0

    init(id: UInt64, fd: Int32) {
        self.id = id
        self.fd = fd
    }

    var receivesOutput: Bool { isAttached && wantsOutput && !isDead }

    /// Queued bytes other than an unsent snapshot.
    var backlog: UInt64 {
        let pending = enqueued &- written
        let from = max(snapshot.lowerBound, written)
        let snapshotLeft = snapshot.upperBound > from ? snapshot.upperBound - from : 0
        return pending - min(pending, snapshotLeft)
    }

    /// False when the message cannot be encoded, which only an oversized payload causes.
    @discardableResult
    func send(_ message: Message) -> Bool {
        let before = encoder.pendingCount
        do {
            try encoder.encode(message)
        } catch {
            return false
        }
        enqueued &+= UInt64(encoder.pendingCount - before)
        return true
    }

    func sendOutput(offset: UInt64, bytes: UnsafeRawBufferPointer) {
        let before = encoder.pendingCount
        encoder.encodeOutput(offset: offset, bytes: bytes)
        enqueued &+= UInt64(encoder.pendingCount - before)
    }

    func sendSnapshot(_ chunks: SnapshotChunks) {
        let start = enqueued
        for chunk in chunks {
            send(.snapshot(chunk))
        }
        snapshot = start ..< enqueued
    }

    /// Drops every frame not yet started except the replies to the client's own frames, which it may be waiting
    /// on. A frame partly written stays, so the stream keeps its framing.
    func discardUnsent() {
        encoder.discardUnsent(keeping: { $0 == .hello || $0 == .inputAck || $0 == .refused || $0 == .unsupported })
        enqueued = written &+ UInt64(encoder.pendingCount)
        snapshot = 0 ..< 0
    }

    func flush() -> Flush {
        while encoder.pendingCount > 0 {
            let count = encoder.pending.withUnsafeBytes { Darwin.write(fd, $0.baseAddress, $0.count) }
            if count > 0 {
                encoder.consume(count)
                written &+= UInt64(count)
            } else if count < 0, errno == EINTR {
                continue
            } else if count < 0, errno == EAGAIN {
                return .blocked
            } else {
                return .failed
            }
        }
        return .drained
    }
}
