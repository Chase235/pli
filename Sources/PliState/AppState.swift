import PliProtocol

public struct Favorite: Codable, Hashable, Sendable {
    public var worktree: String
    public var repository: String

    public init(worktree: String, repository: String) {
        self.worktree = worktree
        self.repository = repository
    }
}

/// Everything pli restores at launch. `canvas` lists the on-canvas leaves in spiral order, the active leaf first.
/// `sessions` holds every session's record, and the Leaves view lists off-canvas leaves in its order. `folders`
/// holds the Leaves view's folders in the order they were made. `parked` lists the sessions the owner sent off
/// canvas, which stay off when the canvas has room. `canvas` lists every session the owner wants on canvas, the
/// ones the screen has no room for among them.
/// A missing key reads as its default; another version does not decode.
public struct AppState: Codable, Hashable, Sendable {
    public static let version = 1
    /// The minor format this build writes. Format 2 keeps a room id the build does not offer. A file without the stamp
    /// predates that, so its unknown rooms read as Personal, as they did through 0.5.1.
    public static let format = 2

    public var favorites: [Favorite]
    /// The room on screen. A file from before rooms reads as Personal.
    public var room: Room
    public var canvas: [SessionID]
    public var sessions: [SessionRecord]
    public var folders: Folders
    /// Keyed by each entry's identity, which the app chooses. It only orders ties, so a map this build cannot
    /// read comes back empty rather than costing the whole file.
    public var palette: [String: PaletteUse]
    /// A list this build cannot read comes back empty, as the palette does, and a session it does not know is
    /// ignored where it is used, so a bad entry never costs the file.
    public var parked: [SessionID]
    /// Whether Cmd-S hid the sidebar, so the canvas takes its place at the next launch too. A value this build cannot
    /// read shows the sidebar, as the palette's and the parked list's unreadable values read as empty.
    public var sidebarHidden: Bool
    /// The owner's names for the rooms. A room absent here shows its own name.
    public var roomNames: [Room: String]

    public init(
        favorites: [Favorite] = [], room: Room = .personal, canvas: [SessionID] = [],
        sessions: [SessionRecord] = [], folders: Folders = Folders(), palette: [String: PaletteUse] = [:],
        parked: [SessionID] = [], sidebarHidden: Bool = false, roomNames: [Room: String] = [:]
    ) {
        self.favorites = favorites
        self.room = room
        self.canvas = canvas
        self.sessions = sessions
        self.folders = folders
        self.palette = palette
        self.parked = parked
        self.sidebarHidden = sidebarHidden
        self.roomNames = roomNames
    }

    private enum CodingKeys: String, CodingKey {
        case version
        case format
        case favorites
        case room
        case canvas
        case sessions
        case folders
        case palette
        case parked
        case sidebarHidden
        case roomNames
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let version = try container.decode(Int.self, forKey: .version)
        guard version == Self.version else {
            throw DecodingError.dataCorruptedError(forKey: .version, in: container, debugDescription: "state version \(version)")
        }
        favorites = try container.decodeIfPresent([Favorite].self, forKey: .favorites) ?? []
        room = (try? container.decodeIfPresent(Room.self, forKey: .room)) ?? .personal
        canvas = try container.decodeIfPresent([SessionID].self, forKey: .canvas) ?? []
        sessions = try container.decodeIfPresent([SessionRecord].self, forKey: .sessions) ?? []
        folders = try container.decodeIfPresent(Folders.self, forKey: .folders) ?? Folders()
        palette = (try? container.decodeIfPresent([String: PaletteUse].self, forKey: .palette)) ?? [:]
        parked = (try? container.decodeIfPresent([SessionID].self, forKey: .parked)) ?? []
        sidebarHidden = (try? container.decodeIfPresent(Bool.self, forKey: .sidebarHidden)) ?? false
        let names = (try? container.decodeIfPresent([String: String].self, forKey: .roomNames)) ?? [:]
        roomNames = Dictionary(uniqueKeysWithValues: names.compactMap { key, name in key.isEmpty ? nil : (Room(key), name) })
        if ((try? container.decodeIfPresent(Int.self, forKey: .format)) ?? 1) < 2 { readRoomsAsBeforeTheyWereKept() }
    }

    private mutating func readRoomsAsBeforeTheyWereKept() {
        let known: Set<Room> = [.work, .personal]
        func old(_ room: Room) -> Room { known.contains(room) ? room : .personal }
        room = old(room)
        for index in sessions.indices { sessions[index].room = old(sessions[index].room) }
        for folder in folders where !known.contains(folder.room) { folders.place(folder.id, in: .personal) }
        roomNames = roomNames.filter { known.contains($0.key) }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(Self.version, forKey: .version)
        try container.encode(Self.format, forKey: .format)
        try container.encode(favorites, forKey: .favorites)
        try container.encode(room, forKey: .room)
        try container.encode(canvas, forKey: .canvas)
        try container.encode(sessions, forKey: .sessions)
        try container.encode(folders, forKey: .folders)
        try container.encode(palette, forKey: .palette)
        try container.encode(parked, forKey: .parked)
        try container.encode(sidebarHidden, forKey: .sidebarHidden)
        if !roomNames.isEmpty {
            try container.encode(Dictionary(uniqueKeysWithValues: roomNames.map { ($0.key.id, $0.value) }), forKey: .roomNames)
        }
    }

    /// Paths are absolute, no session, favorite or folder appears twice, and the canvas and the folders name only
    /// known sessions, once each.
    public func validate() throws(StateError) {
        var worktrees = Set<String>()
        for favorite in favorites {
            for path in [favorite.worktree, favorite.repository] where !path.hasPrefix("/") {
                throw .relativePath(path)
            }
            guard worktrees.insert(favorite.worktree).inserted else { throw .duplicateFavorite(favorite.worktree) }
        }
        var known = Set<SessionID>()
        for session in sessions {
            try session.validate()
            guard known.insert(session.id).inserted else { throw .duplicateSession(session.id) }
        }
        var placed = Set<SessionID>()
        for id in canvas {
            guard known.contains(id) else { throw .unknownCanvasSession(id) }
            guard placed.insert(id).inserted else { throw .duplicateCanvasSession(id) }
        }
        var folderIDs = Set<FolderID>()
        var grouped = Set<SessionID>()
        for folder in folders {
            guard folderIDs.insert(folder.id).inserted else { throw .duplicateFolder(folder.id) }
            for member in folder.members {
                guard known.contains(member) else { throw .unknownFolderSession(member) }
                guard grouped.insert(member).inserted else { throw .duplicateFolderSession(member) }
            }
        }
    }
}
