import AppKit
import PliDesign
import PliProtocol
import PliState
@testable import PliUI

/// A host the test drives by hand: sessions it lists, folders it applies as the session manager does, and a record of
/// what the sidebar asked of it.
@MainActor final class FakeSidebarHost: SidebarHost {
    let sessionsModel = SessionsModel()
    var favorites: [Favorite] = []
    private(set) var room = Room.personal
    /// The hidden room's most urgent mark, as the session manager publishes it.
    var waiting: [Room: Mark] = [:] { didSet { publish() } }
    var running: [Room: Int] = [:] { didSet { publish() } }
    var sidebarHidden = false
    private(set) var folders = Folders()
    private(set) var summaries: [SessionSummary] = []
    var places: [SessionID: SessionPlace] = [:]
    private(set) var activated: [SessionID] = []
    private(set) var opened: [SessionPlace] = []
    private(set) var folderInputs: [FolderInput] = []
    /// What the sidebar asked a rename to write, as given.
    private(set) var renames: [(id: SessionID, name: String)] = []

    init(_ summaries: [SessionSummary] = []) {
        self.summaries = summaries
        publish()
    }

    func set(_ summaries: [SessionSummary]) {
        self.summaries = summaries
        publish()
    }

    func publish() {
        let held = summaries.map { item in
            SessionSummary(
                id: item.id, number: item.number, repository: item.repository, worktree: item.worktree, isOnCanvas: item.isOnCanvas,
                isActive: item.isActive, mark: item.mark, folder: folders.folder(holding: item.id)?.id, creationOrder: item.creationOrder)
        }
        sessionsModel.publish(held, folders: folders, waiting: waiting, running: running)
    }

    func setFavorites(_ favorites: [Favorite]) { self.favorites = favorites }
    func setRoom(_ room: Room) { self.room = room }

    func changeFolders(_ input: FolderInput) {
        folderInputs.append(input)
        guard folders.apply(input) else { return }
        publish()
    }

    private(set) var roomNames: [Room: String] = [:]
    func roomName(_ room: Room) -> String { roomNames[room] ?? RoomCatalog.name(of: room) }
    func renameRoom(_ room: Room, to name: String) {
        roomNames[room] = name.isEmpty ? nil : name
        publish()
    }

    func renameFrame(_ id: SessionID, to name: String) {
        renames.append((id, name))
        let given = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let index = summaries.firstIndex(where: { $0.id == id }), !given.isEmpty else { return }
        let item = summaries[index]
        summaries[index] = SessionSummary(
            id: item.id, number: item.number, repository: item.repository, worktree: given, isOnCanvas: item.isOnCanvas,
            isActive: item.isActive, mark: item.mark, folder: item.folder, creationOrder: item.creationOrder)
        publish()
    }

    func activate(_ id: SessionID) { activated.append(id) }

    func place(of id: SessionID) -> SessionPlace? { places[id] }
    func openFrame(at place: SessionPlace, interactive: Bool) { opened.append(place) }
}

/// A canvas that records the lifts the sidebar asks for.
@MainActor final class FakeLifts: LiftCoordinator {
    enum Call: Equatable {
        case lift(Set<SessionID>, LiftSource)
        case settle
    }

    private(set) var liftedSessions: Set<SessionID> = []
    private(set) var calls: [Call] = []

    func lift(_ sessions: Set<SessionID>, from source: LiftSource) {
        calls.append(.lift(sessions, source))
        liftedSessions = sessions
    }

    func settle() {
        calls.append(.settle)
        liftedSessions = []
    }
}

/// A sidebar on a host in a window the test owns.
@MainActor final class SidebarStage {
    let host: any SidebarHost
    let lifts = FakeLifts()
    let view: PliUI.SidebarView
    let window: NSWindow
    let controller: SidebarController
    let registry = CommandRegistry()

    init(host: any SidebarHost, size: CGSize = CGSize(width: 260, height: 900)) {
        _ = NSApplication.shared
        self.host = host
        view = PliUI.SidebarView(frame: NSRect(origin: .zero, size: size))
        window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        view.connect(host: host, lifts: lifts, commands: registry)
        view.layoutSubtreeIfNeeded()
        controller = view.controller!
    }

    convenience init(_ summaries: [SessionSummary], favorites: [Favorite] = [], size: CGSize = CGSize(width: 260, height: 900)) {
        let host = FakeSidebarHost(summaries)
        host.favorites = favorites
        self.init(host: host, size: size)
    }

    var fake: FakeSidebarHost { host as! FakeSidebarHost }

    func close() { window.close() }

    func rowLayer(_ id: SidebarRowID) -> SidebarRowLayer? { view.listLayer.rowLayer(id) }

    /// The middle of a row, in card coordinates, as the controller counts.
    func center(_ id: SidebarRowID) -> CGPoint {
        let rect = controller.rect(of: id)!
        return CGPoint(x: rect.midX, y: rect.midY - controller.scroll)
    }

    func mouse(_ type: NSEvent.EventType, at point: CGPoint, modifiers: NSEvent.ModifierFlags = [], count: Int = 1) -> NSEvent {
        let list = view.list
        let local = CGPoint(x: point.x, y: point.y - controller.clip.minY)
        return NSEvent.mouseEvent(
            with: type, location: list.convert(local, to: nil), modifierFlags: modifiers, timestamp: 0,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: count, pressure: 1)!
    }

    /// A click on a row's middle through the list's own mouse handlers.
    func click(_ id: SidebarRowID, modifiers: NSEvent.ModifierFlags = [], count: Int = 1) {
        let point = center(id)
        view.list.mouseDown(with: mouse(.leftMouseDown, at: point, modifiers: modifiers, count: count))
        view.list.mouseUp(with: mouse(.leftMouseUp, at: point, modifiers: modifiers, count: count))
    }

    func key(_ characters: String, code: UInt16, modifiers: NSEvent.ModifierFlags = []) -> NSEvent {
        NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: window.windowNumber, context: nil,
            characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!
    }

    func press(_ key: SidebarKeyCode) {
        view.list.keyDown(with: self.key(key.characters, code: key.code))
    }
}

enum SidebarKeyCode {
    case up, down, left, right, `return`, escape, delete, character(String)

    var code: UInt16 {
        switch self {
        case .up: 126
        case .down: 125
        case .left: 123
        case .right: 124
        case .return: 36
        case .escape: 53
        case .delete: 51
        case .character(let text): ["j": 38, "k": 40, "p": 35][text] ?? 0
        }
    }

    var characters: String {
        switch self {
        case .character(let text): text
        case .return: "\r"
        case .escape: "\u{1b}"
        case .delete: "\u{7f}"
        default: ""
        }
    }
}
