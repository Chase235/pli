import Foundation
import PliDesign
import PliProtocol
import PliState

extension SessionManager: SidebarHost {
    /// Where the active frame works, which the New Frame list offers first.
    var activePlace: SessionPlace? {
        canvas.active.flatMap { record(for: $0) }.map { SessionPlace(worktree: $0.worktree, repository: $0.repository) }
    }

    func setFavorites(_ favorites: [Favorite]) {
        guard favorites != self.favorites else { return }
        self.favorites = favorites
        scheduleSave()
    }

    func place(of id: SessionID) -> SessionPlace? {
        record(for: id).map { SessionPlace(worktree: $0.worktree, repository: $0.repository) }
    }

    func openFrame(at place: SessionPlace, interactive: Bool = true) {
        requestLeaf(.shell, in: place, interactive: interactive)
    }
}

extension SessionManager {
    func roomName(_ room: Room) -> String { roomNames[room] ?? RoomCatalog.name(of: room) }

    func renameRoom(_ room: Room, to name: String) {
        setRoomName(name.isEmpty || name == RoomCatalog.name(of: room) ? nil : name, for: room)
    }

    /// Adds each place not already a favorite, by worktree, after the others. Returns the ones added.
    func pin(_ places: [SessionPlace]) -> [SessionPlace] {
        var added: [SessionPlace] = []
        var next = favorites
        for place in places where !next.contains(where: { $0.worktree == place.worktree }) {
            next.append(Favorite(worktree: place.worktree, repository: place.repository))
            added.append(place)
        }
        setFavorites(next)
        return added
    }

    /// Takes off each favorite in one of `worktrees`. Returns the ones taken off.
    func unpin(_ worktrees: [String]) -> [String] {
        let off = favorites.map(\.worktree).filter(worktrees.contains)
        setFavorites(favorites.filter { !off.contains($0.worktree) })
        return off
    }
}
