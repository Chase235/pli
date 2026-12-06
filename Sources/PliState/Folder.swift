import Foundation
import PliProtocol

/// A folder's identity, written as a lowercase UUID string. A rename keeps it.
public struct FolderID: Hashable, Sendable, Codable, CustomStringConvertible {
    public let uuid: UUID

    public init() {
        uuid = UUID()
    }

    public init(_ uuid: UUID) {
        self.uuid = uuid
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let text = try container.decode(String.self)
        guard let uuid = UUID(uuidString: text) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "not a UUID")
        }
        self.uuid = uuid
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(description)
    }

    public var description: String { uuid.uuidString.lowercased() }
}

/// A named group of frames in one room's list. `members` runs in the order its sessions joined, and a folder from before
/// rooms belongs to Personal (SPEC 11.13).
public struct Folder: Codable, Hashable, Sendable, Identifiable {
    public var id: FolderID
    public var name: String
    public var members: [SessionID]
    public var isOpen: Bool
    public var room: Room

    public init(id: FolderID, name: String, members: [SessionID] = [], isOpen: Bool = true, room: Room = .personal) {
        self.id = id
        self.name = name
        self.members = members
        self.isOpen = isOpen
        self.room = room
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case members
        case isOpen = "open"
        case room
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(FolderID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        members = try container.decode([SessionID].self, forKey: .members)
        isOpen = try container.decode(Bool.self, forKey: .isOpen)
        room = (try? container.decodeIfPresent(Room.self, forKey: .room)) ?? .personal
    }
}

/// What changes the folders, applied in the order the user acts. `create` is New Folder, holding the active leaf
/// or the selected rows. `move` is Move to Folder, or a row dropped on a folder row. `remove` takes a session out
/// of its folder, as closing its leaf does.
public enum FolderInput: Hashable, Sendable {
    case create(FolderID, name: String, holding: [SessionID])
    case move(SessionID, to: FolderID)
    case remove(SessionID)
    case rename(FolderID, to: String)
    case collapse(FolderID)
    case expand(FolderID)
    case ungroup(FolderID)
}

/// The Leaves view's folders, in the order they were made, as SPEC 11.2 lays them out. A session belongs to one
/// folder at most: joining a folder, new or old, takes it out of any other, and it joins at the end. A folder that
/// loses its last session stays until it is ungrouped, and ungrouping keeps its leaves, loose. A new folder is
/// open. An input that names a folder that does not exist, or asks for what already holds, changes nothing.
public struct Folders: RandomAccessCollection, Codable, Hashable, Sendable {
    private var folders: [Folder] = []

    public init() {}

    public init(from decoder: any Decoder) throws {
        folders = try decoder.singleValueContainer().decode([Folder].self)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(folders)
    }

    public var startIndex: Int { folders.startIndex }
    public var endIndex: Int { folders.endIndex }

    public subscript(position: Int) -> Folder { folders[position] }

    public subscript(id id: FolderID) -> Folder? {
        folders.first { $0.id == id }
    }

    public func folder(holding session: SessionID) -> Folder? {
        folders.first { $0.members.contains(session) }
    }

    /// The folders of one room, in the order made.
    public func inRoom(_ room: Room) -> Folders {
        var shown = Folders()
        shown.folders = folders.filter { $0.room == room }
        return shown
    }

    /// Gives a folder the room it was made in.
    public mutating func place(_ id: FolderID, in room: Room) {
        guard let index = position(of: id) else { return }
        folders[index].room = room
    }

    /// Returns whether the folders changed, so the caller knows to save them.
    @discardableResult
    public mutating func apply(_ input: FolderInput) -> Bool {
        switch input {
        case .create(let id, let name, let sessions):
            guard position(of: id) == nil else { return false }
            var members: [SessionID] = []
            for session in sessions where !members.contains(session) {
                takeOut(session)
                members.append(session)
            }
            folders.append(Folder(id: id, name: name, members: members))
            return true
        case .move(let session, let id):
            guard let target = position(of: id), !folders[target].members.contains(session) else { return false }
            takeOut(session)
            folders[target].members.append(session)
            return true
        case .remove(let session):
            return takeOut(session)
        case .rename(let id, let name):
            return change(id) { $0.name = name }
        case .collapse(let id):
            return change(id) { $0.isOpen = false }
        case .expand(let id):
            return change(id) { $0.isOpen = true }
        case .ungroup(let id):
            guard let index = position(of: id) else { return false }
            folders.remove(at: index)
            return true
        }
    }

    private func position(of id: FolderID) -> Int? {
        folders.firstIndex { $0.id == id }
    }

    @discardableResult
    private mutating func takeOut(_ session: SessionID) -> Bool {
        guard let index = folders.firstIndex(where: { $0.members.contains(session) }) else { return false }
        folders[index].members.removeAll { $0 == session }
        return true
    }

    private mutating func change(_ id: FolderID, _ edit: (inout Folder) -> Void) -> Bool {
        guard let index = position(of: id) else { return false }
        let before = folders[index]
        edit(&folders[index])
        return folders[index] != before
    }
}
