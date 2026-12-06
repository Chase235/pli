public enum Role: String, Codable, Hashable, Sendable, CaseIterable {
    case interactive
    case viewer
    case events
}

/// Each side's first frame. A client names its role; the helper leaves `role` out.
/// A missing capability list means none, and unknown keys are ignored, so a minor version only adds keys.
public struct Hello: Codable, Hashable, Sendable {
    public var version: UInt16
    public var build: String
    public var capabilities: [String]
    public var role: Role?

    public init(version: UInt16 = Wire.major, build: String, capabilities: [String] = [], role: Role? = nil) {
        self.version = version
        self.build = build
        self.capabilities = capabilities
        self.role = role
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        version = try container.decode(UInt16.self, forKey: .version)
        build = try container.decodeTextIfPresent(.build) ?? ""
        capabilities = try container.decodeIfPresent([String].self, forKey: .capabilities) ?? []
        role = try container.decodeIfPresent(Role.self, forKey: .role)
    }
}

/// The reply to a frame whose type this side does not know. The connection stays open.
public struct Unsupported: Codable, Hashable, Sendable {
    public var type: MessageType
    public var sequence: UInt32

    public init(type: MessageType, sequence: UInt32) {
        self.type = type
        self.sequence = sequence
    }

    public init(replyingTo header: FrameHeader) {
        self.init(type: header.type, sequence: header.sequence)
    }
}

/// An open set, so a reason from a newer peer still reads.
public struct RefusalReason: RawRepresentable, Codable, Hashable, Sendable {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public static let malformed = RefusalReason(rawValue: "malformed")
    public static let role = RefusalReason(rawValue: "role")
    public static let sizeOwner = RefusalReason(rawValue: "size-owner")
    public static let order = RefusalReason(rawValue: "order")
    /// The helper's input queue for the PTY is full; the input was not written.
    public static let busy = RefusalReason(rawValue: "busy")
    /// The session's program has exited, so there is nothing to write to.
    public static let exited = RefusalReason(rawValue: "exited")
    /// The paste could run a command. The client may ask the user and send it again with `allowUnsafe`.
    public static let unsafePaste = RefusalReason(rawValue: "unsafe-paste")
}

/// The reply to a frame of a known type that this side will not act on: a payload it cannot read,
/// a frame the connection's role may not send, a resize from a client that does not own the size,
/// or a frame before Hello. The connection stays open.
public struct Refused: Codable, Hashable, Sendable {
    public var type: MessageType
    public var sequence: UInt32
    public var reason: RefusalReason

    public init(type: MessageType, sequence: UInt32, reason: RefusalReason) {
        self.type = type
        self.sequence = sequence
        self.reason = reason
    }

    public init(replyingTo header: FrameHeader, reason: RefusalReason) {
        self.init(type: header.type, sequence: header.sequence, reason: reason)
    }
}

/// What two Hellos share: the capabilities both list, and the remote's role.
public struct Agreement: Hashable, Sendable {
    public var capabilities: Set<String>
    public var role: Role?

    public init(capabilities: Set<String>, role: Role?) {
        self.capabilities = capabilities
        self.role = role
    }
}

public enum NegotiationError: Error, Hashable, Sendable {
    case versionMismatch(local: UInt16, remote: UInt16)
}

extension Hello {
    /// The major versions must match. Capabilities are additive, so only those both sides list take effect.
    public func agree(with remote: Hello) throws(NegotiationError) -> Agreement {
        guard remote.version == version else { throw .versionMismatch(local: version, remote: remote.version) }
        return Agreement(capabilities: Set(capabilities).intersection(remote.capabilities), role: remote.role)
    }
}
