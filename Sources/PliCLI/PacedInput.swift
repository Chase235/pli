import PliClient
import PliProtocol

/// One Input is in flight at a time, so the bytes reach the session in order even when the helper refuses one as
/// busy. After a busy refusal an Input with no bytes goes out, which the helper acknowledges once everything queued
/// before it is written, and then the refused bytes go again.
struct PacedInput {
    static let frameBytes = 64 << 10
    /// The frame in flight and the next one. Standard input waits while this is full.
    static let limit = 2 * frameBytes

    private enum Flight {
        case bytes(sequence: UInt64, frame: UInt32, count: Int)
        case probe(sequence: UInt64, frame: UInt32)
    }

    /// The bytes in flight come first.
    private var held: [UInt8] = []
    private var flight: Flight?
    private var probeOwed = false
    private var next: UInt64 = 1
    private(set) var refused = 0
    /// Set once the session refuses input for a reason other than busy, as when its program has exited.
    private(set) var isClosed = false

    init() {
        held.reserveCapacity(Self.limit)
    }

    var room: Int { isClosed ? Self.limit : max(0, Self.limit - held.count) }

    var isSettled: Bool { held.isEmpty && flight == nil && !probeOwed }

    /// Bytes in flight may still reach the session, so they are not counted.
    var undelivered: Int {
        if case .bytes(_, _, let count) = flight { return refused + held.count - count }
        return refused + held.count
    }

    mutating func append(_ bytes: UnsafeRawBufferPointer) {
        guard !isClosed else {
            refused += bytes.count
            return
        }
        held.append(contentsOf: bytes)
    }

    /// `send` returns the sequence of the frame it queued.
    mutating func sendNext(_ send: (UInt64, ArraySlice<UInt8>) throws(ClientError) -> UInt32) throws(ClientError) {
        guard flight == nil, !isClosed else { return }
        if probeOwed {
            let frame = try send(next, held[0 ..< 0])
            flight = .probe(sequence: next, frame: frame)
            probeOwed = false
        } else if !held.isEmpty {
            let count = min(Self.frameBytes, held.count)
            let frame = try send(next, held[0 ..< count])
            flight = .bytes(sequence: next, frame: frame, count: count)
        } else {
            return
        }
        next &+= 1
    }

    mutating func acknowledged(_ sequence: UInt64) {
        switch flight {
        case .bytes(let sent, _, let count) where sequence >= sent:
            held.removeFirst(count)
            flight = nil
        case .probe(let sent, _) where sequence >= sent:
            flight = nil
        default:
            break
        }
    }

    mutating func refused(frame: UInt32, reason: RefusalReason) {
        switch flight {
        case .bytes(_, let sent, _) where sent == frame:
            flight = nil
            if reason == .busy {
                probeOwed = true
            } else {
                close()
            }
        case .probe(_, let sent) where sent == frame:
            close()
        default:
            break
        }
    }

    private mutating func close() {
        isClosed = true
        refused += held.count
        held.removeAll(keepingCapacity: true)
        flight = nil
        probeOwed = false
    }
}
