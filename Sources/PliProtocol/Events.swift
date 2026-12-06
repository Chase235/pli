/// A desktop notification from OSC 9 or OSC 777.
public struct DesktopNotification: Codable, Hashable, Sendable {
    public var title: String
    public var body: String

    private enum CodingKeys: String, CodingKey {
        case title
        case body
    }

    public init(title: String, body: String) {
        self.title = title
        self.body = body
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        title = try container.decodeTextIfPresent(.title) ?? ""
        body = try container.decodeText(.body)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeText(title, forKey: .title)
        try container.encodeText(body, forKey: .body)
    }
}

/// A program's progress report, the OSC 9 progress sequence. A percent over 100 reads as 100.
public struct ProgressReport: Codable, Hashable, Sendable {
    public enum State: String, Codable, Hashable, Sendable, CaseIterable {
        case normal
        case error
        case indeterminate
        case paused
    }

    public let state: State
    public let percent: UInt8?

    public init(state: State, percent: UInt8?) {
        self.state = state
        self.percent = percent.map { min($0, 100) }
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            state: try container.decode(State.self, forKey: .state),
            percent: try container.decodeIfPresent(UInt8.self, forKey: .percent))
    }
}

/// One change in a session, stamped with its place in the helper's event stream.
///
/// A new kind of change is only ever sent to a client that listed the capability for it,
/// so a kind this build does not know is malformed.
public struct Event: Codable, Hashable, Sendable {
    public enum Change: Hashable, Sendable, Codable {
        /// `since` is when the agent entered its state, comparable across helpers, so Cmd-J's order survives a
        /// relaunch of the app.
        case agent(AgentState, revision: UInt64, since: Timestamp)
        case title(String)
        case workingDirectory(String)
        case bell
        case notification(DesktopNotification)
        /// Nil removes the progress indication.
        case progress(ProgressReport?)
        /// The foreground program's name, or nil when the shell is in front.
        case foreground(String?)

        private enum CodingKeys: String, CodingKey {
            case kind
            case agent
            case revision
            case since
            case title
            case path
            case body
            case progress
            case name
        }

        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            switch try container.decode(String.self, forKey: .kind) {
            case "agent":
                self = .agent(
                    try container.decode(AgentState.self, forKey: .agent),
                    revision: try container.decode(UInt64.self, forKey: .revision),
                    since: try container.decode(Timestamp.self, forKey: .since))
            case "title":
                self = .title(try container.decodeText(.title))
            case "cwd":
                self = .workingDirectory(try container.decodeText(.path))
            case "bell":
                self = .bell
            case "notification":
                self = .notification(try DesktopNotification(from: decoder))
            case "progress":
                self = .progress(try container.decodeIfPresent(ProgressReport.self, forKey: .progress))
            case "foreground":
                self = .foreground(try container.decodeTextIfPresent(.name))
            default:
                throw DecodingError.dataCorruptedError(forKey: .kind, in: container, debugDescription: "unknown change")
            }
        }

        public func encode(to encoder: any Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            switch self {
            case .agent(let state, let revision, let since):
                try container.encode("agent", forKey: .kind)
                try container.encode(state, forKey: .agent)
                try container.encode(revision, forKey: .revision)
                try container.encode(since, forKey: .since)
            case .title(let title):
                try container.encode("title", forKey: .kind)
                try container.encodeText(title, forKey: .title)
            case .workingDirectory(let path):
                try container.encode("cwd", forKey: .kind)
                try container.encodeText(path, forKey: .path)
            case .bell:
                try container.encode("bell", forKey: .kind)
            case .notification(let notification):
                try container.encode("notification", forKey: .kind)
                try container.encodeText(notification.title, forKey: .title)
                try container.encodeText(notification.body, forKey: .body)
            case .progress(let progress):
                try container.encode("progress", forKey: .kind)
                try container.encodeIfPresent(progress, forKey: .progress)
            case .foreground(let name):
                try container.encode("foreground", forKey: .kind)
                try container.encodeTextIfPresent(name, forKey: .name)
            }
        }
    }

    public var stamp: EventStamp
    public var change: Change

    public init(stamp: EventStamp, change: Change) {
        self.stamp = stamp
        self.change = change
    }
}

/// A session's whole current state. The helper sends it on attach, after any gap in a client's events and right
/// before every snapshot; `stamp` is the last event it includes, `agentSince` is when the agent entered its state,
/// and `size` is the helper's grid, the one a snapshot that follows was taken at. `inputAcked` is the sequence of
/// the last input written to the PTY, whichever connection sent it.
public struct SessionState: Codable, Hashable, Sendable {
    public var stamp: EventStamp
    public var session: SessionID
    public var agent: AgentState
    public var agentRevision: UInt64
    public var agentSince: Timestamp
    public var title: String
    public var workingDirectory: String?
    public var progress: ProgressReport?
    public var foreground: String?
    public var outputOffset: UInt64
    public var inputAcked: UInt64
    public var size: TerminalSize?

    private enum CodingKeys: String, CodingKey {
        case stamp
        case session
        case agent
        case agentRevision
        case agentSince
        case title
        case workingDirectory
        case progress
        case foreground
        case outputOffset
        case inputAcked
        case size
    }

    public init(
        stamp: EventStamp, session: SessionID, agent: AgentState, agentRevision: UInt64, agentSince: Timestamp,
        title: String, workingDirectory: String?, progress: ProgressReport?, foreground: String?, outputOffset: UInt64,
        inputAcked: UInt64, size: TerminalSize?
    ) {
        self.stamp = stamp
        self.session = session
        self.agent = agent
        self.agentRevision = agentRevision
        self.agentSince = agentSince
        self.title = title
        self.workingDirectory = workingDirectory
        self.progress = progress
        self.foreground = foreground
        self.outputOffset = outputOffset
        self.inputAcked = inputAcked
        self.size = size
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        stamp = try container.decode(EventStamp.self, forKey: .stamp)
        session = try container.decode(SessionID.self, forKey: .session)
        agent = try container.decode(AgentState.self, forKey: .agent)
        agentRevision = try container.decode(UInt64.self, forKey: .agentRevision)
        agentSince = try container.decode(Timestamp.self, forKey: .agentSince)
        title = try container.decodeTextIfPresent(.title) ?? ""
        workingDirectory = try container.decodeTextIfPresent(.workingDirectory)
        progress = try container.decodeIfPresent(ProgressReport.self, forKey: .progress)
        foreground = try container.decodeTextIfPresent(.foreground)
        outputOffset = try container.decode(UInt64.self, forKey: .outputOffset)
        inputAcked = try container.decode(UInt64.self, forKey: .inputAcked)
        size = try container.decodeIfPresent(TerminalSize.self, forKey: .size)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(stamp, forKey: .stamp)
        try container.encode(session, forKey: .session)
        try container.encode(agent, forKey: .agent)
        try container.encode(agentRevision, forKey: .agentRevision)
        try container.encode(agentSince, forKey: .agentSince)
        try container.encodeText(title, forKey: .title)
        try container.encodeTextIfPresent(workingDirectory, forKey: .workingDirectory)
        try container.encodeIfPresent(progress, forKey: .progress)
        try container.encodeTextIfPresent(foreground, forKey: .foreground)
        try container.encode(outputOffset, forKey: .outputOffset)
        try container.encode(inputAcked, forKey: .inputAcked)
        try container.encodeIfPresent(size, forKey: .size)
    }
}

/// The user has seen the leaf while it showed agent revision `revision`. The helper clears a finished, failed
/// or alerted state only while that revision is current, and the revision moves whenever something the user has
/// not seen arrives, even beneath a more urgent state. So a change the user has not seen is never cleared.
public struct Ack: Codable, Hashable, Sendable {
    public var revision: UInt64

    public init(revision: UInt64) {
        self.revision = revision
    }
}
