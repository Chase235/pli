import PliProtocol

/// A session's state mark. `filledDot` is working. `ring` needs the user: blocked, failed or finished and not yet
/// seen, or alerted. `smallDimDot` is idle, or failed or finished and seen. `dash` is exited. No mark uses the accent.
public enum Mark: Hashable, Sendable, CaseIterable {
    case filledDot
    case ring
    case smallDimDot
    case dash

    public init(_ state: AgentState) {
        switch state {
        case .working: self = .filledDot
        case .blocked, .error(seen: false), .done(seen: false), .alerted: self = .ring
        case .idle, .error(seen: true), .done(seen: true): self = .smallDimDot
        case .exited: self = .dash
        }
    }
}

/// The order of the attention queue: blocked, then error, then done. An alert waits with done.
public enum AttentionTier: Int, Comparable, Hashable, Sendable, CaseIterable {
    case blocked
    case error
    case done

    public static func < (lhs: AttentionTier, rhs: AttentionTier) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

extension AgentState {
    /// Nil when the session does not need the user.
    public var attentionTier: AttentionTier? {
        switch self {
        case .blocked: .blocked
        case .error(seen: false): .error
        case .done(seen: false), .alerted: .done
        case .idle, .working, .done(seen: true), .error(seen: true), .exited: nil
        }
    }
}

/// The sessions that need the user, in the order Cmd-J visits them: by tier, and longest waiting first within one.
///
/// Cmd-J steps down the queue from its last jump and wraps at the end. A jump from any other leaf starts a new walk
/// at the top and remembers that leaf. Cmd-Shift-J returns to the remembered leaf and remembers the one it leaves,
/// so pressing it twice is a round trip. A wait starts at the `since` the helper reports, so the order survives a
/// relaunch of the app. A session keeps its place while its tier and its `since` hold, and equal times keep the
/// order they arrived in.
public struct AttentionQueue: Hashable, Sendable {
    private struct Key: Hashable, Comparable, Sendable {
        var tier: AttentionTier
        var since: Timestamp
        var arrival: UInt64

        static func < (lhs: Key, rhs: Key) -> Bool {
            (lhs.tier, lhs.since, lhs.arrival) < (rhs.tier, rhs.since, rhs.arrival)
        }
    }

    private struct Entry: Hashable, Sendable {
        var session: SessionID
        var key: Key
    }

    private struct Walk: Hashable, Sendable {
        var target: SessionID
        var key: Key
    }

    private var entries: [Entry] = []
    private var arrivals: UInt64 = 0
    private var walk: Walk?
    private var returnTo: SessionID?

    public init() {}

    public var order: [SessionID] { entries.map(\.session) }

    public func tier(of session: SessionID) -> AttentionTier? {
        entries.first { $0.session == session }?.key.tier
    }

    public mutating func update(_ session: SessionID, to state: AgentState, since: Timestamp) {
        let current = entries.firstIndex { $0.session == session }
        guard let tier = state.attentionTier else {
            if let current {
                entries.remove(at: current)
            }
            return
        }
        if let current {
            guard entries[current].key.tier != tier || entries[current].key.since != since else { return }
            entries.remove(at: current)
        }
        let key = Key(tier: tier, since: since, arrival: arrivals)
        arrivals &+= 1
        let position = entries.firstIndex { key < $0.key } ?? entries.endIndex
        entries.insert(Entry(session: session, key: key), at: position)
    }

    public mutating func remove(_ session: SessionID) {
        entries.removeAll { $0.session == session }
        if returnTo == session {
            returnTo = nil
        }
        if walk?.target == session {
            walk = nil
        }
    }

    /// The session Cmd-J makes active, or nil when no other session needs the user.
    public mutating func next(from active: SessionID?) -> SessionID? {
        let cursor = walk.flatMap { $0.target == active ? $0.key : nil }
        let candidates = entries.lazy.filter { $0.session != active }
        guard let first = candidates.first else { return nil }
        let pick = cursor.flatMap { cursor in candidates.first { $0.key > cursor } } ?? first
        if cursor == nil {
            returnTo = active
        }
        walk = Walk(target: pick.session, key: pick.key)
        return pick.session
    }

    /// The session Cmd-Shift-J swaps back to, or nil when there is none.
    public mutating func back(from active: SessionID?) -> SessionID? {
        guard let target = returnTo, target != active else { return nil }
        returnTo = active
        walk = nil
        return target
    }
}
