import Foundation
import PliProtocol
import PliState

/// Where a session's worktree sits, and the repository it belongs to, as absolute paths.
struct SessionPlace: Hashable, Sendable {
    var worktree: String
    var repository: String
}

/// What the sidebar asks of the app: the sessions to list, the state it persists, and the acts a row can start. The
/// session manager is the host, and a test stands in for it.
@MainActor
protocol SidebarHost: AnyObject {
    var sessionsModel: SessionsModel { get }
    /// A room's name as the owner gave it, or its own (SPEC 11.13).
    func roomName(_ room: Room) -> String
    /// An empty name restores the room's own.
    func renameRoom(_ room: Room, to name: String)
    /// Pinned worktrees, kept across launches (SPEC 11, 17).
    var favorites: [Favorite] { get }
    /// The room on screen, Work or Personal, kept across launches (SPEC 11.13).
    var room: Room { get }
    /// Cmd-S has the sidebar away, so nothing in it takes keys or commands.
    var sidebarHidden: Bool { get }
    func setFavorites(_ favorites: [Favorite])
    func setRoom(_ room: Room)
    /// New Folder, Move to Folder, Rename Folder, Ungroup, and collapsing and expanding (SPEC 11.2).
    func changeFolders(_ input: FolderInput)
    /// Names a frame, or restores its worktree's name when `name` is empty (SPEC 11.1).
    func renameFrame(_ id: SessionID, to name: String)
    /// Makes a frame active, swapping it in or promoting it from off canvas.
    func activate(_ id: SessionID)
    func place(of id: SessionID) -> SessionPlace?
    /// A favorite with no live session starts one (SPEC 11): a terminal session in the worktree.
    func openFrame(at place: SessionPlace, interactive: Bool)
}
