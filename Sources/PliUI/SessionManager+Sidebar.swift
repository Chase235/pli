import Foundation
import PliDesign
import PliProtocol
import PliState

extension Room {
    public var other: Room { self == .work ? .personal : .work }

    /// Work works in Day and Personal in Graphite, so the room on screen is never in doubt (SPEC 11.13).
    public var appearance: Appearance { self == .work ? .day : .graphite }
}

extension SessionManager: SidebarHost {
    func setFavorites(_ favorites: [Favorite]) {
        guard favorites != self.favorites else { return }
        self.favorites = favorites
        scheduleSave()
    }

    func place(of id: SessionID) -> SessionPlace? {
        record(for: id).map { SessionPlace(worktree: $0.worktree, repository: $0.repository) }
    }

    func openFrame(at place: SessionPlace) {
        openLeaf(.shell, in: place)
    }
}

extension SessionManager {
    func roomName(_ room: Room) -> String { roomNames[room] ?? room.name }

    func renameRoom(_ room: Room, to name: String) {
        setRoomName(name.isEmpty || name == room.name ? nil : name, for: room)
    }
}
