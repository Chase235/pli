import Foundation
import PliDesign
import PliState

/// What starting a frame in a room needs to know.
struct RoomLaunch {
    let home: String
    let record: SessionRecord?
    let defaults: UserDefaults
}

/// What a room's canvas holds: frames, as every room in the shared app does, or a kind a build adds.
struct RoomContent: Hashable, Sendable {
    let id: String

    init(_ id: String) { self.id = id }

    static let frames = RoomContent("frames")
}

/// One room a build offers (SPEC 11.13): its name until the owner renames it, its palette, the Claude Code config
/// folder its usage and stats read, and the environment a frame in it starts with. A nil value removes a variable.
@MainActor
struct RoomSpec {
    let room: Room
    let name: String
    let appearance: Appearance
    /// What its canvas holds. A room that holds anything but frames opens none.
    let content: RoomContent
    let configDirectory: @MainActor (_ home: String) -> String?
    let environment: @MainActor (RoomLaunch) -> [String: String?]
    /// Asked before a frame opens in the room; nil opens at once.
    let gate: FrameOpenGate?
    /// Why a frame cannot start in the room now, such as a credential it lacks, or nil. A refused frame fails with the
    /// reason and never starts its program on anything else.
    let refusal: (@MainActor (RoomLaunch) -> String?)?
    /// Variables whose launch values a Claude frame's program keeps, whatever the login shell's startup files set.
    let held: [String]
    let detail: (@MainActor (SessionRecord) -> String?)?
    /// `detail` reaches the label strip alone. A model the room chose goes to the row's pill, in place of the one pli
    /// reads from the Claude session, as SPEC 11.1 has it.
    let model: (@MainActor (SessionRecord) -> String?)?
    /// The room's two dials: their titles, how they read, and whether they ask again on a slow period.
    let dials: DialSpec

    init(
        room: Room, name: String, appearance: Appearance, content: RoomContent = .frames,
        configDirectory: @escaping @MainActor (_ home: String) -> String? = { _ in nil },
        environment: (@MainActor (RoomLaunch) -> [String: String?])? = nil, gate: FrameOpenGate? = nil,
        refusal: (@MainActor (RoomLaunch) -> String?)? = nil, held: [String] = [], detail: (@MainActor (SessionRecord) -> String?)? = nil,
        model: (@MainActor (SessionRecord) -> String?)? = nil, dials: DialSpec? = nil
    ) {
        self.held = held
        self.dials = dials ?? .claude(configDirectory: configDirectory)
        self.gate = gate
        self.refusal = refusal
        self.detail = detail
        self.model = model
        self.room = room
        self.name = name
        self.appearance = appearance
        self.content = content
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
    var titles: (String, String) { title() }
    private let title: @MainActor () -> (String, String)
    let fetch: @MainActor (_ home: String) -> UsageMonitor.Fetch
    /// How often they ask again with nothing else prompting them, or never.
    let period: Duration?
    let spacing: Duration
    let warns: Bool
    /// Whether they ask only while the room shows: once as it arrives, then on the period until it leaves.
    let whileShown: Bool
    /// What the usage card shows for the room.
    var card: UsageCardSpec = .claude

    /// `titles` is read again each time the room shows or its dials change, so a room whose dials follow what it shows
    /// names them from it. `spacing` is the least time between two asks: a login's usage endpoint refuses asks that come
    /// too often, and a reading kept in memory can take one at any time. `warns` says whether a dial ahead of its pace or
    /// at its end takes the limit ink, which dials that count good news never do.
    init(
        titles: @escaping @autoclosure @MainActor () -> (String, String), fetch: @escaping @MainActor (_ home: String) -> UsageMonitor.Fetch,
        period: Duration?, spacing: Duration = .seconds(300), warns: Bool = true, whileShown: Bool = false, card: UsageCardSpec = .claude
    ) {
        title = titles
        self.fetch = fetch
        self.period = period
        self.spacing = spacing
        self.warns = warns
        self.whileShown = whileShown
        self.card = card
    }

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

    static func content(of room: Room) -> RoomContent { spec(room)?.content ?? .frames }

    static func configDirectory(of room: Room, home: String) -> String? { spec(room)?.configDirectory(home) }
}
