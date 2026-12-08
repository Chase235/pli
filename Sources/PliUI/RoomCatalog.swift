import Foundation
import PliDesign
import PliState

/// What starting a frame in a room needs to know.
struct RoomLaunch {
    let home: String
    let record: SessionRecord?
    let defaults: UserDefaults
}

/// One room a build offers (SPEC 11.13): its name until the owner renames it, its palette, the Claude Code config
/// folder its usage and stats read, and the environment a frame in it starts with. A nil value removes a variable.
@MainActor
struct RoomSpec {
    let room: Room
    let name: String
    let appearance: Appearance
    let configDirectory: @MainActor (_ home: String) -> String?
    let environment: @MainActor (RoomLaunch) -> [String: String?]
    /// Asked before a frame opens in the room; nil opens at once.
    let gate: FrameOpenGate?
    /// Why a frame cannot start in the room now, such as a credential it lacks, or nil. A refused frame fails with the
    /// reason and never starts its program on anything else.
    let refusal: (@MainActor (RoomLaunch) -> String?)?
    /// Variables whose launch values a Claude frame's program keeps, whatever the login shell's startup files set.
    let held: [String]
    /// What a frame's rows and strip add after its repository, such as the model it runs.
    let detail: (@MainActor (SessionRecord) -> String?)?
    /// The room's two dials: their titles, how they read, and whether they ask again on a slow period.
    let dials: DialSpec

    init(
        room: Room, name: String, appearance: Appearance,
        configDirectory: @escaping @MainActor (_ home: String) -> String? = { _ in nil },
        environment: (@MainActor (RoomLaunch) -> [String: String?])? = nil, gate: FrameOpenGate? = nil,
        refusal: (@MainActor (RoomLaunch) -> String?)? = nil, held: [String] = [], detail: (@MainActor (SessionRecord) -> String?)? = nil,
        dials: DialSpec? = nil
    ) {
        self.held = held
        self.dials = dials ?? .claude(configDirectory: configDirectory)
        self.gate = gate
        self.refusal = refusal
        self.detail = detail
        self.room = room
        self.name = name
        self.appearance = appearance
        self.configDirectory = configDirectory
        self.environment = environment ?? { launch in ["CLAUDE_CONFIG_DIR": configDirectory(launch.home)] }
    }

    static let work = RoomSpec(
        room: .work, name: "Work", appearance: .day,
        configDirectory: { home in Room.directory(Room.workLoginFolder(), home: home) })
    static let personal = RoomSpec(room: .personal, name: "Personal", appearance: .graphite)
}

/// A room's two dials (SPEC 11.12).
@MainActor
struct DialSpec {
    let titles: (String, String)
    let fetch: @MainActor (_ home: String) -> UsageMonitor.Fetch
    /// How often they ask again with nothing else prompting them, or never.
    let period: Duration?
    /// What the usage card shows for the room.
    var card: UsageCardSpec = .claude

    /// Claude Code's week and Fable limits, read through the room's config folder.
    static func claude(configDirectory: @escaping @MainActor (_ home: String) -> String?) -> DialSpec {
        DialSpec(titles: ("Week", "Fable"), fetch: { home in ClaudeUsage.fetch(configDirectory: configDirectory(home)) }, period: .seconds(900))
    }
}

/// The rooms this build offers, in the order the switch shows them and Cmd-Shift-L cycles them.
@MainActor
enum RoomCatalog {
    static let publicRooms: [RoomSpec] = [.work, .personal]
    private(set) static var rooms: [RoomSpec] = publicRooms

    static func install(_ rooms: [RoomSpec]) {
        precondition(!rooms.isEmpty, "a build offers at least one room")
        self.rooms = rooms
    }

    static var first: Room { rooms[0].room }

    static func spec(_ room: Room) -> RoomSpec? { rooms.first { $0.room == room } }

    static func next(after room: Room) -> Room {
        guard let index = rooms.firstIndex(where: { $0.room == room }) else { return first }
        return rooms[(index + 1) % rooms.count].room
    }

    static func name(of room: Room) -> String { spec(room)?.name ?? room.id }

    static func appearance(of room: Room) -> Appearance { spec(room)?.appearance ?? .graphite }

    static func configDirectory(of room: Room, home: String) -> String? { spec(room)?.configDirectory(home) }
}
