import Foundation
import PliProtocol

/// What pli keeps about one session across launches. Every session has exactly one leaf.
/// A record of another version does not decode. `agent` only caches what the live helper reports, so a value
/// this build cannot read comes back idle rather than costing the whole file.
public struct SessionRecord: Codable, Hashable, Sendable, Identifiable {
    public static let version = 1

    public var id: SessionID
    public var kind: SessionKind
    public var worktree: String
    public var repository: String
    public var name: String
    public var created: Timestamp
    public var agent: AgentState
    /// A record from before rooms reads as Personal, the login every earlier session ran on.
    public var room: Room
    /// The Claude Code conversation last seen running in the frame, which a start after a reboot resumes (SPEC 6.5).
    public var conversation: Conversation?
    /// The fields this build does not define, kept so a save writes them back as they were read (SPEC 17).
    public var extras: [String: JSONValue] = [:]

    public init(
        id: SessionID, kind: SessionKind, worktree: String, repository: String, name: String, created: Timestamp,
        agent: AgentState = .idle, room: Room = .personal
    ) {
        self.id = id
        self.kind = kind
        self.worktree = worktree
        self.repository = repository
        self.name = name
        self.created = created
        self.agent = agent
        self.room = room
    }

    private enum CodingKeys: String, CodingKey, CaseIterable {
        case version
        case id
        case kind
        case worktree
        case repository
        case name
        case created
        case agent
        case room
        case conversation
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let version = try container.decode(Int.self, forKey: .version)
        guard version == Self.version else {
            throw DecodingError.dataCorruptedError(forKey: .version, in: container, debugDescription: "session record version \(version)")
        }
        id = try container.decode(SessionID.self, forKey: .id)
        kind = try container.decode(SessionKind.self, forKey: .kind)
        worktree = try container.decode(String.self, forKey: .worktree)
        repository = try container.decode(String.self, forKey: .repository)
        name = try container.decode(String.self, forKey: .name)
        created = try container.decode(Timestamp.self, forKey: .created)
        agent = (try? container.decode(AgentState.self, forKey: .agent)) ?? .idle
        room = (try? container.decodeIfPresent(Room.self, forKey: .room)) ?? .personal
        conversation = try? container.decodeIfPresent(Conversation.self, forKey: .conversation)
        let known = Set(CodingKeys.allCases.map(\.rawValue))
        let any = try decoder.container(keyedBy: AnyKey.self)
        for key in any.allKeys where !known.contains(key.stringValue) {
            extras[key.stringValue] = try any.decode(JSONValue.self, forKey: key)
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(Self.version, forKey: .version)
        try container.encode(id, forKey: .id)
        try container.encode(kind, forKey: .kind)
        try container.encode(worktree, forKey: .worktree)
        try container.encode(repository, forKey: .repository)
        try container.encode(name, forKey: .name)
        try container.encode(created, forKey: .created)
        try container.encode(agent, forKey: .agent)
        try container.encode(room, forKey: .room)
        try container.encodeIfPresent(conversation, forKey: .conversation)
        var any = encoder.container(keyedBy: AnyKey.self)
        for (key, value) in extras { try any.encode(value, forKey: AnyKey(stringValue: key)) }
    }

    public func validate() throws(StateError) {
        for path in [worktree, repository] where !path.hasPrefix("/") {
            throw .relativePath(path)
        }
    }
}

/// A Claude Code session by the id Claude Code gave it, and the folder it ran in, where `claude --resume` finds it.
public struct Conversation: Codable, Hashable, Sendable {
    public var session: UUID
    public var folder: String

    public init(session: UUID, folder: String) {
        self.session = session
        self.folder = folder
    }

    private enum CodingKeys: String, CodingKey {
        case session
        case folder
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        session = try container.decode(UUID.self, forKey: .session)
        folder = try container.decode(String.self, forKey: .folder)
    }

    /// Lowercase, as Claude Code writes its ids and as a Claude frame's kind keeps its own.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(session.uuidString.lowercased(), forKey: .session)
        try container.encode(folder, forKey: .folder)
    }
}

public enum StateError: Error, Hashable, Sendable {
    case relativePath(String)
    case duplicateSession(SessionID)
    case duplicateFavorite(String)
    case unknownCanvasSession(SessionID)
    case duplicateCanvasSession(SessionID)
    case duplicateFolder(FolderID)
    case unknownFolderSession(SessionID)
    case duplicateFolderSession(SessionID)
}
