public enum BlockedKind: String, Codable, Hashable, Sendable, CaseIterable {
    case permission
    case question
    case auth
    case unspecified
}

/// How a session's child ended: its exit code, or the signal that killed it.
public enum ProcessExit: Hashable, Sendable, Codable {
    case code(Int32)
    case signal(Int32)

    private enum CodingKeys: String, CodingKey {
        case code
        case signal
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let code = try container.decodeIfPresent(Int32.self, forKey: .code) {
            self = .code(code)
        } else if let signal = try container.decodeIfPresent(Int32.self, forKey: .signal) {
            self = .signal(signal)
        } else {
            throw DecodingError.dataCorrupted(.init(codingPath: container.codingPath, debugDescription: "an exit needs a code or a signal"))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .code(let code): try container.encode(code, forKey: .code)
        case .signal(let signal): try container.encode(signal, forKey: .signal)
        }
    }
}

/// What a session's agent is doing, as its leaf shows it.
///
/// `alerted` is a bell or notification the user has not seen, from a session that does not report its own state.
/// A blocked kind this build does not know reads as `unspecified`.
public enum AgentState: Hashable, Sendable, Codable {
    case idle
    case working
    case blocked(BlockedKind)
    case done(seen: Bool)
    case error(seen: Bool)
    case alerted
    case exited(ProcessExit)

    private enum CodingKeys: String, CodingKey {
        case state
        case kind
        case seen
        case exit
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(String.self, forKey: .state) {
        case "idle":
            self = .idle
        case "working":
            self = .working
        case "blocked":
            let kind = try container.decodeIfPresent(String.self, forKey: .kind).flatMap(BlockedKind.init(rawValue:))
            self = .blocked(kind ?? .unspecified)
        case "done":
            self = .done(seen: try container.decodeIfPresent(Bool.self, forKey: .seen) ?? false)
        case "error":
            self = .error(seen: try container.decodeIfPresent(Bool.self, forKey: .seen) ?? false)
        case "alerted":
            self = .alerted
        case "exited":
            self = .exited(try container.decode(ProcessExit.self, forKey: .exit))
        default:
            throw DecodingError.dataCorruptedError(forKey: .state, in: container, debugDescription: "unknown agent state")
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .idle:
            try container.encode("idle", forKey: .state)
        case .working:
            try container.encode("working", forKey: .state)
        case .blocked(let kind):
            try container.encode("blocked", forKey: .state)
            try container.encode(kind, forKey: .kind)
        case .done(let seen):
            try container.encode("done", forKey: .state)
            try container.encode(seen, forKey: .seen)
        case .error(let seen):
            try container.encode("error", forKey: .state)
            try container.encode(seen, forKey: .seen)
        case .alerted:
            try container.encode("alerted", forKey: .state)
        case .exited(let status):
            try container.encode("exited", forKey: .state)
            try container.encode(status, forKey: .exit)
        }
    }
}
