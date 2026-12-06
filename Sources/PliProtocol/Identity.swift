import Foundation

/// A session's identity, written as a lowercase UUID string.
public struct SessionID: Hashable, Comparable, Sendable, Codable, CustomStringConvertible {
    public let uuid: UUID

    public init() {
        uuid = UUID()
    }

    public init(_ uuid: UUID) {
        self.uuid = uuid
    }

    public init?(_ string: String) {
        guard let uuid = UUID(uuidString: string) else { return nil }
        self.uuid = uuid
    }

    public init(from decoder: any Decoder) throws {
        uuid = try UUID(decodingString: decoder)
    }

    public func encode(to encoder: any Encoder) throws {
        try uuid.encodeLowercased(to: encoder)
    }

    public var description: String { uuid.uuidString.lowercased() }

    /// The first eight hex digits. They name the session's socket and its info file.
    public var short: String { String(description.prefix(8)) }

    public static func < (lhs: SessionID, rhs: SessionID) -> Bool {
        lhs.description < rhs.description
    }
}

/// Minted once when a helper starts. A new epoch means a new helper, so every sequence from an earlier one is void.
public struct Epoch: Hashable, Sendable, Codable, CustomStringConvertible {
    public let uuid: UUID

    public init() {
        uuid = UUID()
    }

    public init(_ uuid: UUID) {
        self.uuid = uuid
    }

    public init(from decoder: any Decoder) throws {
        uuid = try UUID(decodingString: decoder)
    }

    public func encode(to encoder: any Encoder) throws {
        try uuid.encodeLowercased(to: encoder)
    }

    public var description: String { uuid.uuidString.lowercased() }
}

/// Where an event sits in its helper's stream. Sequences start at one; a ``SessionState`` at sequence zero
/// means no event has been sent yet.
public struct EventStamp: Hashable, Sendable, Codable {
    public var epoch: Epoch
    public var sequence: UInt64

    public init(epoch: Epoch, sequence: UInt64) {
        self.epoch = epoch
        self.sequence = sequence
    }
}

/// A wall-clock time kept as whole milliseconds since 1970, so it survives a JSON round trip exactly.
/// A date out of range clamps to the nearest end, and a date that is not a number reads as 1970.
public struct Timestamp: Hashable, Comparable, Sendable, Codable {
    public var milliseconds: Int64

    public init(milliseconds: Int64) {
        self.milliseconds = milliseconds
    }

    public init(_ date: Date) {
        let value = (date.timeIntervalSince1970 * 1000).rounded(.toNearestOrAwayFromZero)
        if value.isNaN {
            milliseconds = 0
        } else if value >= Double(Int64.max) {
            milliseconds = .max
        } else if value <= Double(Int64.min) {
            milliseconds = .min
        } else {
            milliseconds = Int64(value)
        }
    }

    public static func now() -> Timestamp {
        Timestamp(Date())
    }

    public var date: Date { Date(timeIntervalSince1970: Double(milliseconds) / 1000) }

    public init(from decoder: any Decoder) throws {
        milliseconds = try decoder.singleValueContainer().decode(Int64.self)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(milliseconds)
    }

    public static func < (lhs: Timestamp, rhs: Timestamp) -> Bool {
        lhs.milliseconds < rhs.milliseconds
    }
}

/// A Claude session carries Claude Code's own session id, the one passed to `--session-id` and `--resume`.
public enum SessionKind: Hashable, Sendable, Codable {
    case claude(session: UUID)
    case shell

    private enum CodingKeys: String, CodingKey {
        case type
        case session
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(String.self, forKey: .type) {
        case "claude": self = .claude(session: try container.decode(UUID.self, forKey: .session))
        case "shell": self = .shell
        default: throw DecodingError.dataCorruptedError(forKey: .type, in: container, debugDescription: "unknown session kind")
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .claude(let session):
            try container.encode("claude", forKey: .type)
            try container.encode(session.uuidString.lowercased(), forKey: .session)
        case .shell:
            try container.encode("shell", forKey: .type)
        }
    }
}
