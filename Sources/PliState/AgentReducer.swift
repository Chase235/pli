import PliProtocol

/// One OSC 7501 report. An empty `id` is the program itself, and a slash makes one record the child of another.
/// `clear` removes the record with its id and every record beneath it, or every record when the id is empty.
public struct ProgramStatus: Hashable, Sendable {
    public enum State: Hashable, Sendable {
        case idle
        case working
        case done
        case blocked(BlockedKind)
        case error
        case clear
    }

    public var state: State
    public var id: String

    public init(_ state: State, id: String = "") {
        self.state = state
        self.id = id
    }
}

public enum Foreground: Hashable, Sendable {
    case shell
    case program
}

/// What a helper learns about its session, applied in the order it learns it. `report` is one OSC 7501 report.
/// `promptStart` is `GHOSTTY_SEMANTIC_PROMPT_PROMPT_START`, and a repeat is harmless. `programExit` means the
/// program in front exited while the session goes on: the foreground group changed away from a program, or SPEC
/// 6.2's `-c` shell replaced itself with the login shell. Apply the new foreground sample first. `foreground` is
/// the PTY's foreground group, sampled when output arrives. It feeds the fallback and never removes a record,
/// because under that wrapper the shell's own group stays in front for all of Claude's run. Nothing counts after
/// `exit`, and `ack` says the user saw the leaf while it showed that revision.
public enum AgentInput: Hashable, Sendable {
    case report(ProgramStatus)
    case promptStart
    case programExit
    case foreground(Foreground)
    case bell
    case notification
    case exit(ProcessExit)
    case ack(revision: UInt64)
}

/// Reduces what a helper sees into one ``AgentState``, keeping records as the program status protocol asks
/// (`ghostty/vt/terminal.h:1399-1419`). The most urgent record sets the state. With no record, a program in front
/// reads as working and the shell as idle, and a bell or notification reads as alerted until seen, unless a record
/// from a running program already says what it needs. A prompt start or a program's exit removes every record but
/// an unseen done or error, which the next Ack removes. A seen record stays seen while its program repeats it.
/// Exit is final. ``revision`` rises by one whenever ``state`` changes or something unseen arrives, even beneath a
/// more urgent record, and an Ack counts only at the current revision. ``since`` is when the session entered
/// ``state``, kept through a move within one attention tier.
public struct AgentReducer: Hashable, Sendable {
    public static let recordLimit = 256
    public static let maxIDBytes = 128

    public private(set) var state: AgentState = .idle
    public private(set) var revision: UInt64 = 0
    public private(set) var since: Timestamp

    private var records: [Record] = []
    private var foreground: Foreground?
    private var alerted = false
    private var exit: ProcessExit?
    private var clock: UInt64 = 0

    public init(since: Timestamp) {
        self.since = since
    }

    public var recordCount: Int { records.count }

    /// Returns whether ``revision`` moved. The helper sends an agent event each time it does.
    @discardableResult
    public mutating func apply(_ input: AgentInput, at time: Timestamp) -> Bool {
        guard exit == nil else { return false }
        clock &+= 1
        var arrived = false
        switch input {
        case .report(let report):
            arrived = receive(report)
        case .promptStart, .programExit:
            leaveFront()
        case .foreground(let next):
            foreground = next
        case .bell, .notification:
            if !records.contains(where: { !$0.keptUntilSeen }) {
                arrived = !alerted
                alerted = true
            }
        case .exit(let status):
            exit = status
            records.removeAll()
        case .ack(let seen):
            guard seen == revision else { return false }
            acknowledge()
        }
        let next = derive()
        let changed = next != state
        guard changed || arrived else { return false }
        if changed, next.attentionTier == nil || next.attentionTier != state.attentionTier {
            since = time
        }
        state = next
        revision &+= 1
        return true
    }

    /// A seen record goes too: no later report can come from its program, so nothing is left to keep seen.
    private mutating func leaveFront() {
        records.removeAll { !$0.isFinished || $0.seen }
        for index in records.indices {
            records[index].keptUntilSeen = true
        }
    }

    private mutating func acknowledge() {
        records.removeAll(where: \.keptUntilSeen)
        for index in records.indices where records[index].isFinished {
            records[index].seen = true
        }
        alerted = false
    }

    /// Returns whether the report left a done or error the user has not seen, where none was before.
    /// A repeat from a program still in front is nothing new.
    private mutating func receive(_ report: ProgramStatus) -> Bool {
        guard report.id.utf8.count <= Self.maxIDBytes else { return false }
        let state: Record.State
        switch report.state {
        case .clear:
            let children = report.id + "/"
            records.removeAll { report.id.isEmpty || $0.id == report.id || $0.id.hasPrefix(children) }
            return false
        case .idle: state = .idle
        case .working: state = .working
        case .done: state = .done
        case .blocked(let kind): state = .blocked(kind)
        case .error: state = .error
        }
        alerted = false
        var record = Record(id: report.id, state: state, seen: false, updated: clock, entered: clock)
        if let index = records.firstIndex(where: { $0.id == report.id }) {
            let repeats = records[index].state == state && !records[index].keptUntilSeen
            if repeats {
                record.seen = records[index].seen
                record.entered = records[index].entered
            }
            records[index] = record
            return record.isFinished && !repeats
        }
        if records.count >= Self.recordLimit, let oldest = records.indices.min(by: { records[$0].updated < records[$1].updated }) {
            records.remove(at: oldest)
        }
        records.append(record)
        return record.isFinished
    }

    private func derive() -> AgentState {
        if let exit { return .exited(exit) }
        if let top = records.max(by: Record.lessUrgent) { return top.agentState }
        if alerted { return .alerted }
        return foreground == .program ? .working : .idle
    }

    private struct Record: Hashable, Sendable {
        enum State: Hashable, Sendable {
            case idle
            case working
            case done
            case blocked(BlockedKind)
            case error
        }

        var id: String
        var state: State
        var seen: Bool
        var updated: UInt64
        var entered: UInt64
        /// An unseen done or error whose program has left. The next Ack removes it.
        var keptUntilSeen = false

        var isFinished: Bool { state == .done || state == .error }

        var rank: Int {
            switch state {
            case .blocked: 6
            case .error: seen ? 2 : 5
            case .working: 4
            case .done: seen ? 1 : 3
            case .idle: 0
            }
        }

        var agentState: AgentState {
            switch state {
            case .idle: .idle
            case .working: .working
            case .done: .done(seen: seen)
            case .blocked(let kind): .blocked(kind)
            case .error: .error(seen: seen)
            }
        }

        /// The root wins a tie, then the record that has waited longest. A repeat moves only `updated`, which picks
        /// the record to evict, so it keeps its place. `entered` never repeats, so no tie is left.
        static func lessUrgent(_ lhs: Record, _ rhs: Record) -> Bool {
            if lhs.rank != rhs.rank { return lhs.rank < rhs.rank }
            if lhs.id.isEmpty != rhs.id.isEmpty { return !lhs.id.isEmpty }
            return lhs.entered > rhs.entered
        }
    }
}
