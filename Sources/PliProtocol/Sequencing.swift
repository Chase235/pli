/// Stamps a helper's events: one epoch for the helper's life, and sequences from one.
public struct EventClock: Hashable, Sendable {
    public let epoch: Epoch
    public private(set) var sequence: UInt64 = 0

    public init(epoch: Epoch = Epoch()) {
        self.epoch = epoch
    }

    /// The last stamp issued, at sequence zero before the first.
    public var current: EventStamp { EventStamp(epoch: epoch, sequence: sequence) }

    public mutating func tick() -> EventStamp {
        sequence &+= 1
        return current
    }
}

/// A client's place in one helper's event stream.
///
/// Reset it to each ``SessionState``'s stamp. An event that follows the last one applies, a repeat or an older one
/// is stale, and anything else is a gap: the client keeps its place and waits for the State the helper sends after
/// any gap.
public struct EventCursor: Hashable, Sendable {
    public enum Verdict: Hashable, Sendable {
        case apply
        case stale
        case gap
    }

    public private(set) var last: EventStamp?

    public init() {}

    public mutating func reset(to stamp: EventStamp) {
        last = stamp
    }

    public mutating func accept(_ stamp: EventStamp) -> Verdict {
        guard let last, last.epoch == stamp.epoch else { return .gap }
        if stamp.sequence == last.sequence &+ 1 {
            self.last = stamp
            return .apply
        }
        return stamp.sequence <= last.sequence ? .stale : .gap
    }
}
