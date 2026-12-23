import PliProtocol
import PliState

/// One session as the canvas, the sidebar and the commands show it.
public struct SessionSummary: Hashable, Sendable, Identifiable {
    public let id: SessionID
    /// The frame's number: on-canvas frames from 1 in spiral order, the active one first, then off-canvas frames
    /// from the most recent.
    public let number: Int
    /// The repository's folder name, or `~` for the home folder.
    public let repository: String
    /// The worktree's folder name, or `~` for the home folder.
    public let worktree: String
    public let isOnCanvas: Bool
    public let isActive: Bool
    /// The state mark, from the agent's state and the session's helper (SPEC 9.2).
    public let mark: Mark
    /// The folder that holds the frame in the Frames view, if any (SPEC 11.2).
    public let folder: FolderID?
    /// The frame's place among all of them by when it was made, which never changes while it lives. The sidebar orders
    /// its rows by it, so activating a frame never moves its row (SPEC 11). It reads as the number when none is given.
    public let creationOrder: Int
    public let detail: String?
    /// The model the frame runs, for its sidebar row's pill: the one its room chose, or the one its Claude session last
    /// answered with (SPEC 11.1).
    public let model: String?

    public init(
        id: SessionID, number: Int, repository: String, worktree: String, isOnCanvas: Bool, isActive: Bool, mark: Mark,
        folder: FolderID?, creationOrder: Int? = nil, detail: String? = nil, model: String? = nil
    ) {
        self.detail = detail
        self.model = model
        self.id = id
        self.number = number
        self.repository = repository
        self.worktree = worktree
        self.isOnCanvas = isOnCanvas
        self.isActive = isActive
        self.mark = mark
        self.folder = folder
        self.creationOrder = creationOrder ?? number
    }
}

/// Every session in frame-number order, with the folders, as the session manager last published them. It is read
/// only: the session manager alone updates it, and the canvas, the sidebar and the commands observe it. A change
/// reaches observers once, and only when something they show changed.
@MainActor
public final class SessionsModel {
    public private(set) var sessions: [SessionSummary] = []
    public private(set) var folders = Folders()
    /// The most urgent mark in the room not on screen, which its segment carries so a session that needs the owner
    /// never hides there (SPEC 11.13).
    /// Each hidden room's most urgent mark, for its segment of the switch (SPEC 11.13).
    public private(set) var waiting: [Room: Mark] = [:]
    /// How many of each room's frames have a session starting, connecting or live. A room with none has no entry.
    public private(set) var running: [Room: Int] = [:]
    private var positions: [SessionID: Int] = [:]
    private let observers = Observers<SessionsModel>()

    public init() {}

    public subscript(id: SessionID) -> SessionSummary? {
        positions[id].map { sessions[$0] }
    }

    /// The active frame's session, the one numbered 1 while any frame is on canvas.
    public var active: SessionSummary? {
        sessions.first.flatMap { $0.isActive ? $0 : nil }
    }

    /// Calls `handler` after each change, until the observation is cancelled or let go.
    public func observe(_ handler: @escaping @MainActor (SessionsModel) -> Void) -> Observation {
        observers.add(handler)
    }

    func publish(_ sessions: [SessionSummary], folders: Folders, waiting: [Room: Mark] = [:], running: [Room: Int] = [:]) {
        guard sessions != self.sessions || folders != self.folders || waiting != self.waiting || running != self.running else { return }
        self.sessions = sessions
        self.folders = folders
        self.waiting = waiting
        self.running = running
        positions = Dictionary(uniqueKeysWithValues: sessions.enumerated().map { ($0.element.id, $0.offset) })
        observers.notify(self)
    }
}
