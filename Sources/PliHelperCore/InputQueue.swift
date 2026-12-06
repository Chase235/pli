import PliProtocol

/// Bytes waiting for the PTY: client input and the terminal's replies, in the order they arrived.
/// Input carries the client and sequence to acknowledge once its last byte is written, and the frame to name in a
/// refusal if it never is.
struct InputQueue {
    struct Pending: Hashable {
        var client: UInt64
        var sequence: UInt64
        var end: UInt64
        var type: MessageType
        var frame: UInt32
    }

    private var bytes: [UInt8] = []
    private var start = 0
    private var acks: [Pending] = []
    private var ackStart = 0
    private(set) var written: UInt64 = 0

    var count: Int { bytes.count - start }
    var isEmpty: Bool { count == 0 }

    mutating func append(
        _ data: UnsafeRawBufferPointer, client: UInt64? = nil, sequence: UInt64 = 0, type: MessageType = .input,
        frame: UInt32 = 0
    ) {
        bytes.append(contentsOf: data)
        if let client {
            acks.append(Pending(client: client, sequence: sequence, end: written &+ UInt64(count), type: type, frame: frame))
        }
    }

    /// Calls `body` with the unwritten bytes. `body` returns how many it wrote, and `completed` gets each input
    /// whose last byte is now written. `completed` must not change the queue.
    mutating func write(_ body: (UnsafeRawBufferPointer) -> Int, completed: (Pending) -> Void) {
        guard !isEmpty else { return }
        let taken = bytes.withUnsafeBytes { body(UnsafeRawBufferPointer(rebasing: $0[start...])) }
        guard taken > 0 else { return }
        let consumed = min(taken, count)
        start += consumed
        written &+= UInt64(consumed)
        while ackStart < acks.count, acks[ackStart].end <= written {
            completed(acks[ackStart])
            ackStart += 1
        }
        compact()
    }

    /// `unanswered` gets each input not yet acknowledged, in order. It must not change the queue.
    mutating func removeAll(unanswered: (Pending) -> Void = { _ in }) {
        for pending in acks[ackStart...] {
            unanswered(pending)
        }
        bytes = []
        start = 0
        acks = []
        ackStart = 0
    }

    private mutating func compact() {
        if start == bytes.count {
            bytes.removeAll(keepingCapacity: bytes.capacity <= 64 << 10)
            start = 0
        } else if start > 64 << 10, start >= bytes.count / 2 {
            bytes.removeSubrange(0 ..< start)
            start = 0
        }
        if ackStart == acks.count {
            acks.removeAll(keepingCapacity: true)
            ackStart = 0
        } else if ackStart > 64, ackStart >= acks.count / 2 {
            acks.removeSubrange(0 ..< ackStart)
            ackStart = 0
        }
    }
}
