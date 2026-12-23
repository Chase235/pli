import Darwin
import Foundation
import os
import PliDesign
import PliLayout
import PliProtocol
import PliState
import PliTerminal

/// Everything the session manager reads from the outside world, so tests can point it at a private folder.
struct SessionEnvironment: Sendable {
    var runtime: RuntimeDirectory
    var stateDirectory: URL
    var helpersDirectory: URL
    var helperSource: URL?
    var build: String
    var processEnvironment: [String: String]
    var home: String
    var locale: String
    /// The account's login shell, which every session's `SHELL` takes in place of the one pli itself inherited. Nil
    /// leaves `SHELL` as it came.
    var loginShell: String?
    var scrollbackBytes = 10 << 20
    var saveDelay: Duration = .milliseconds(500)
    /// The bundle's folder holding the `pli` command line tool, which every frame's PATH ends with. Nil in a build without it.
    var cliFolder: String?

    var cli: String? { cliFolder.map { $0 + "/pli" } }
}

enum NewLeaf: Sendable {
    case claude
    case shell
}

/// Owns every session, as SPEC 6 lays out: their helpers, links, mirrors and records, and the canvas order.
///
/// On canvas a live session holds an interactive link and a mirror. Off canvas it holds an events link and
/// nothing else. A session with no helper is dormant until its leaf comes on canvas. Structural changes are saved
/// after a quiet pause.
@MainActor
final class SessionManager {
    static let defaultSize = TerminalSize(columns: 80, rows: 24)

    let environment: SessionEnvironment
    weak var observer: (any SessionObserver)?
    /// What every surface shows of the sessions, published after each change.
    let sessionsModel = SessionsModel()
    private(set) var canvas = CanvasModel()
    private(set) var folders = Folders()
    /// How many frames the canvas holds, until its first layout says. It starts at the most there is, so a launch keeps
    /// every frame the last one left on canvas for that layout to place.
    private(set) var cap = LayoutInput.maxFrames
    private(set) var focused: SessionID?
    private var sessions: [SessionID: Session] = [:]
    private var attention = AttentionQueue()
    var favorites: [Favorite] = []
    /// The room on screen, whose canvas is `canvas`. The other room's canvas waits in `hidden` with its order and its
    /// parked frames, and its sessions run on with no mirrors (SPEC 11.13).
    private(set) var room: Room = .personal {
        didSet { if RoomCatalog.content(of: room) == .frames { lastFramesRoom = room } }
    }
    private var lastFramesRoom: Room?
    private var hidden: [Room: CanvasModel] = [:]
    private var hiddenLeaves: [SessionID] { hidden.values.flatMap(\.leaves) }
    private var hiddenWanted: [SessionID] { hidden.values.flatMap(\.wanted) }
    private var hiddenParked: [SessionID] { hidden.values.flatMap(\.parkedFrames) }
    private func hiddenRoom(holding id: SessionID) -> Room? { hidden.first { $0.value.contains(id) }?.key }
    /// Whether Cmd-S hid the sidebar. The canvas lays out across its width, and the choice is kept across launches.
    private(set) var sidebarHidden = false
    private(set) var roomNames: [Room: String] = [:]
    /// The launch found no saved state, as on a new install.
    private(set) var startedFresh = false

    /// Frames of rooms this build does not offer, written back with every save.
    private struct Outside {
        var records: [SessionRecord] = []
        var canvas: [SessionID] = []
        var parked: [SessionID] = []
    }
    private var outside = Outside()

    /// Where a frame asked for from a room that holds none goes: the room of frames last on screen, or with none yet the
    /// first the build offers.
    var framesRoom: Room {
        lastFramesRoom ?? RoomCatalog.rooms.first { $0.content == .frames }?.room ?? RoomCatalog.first
    }

    /// The room of frames an earlier launch left last, for a launch that opens in a room without frames. A room of
    /// frames this launch has already shown keeps its place.
    func remember(framesRoom room: Room) {
        guard lastFramesRoom == nil, RoomCatalog.content(of: room) == .frames else { return }
        lastFramesRoom = room
    }

    func setRoomName(_ name: String?, for room: Room) {
        guard roomNames[room] != name else { return }
        roomNames[room] = name
        scheduleSave()
    }
    /// Told whenever the choice changes or a launch loads one, so the command that toggles it can say what comes next.
    var onSidebarVisibilityChange: ((Bool) -> Void)?
    /// Told whenever the room changes or a launch loads one, so the commands both rooms share can say what they do there.
    var onRoomChange: ((Room) -> Void)?
    /// A frame's agent left `working`, which is when its room's usage gauges ask again (SPEC 11.12).
    var onReplyFinished: ((Room) -> Void)?
    private var palette: [String: PaletteUse] = [:]
    private var nextLinkID = 0
    private var pendingSave: DispatchWorkItem?
    private let io = DispatchQueue(label: "com.chasegobble.pli.io", qos: .userInitiated)
    private let claudeSessions: ClaudeSessions
    private let saveQueue = DispatchQueue(label: "com.chasegobble.pli.state", qos: .utility)
    private let store: StateStore
    private let launcher: HelperLauncher
    private let log = Logger(subsystem: "com.chasegobble.pli", category: "sessions")

    init(environment: SessionEnvironment, claudeSessions: ClaudeSessions = ClaudeSessions()) {
        self.environment = environment
        self.claudeSessions = claudeSessions
        store = StateStore(
            directory: environment.stateDirectory,
            roomAliases: UserDefaults.standard.dictionary(forKey: "roomAliases") as? [String: String] ?? [:])
        launcher = HelperLauncher(
            queue: io, source: environment.helperSource, directory: environment.helpersDirectory,
            runtime: environment.runtime)
    }

    func record(for id: SessionID) -> SessionRecord? { sessions[id]?.record }

    /// Every session in every room with the place it works in: the shown room's first, then the rest, oldest first.
    var places: [(SessionID, SessionPlace)] {
        sessions.values.map(\.record)
            .sorted { ($0.room == room ? 0 : 1, $0.created) < ($1.room == room ? 0 : 1, $1.created) }
            .map { ($0.id, SessionPlace(worktree: $0.worktree, repository: $0.repository)) }
    }
    func status(for id: SessionID) -> SessionStatus? { sessions[id]?.status }
    func terminal(for id: SessionID) -> Terminal? { sessions[id]?.mirror?.terminal }
    func title(for id: SessionID) -> String? { sessions[id]?.title }

    func mark(for id: SessionID) -> Mark {
        guard let session = sessions[id] else { return .smallDimDot }
        switch session.status {
        case .exited: return .dash
        case .failed: return .ring
        case .dormant: return .smallDimDot
        case .starting, .connecting, .live: return Mark(session.record.agent)
        }
    }

    /// Rebuilds the canvas from the saved state and every helper still running, as SPEC 6.5 asks.
    func start() {
        let saved = load()
        favorites = saved.favorites
        // A room this build does not offer stays in the file but never comes on screen.
        room = RoomCatalog.spec(saved.room) == nil ? RoomCatalog.first : saved.room
        onRoomChange?(room)
        roomNames = saved.roomNames
        if saved.sidebarHidden != sidebarHidden {
            sidebarHidden = saved.sidebarHidden
            onSidebarVisibilityChange?(sidebarHidden)
        }
        folders = saved.folders
        palette = saved.palette
        let running = scanRuntime()
        // A room this build does not offer keeps its frames as they were written: never shown, launched or adopted.
        let away = saved.sessions.filter { RoomCatalog.spec($0.room) == nil }
        let awayIDs = Set(away.map(\.id))
        outside = Outside(
            records: away, canvas: saved.canvas.filter(awayIDs.contains), parked: saved.parked.filter(awayIDs.contains))
        for record in saved.sessions where !awayIDs.contains(record.id) {
            let live = running[record.id] != nil || Self.answers(socketPath(record.id))
            sessions[record.id] = Session(record: record, status: live ? .connecting : .dormant)
        }
        var adopted: [SessionID] = []
        for info in running.values.sorted(by: { $0.started < $1.started })
        where sessions[info.session] == nil && !awayIDs.contains(info.session) {
            let record = SessionRecord(
                id: info.session, kind: info.kind, worktree: info.worktree, repository: info.worktree,
                name: LaunchPlan.name(worktree: info.worktree, home: environment.home), created: info.started, room: room)
            sessions[info.session] = Session(record: record, status: .connecting)
            adopted.append(info.session)
        }
        // Every session that was not parked returns to the canvas, up to the cap, a dormant one too: after a reboot each
        // frame comes back where it was (SPEC 6.5). The cap only limits what shows.
        func launched(_ which: Room) -> CanvasModel {
            let mine = { [sessions] (id: SessionID) in sessions[id]?.record.room == which }
            return CanvasModel.launched(
                canvas: (saved.canvas + adopted).filter(mine), others: saved.sessions.map(\.id).filter(mine),
                live: Set(sessions.filter { $0.value.record.room == which }.keys),
                parked: Set(saved.parked.filter(mine)), cap: cap)
        }
        canvas = launched(room)
        hidden = Dictionary(uniqueKeysWithValues: RoomCatalog.rooms.filter { $0.room != room }.map { ($0.room, launched($0.room)) })
        for id in canvas.leaves + hiddenLeaves where sessions[id]?.isConnected == true {
            connect(id)
        }
        // A frame on screen whose helper is gone starts again now; any other starts when it comes on canvas.
        for id in canvas.onCanvas where sessions[id]?.status == .dormant {
            restart(id)
        }
        canvasChanged()
        // What was adopted or reordered here is in memory only until a save, which a crash would lose.
        if !adopted.isEmpty || Set(canvas.wanted + hiddenWanted + outside.canvas) != Set(saved.canvas)
            || Set(canvas.parkedFrames + hiddenParked + outside.parked) != Set(saved.parked) {
            scheduleSave()
        }
    }

    private func load() -> AppState {
        do {
            let result = try store.load()
            startedFresh = result == .fresh
            if case .recovered(let movedTo, let problem) = result {
                log.error("state.json was unreadable (\(String(describing: problem), privacy: .public)); moved to \(movedTo.path, privacy: .public)")
            }
            return result.state
        } catch {
            log.error("state.json could not be read: \(String(describing: error), privacy: .public)")
            return AppState()
        }
    }

    private func scanRuntime() -> [SessionID: HelperInfo] {
        let folder = environment.runtime.path
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder) else { return [:] }
        var found: [SessionID: HelperInfo] = [:]
        for name in names where name.hasSuffix(".json") {
            let path = folder + "/" + name
            guard let attributes = try? FileManager.default.attributesOfItem(atPath: path),
                  attributes[.type] as? FileAttributeType == .typeRegular,
                  let bytes = attributes[.size] as? Int, bytes <= 64 << 10,
                  let data = FileManager.default.contents(atPath: path),
                  let info = try? JSONDecoder().decode(HelperInfo.self, from: data),
                  info.version == Wire.major, info.worktree.hasPrefix("/"), name == info.session.short + ".json"
            else { continue }
            if let earlier = found[info.session], earlier.started > info.started { continue }
            found[info.session] = info
        }
        return found
    }

    /// Hides or shows the sidebar. The canvas lays out again, which moves its cap and so may bring bumped frames back.
    func setSidebarHidden(_ hidden: Bool) {
        guard hidden != sidebarHidden else { return }
        sidebarHidden = hidden
        onSidebarVisibilityChange?(hidden)
        canvasChanged()
        scheduleSave()
    }

    func setCap(_ cap: Int) {
        let next = max(cap, 1)
        guard next != self.cap else { return }
        self.cap = next
        refill()
    }

    /// Makes the canvas right for the cap: the smallest frames go off when it fell, and the bumped ones return in
    /// order when it rose or a frame closed, so a frame the owner asked to see shows whenever there is room.
    private func refill() {
        let change = canvas.fit(cap: cap)
        if !change.isEmpty { apply(change) }
    }

    /// Cmd-1 to Cmd-9. False when no leaf has that number.
    @discardableResult
    func activate(number: Int) -> Bool {
        guard let id = canvas.session(number: number) else { return false }
        activate(id)
        return true
    }

    func activate(_ id: SessionID) {
        if let other = hiddenRoom(holding: id) { setRoom(other) }
        guard canvas.contains(id) else { return }
        let before = canvas.onCanvas
        let change = canvas.activate(id, cap: cap)
        if change.isEmpty, before == canvas.onCanvas { return }
        apply(change)
        acknowledge(id)
    }

    /// Cmd-T and Cmd-Shift-T: a new leaf in the active leaf's worktree, or the home folder with none open. A favorite
    /// with no live session names the worktree it starts in.
    /// Every way the owner opens a frame: through the room's own step first, when it has one. A room that holds no
    /// frames opens none.
    func requestLeaf(_ kind: NewLeaf, in place: SessionPlace? = nil, interactive: Bool = true) {
        let room = self.room
        guard RoomCatalog.content(of: room) == .frames else { return }
        guard let gate = RoomCatalog.spec(room)?.gate else {
            openLeaf(kind, in: place)
            return
        }
        gate.prepare(FrameRequest(room: room, kind: kind, place: place, interactive: interactive)) { [weak self] extras in
            guard let self, let extras, self.room == room else { return }
            self.openLeaf(kind, in: place, extras: extras)
        }
    }

    /// A frame in `target`, the room on screen when nil. In a hidden room it joins that room's canvas and the screen stays.
    @discardableResult
    func openLeaf(
        _ kind: NewLeaf, in place: SessionPlace? = nil, extras: [String: JSONValue] = [:], room target: Room? = nil,
        name: String? = nil, firstStart: [String] = []
    ) -> SessionID {
        let target = target ?? room
        let base = target == room ? canvas.active.flatMap { sessions[$0]?.record } : nil
        let worktree = place?.worktree ?? base?.worktree ?? environment.home
        let id = SessionID()
        var record = SessionRecord(
            id: id, kind: kind == .claude ? .claude(session: UUID()) : .shell, worktree: worktree,
            repository: place?.repository ?? base?.repository ?? worktree,
            name: name ?? LaunchPlan.name(worktree: worktree, home: environment.home), created: .now(), room: target)
        record.extras = extras
        let session = Session(record: record, status: .starting)
        session.firstStart = firstStart
        sessions[id] = session
        if target == room {
            let change = canvas.insert(id, cap: cap)
            apply(CanvasChange(entered: [], left: change.left))
        } else {
            var other = hidden[target] ?? CanvasModel()
            _ = other.insert(id, cap: cap)
            hidden[target] = other
            canvasChanged()
            scheduleSave()
        }
        spawn(id, resume: false)
        return id
    }

    /// The Setup frame: in Personal's room id whatever room shows, at home. With `arguments` it runs Claude Code with
    /// them on its first start; without, it is the frame the install panel covers, marked so Set Up pli can close it.
    /// `pathFolder` is where `claude` was found when the login PATH lacks it, kept on the record for every start.
    @discardableResult
    func openSetup(arguments: [String]?, pathFolder: String? = nil) -> SessionID {
        let home = SessionPlace(worktree: environment.home, repository: environment.home)
        guard let arguments else {
            return openLeaf(.shell, in: home, extras: [Self.setupMark: Self.panelMark], room: .personal, name: SetupLaunch.frameName)
        }
        let extras = pathFolder.map { [LaunchPlan.pathFolderKey: JSONValue.string($0)] } ?? [:]
        return openLeaf(.claude, in: home, extras: extras, room: .personal, name: SetupLaunch.frameName, firstStart: arguments)
    }

    func closeSetupPanels() {
        for (id, session) in sessions where session.record.extras[Self.setupMark] == Self.panelMark { close(id) }
    }

    static let setupMark = "setup"
    static let panelMark = JSONValue.string("panel")

    /// `pli open`'s frame in `target` (SPEC 11.13). A frame of that room already in the folder comes forward instead, the
    /// lowest number first: any frame when `kind` is nil, only a Claude frame for `.claude`. On screen it opens through
    /// the room's own step; a hidden room opens inside its own canvas and never comes on screen, and one with a step opens
    /// nothing, since the step shows only on screen.
    func openRequested(_ place: SessionPlace, kind: NewLeaf?, room target: Room) -> OpenOutcome {
        let path = SidebarController.trimmed(place.worktree)
        let counts = { [sessions] (id: SessionID) -> Bool in
            guard let record = sessions[id]?.record, SidebarController.trimmed(record.worktree) == path else { return false }
            guard kind == .claude else { return true }
            if case .claude = record.kind { return true }
            return false
        }
        if target == room {
            if let held = canvas.leaves.first(where: counts) {
                activate(held)
                return .broughtForward
            }
            requestLeaf(kind ?? .shell, in: place, interactive: false)
            return .opened
        }
        var other = hidden[target] ?? CanvasModel()
        if let held = other.leaves.first(where: counts) {
            _ = other.activate(held, cap: cap)
            hidden[target] = other
            scheduleSave()
            return .broughtForward
        }
        guard RoomCatalog.spec(target)?.gate == nil else { return .offScreenStep }
        openLeaf(kind ?? .shell, in: place, room: target)
        return .opened
    }

    /// Cmd-Shift-L and the switch. Nothing about a session changes: the leaving room's frames give up their mirrors
    /// and keep running, and the arriving room's frames take theirs (SPEC 11.13).
    func setRoom(_ next: Room) {
        guard next != room else { return }
        if let focused {
            sendFocus(false, to: focused)
            self.focused = nil
        }
        let leaving = canvas.onCanvas
        hidden[room] = canvas
        canvas = hidden.removeValue(forKey: next) ?? CanvasModel()
        room = next
        for id in leaving { leftCanvas(id) }
        for id in canvas.onCanvas { enteredCanvas(id) }
        onRoomChange?(room)
        let change = canvas.fit(cap: cap)
        if !change.isEmpty {
            apply(change)
        } else {
            canvasChanged()
            scheduleSave()
        }
    }

    func jumpToWaiting() {
        if let id = attention.next(from: canvas.active) { activate(id) }
    }

    func jumpBack() {
        if let id = attention.back(from: canvas.active) { activate(id) }
    }

    /// The program to name in the close prompt of SPEC 6.4, or nil when the leaf can close at once.
    func confirmationNeeded(toClose id: SessionID) -> String? {
        guard let session = sessions[id], session.isConnected else { return nil }
        if let name = session.foreground { return name }
        guard session.record.agent == .working else { return nil }
        if case .claude = session.record.kind { return "claude" }
        return "a program"
    }

    func close(_ id: SessionID) {
        guard let session = sessions.removeValue(forKey: id) else { return }
        if let link = session.link {
            link.finish(with: .close)
        } else if session.helperAnswered {
            // The link failed while the helper ran on, so a link of its own carries the Close.
            let link = HelperLink(
                queue: io, options: HelperLink.Options(role: .events, attach: Attach(output: false, formats: []), build: environment.build)
            ) { _ in }
            link.finish(with: .close)
            link.open(socketPath: socketPath(id))
        } else {
            session.process?.terminate()
        }
        session.link = nil
        session.mirror = nil
        if focused == id { focused = nil }
        attention.remove(id)
        folders.apply(.remove(id))
        canvas.remove(id)
        for key in Array(hidden.keys) { hidden[key]?.remove(id) }
        observer?.mirrorDidChange(id)
        let change = canvas.fit(cap: cap)
        for entered in change.entered { enteredCanvas(entered) }
        canvasChanged()
        scheduleSave()
    }

    /// Return on an exited or failed leaf starts its session again; a Claude session resumes its conversation.
    /// A failed leaf whose helper still runs reattaches to it instead, and starts one only if it has gone.
    func restart(_ id: SessionID) {
        guard let session = sessions[id] else { return }
        switch session.status {
        case .failed where session.helperAnswered:
            session.status = .connecting
            session.restarting = true
            session.attachFailures = 0
            sessionChanged(id)
            connect(id)
        case .exited where session.link != nil || session.helperAnswered:
            replaceHelper(session)
        case .exited, .failed, .dormant:
            respawn(session)
        case .starting, .connecting, .live:
            return
        }
    }

    /// A helper stays up after its program exits until it hears Close (SPEC 6.4), and the next cannot listen beside
    /// it, so this one hears Close and the next starts once it hangs up.
    private func replaceHelper(_ session: Session) {
        let id = session.record.id
        let last: (link: HelperLink, id: Int)
        if let link = session.link {
            last = (link, session.linkID)
        } else {
            last = makeLink(id, role: .events)
            last.link.open(socketPath: socketPath(id))
        }
        last.link.finish(with: .close, reportingEnd: true)
        session.replacedHelper = last
        session.link = nil
        session.linkRole = nil
        session.linkID = 0
        session.helperAnswered = false
        session.process = nil
        session.attempt += 1
        session.status = .starting
        sessionChanged(id)
    }

    /// A Claude frame resumes its conversation, and so does a shell frame that was running Claude Code (SPEC 6.5).
    private func respawn(_ session: Session) {
        if case .claude = session.record.kind {
            spawn(session.record.id, resume: true)
        } else {
            spawn(session.record.id, resume: session.record.conversation != nil)
        }
    }

    private func socketPath(_ id: SessionID) -> String {
        environment.runtime.path + "/" + id.short + ".sock"
    }

    /// macOS deletes files in the temporary folder after about three days untouched, which takes a long session's info
    /// file and leaves its socket. A saved session whose socket still answers is live, and its Hello names the session.
    static func answers(_ path: String) -> Bool {
        var address = sockaddr_un()
        let bytes = Array(path.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: address.sun_path) else { return false }
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return false }
        defer { Darwin.close(fd) }
        address.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &address.sun_path) { raw in
            raw.copyBytes(from: bytes)
            raw[bytes.count] = 0
        }
        let length = socklen_t(MemoryLayout<sockaddr_un>.size)
        return withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.connect(fd, $0, length) == 0 }
        }
    }

    /// The layout's grid for an on-canvas leaf. The mirror follows at once and the helper hears once per change.
    func setSize(_ size: TerminalSize, for id: SessionID) {
        guard let session = sessions[id] else { return }
        session.wantedSize = size
        resizeMirror(session)
        pushSize(session)
    }

    /// Keys, pastes and mouse events for an on-canvas leaf's program, which its helper encodes (SPEC 8.4).
    func send(_ item: InputItem, to id: SessionID) {
        guard let session = sessions[id] else { return }
        guard session.linkRole == .interactive, let link = session.link else {
            switch item {
            case .key, .paste:
                if session.status == .starting, canvas.onCanvas.contains(id) { session.typedAhead.append(item) }
            case .focus, .mouse:
                break
            }
            return
        }
        link.send(input: item)
        if case .mouse = item { return }
        acknowledge(id)
    }

    /// The leaf whose program has focus, or nil while pli is not key. Its program hears the change, and a leaf
    /// whose link is not up yet hears focus-in once it is.
    func setFocus(_ id: SessionID?) {
        guard id != focused else { return }
        if let previous = focused { sendFocus(false, to: previous) }
        focused = id
        if let id { sendFocus(true, to: id) }
    }

    private func sendFocus(_ focused: Bool, to id: SessionID) {
        guard let session = sessions[id], session.linkRole == .interactive else { return }
        session.link?.send(input: .focus(focused))
    }

    /// How many of the leaf's inputs its helper refused as busy on the current link.
    func busyRefusals(_ id: SessionID) -> Int {
        sessions[id]?.link?.busyRefusals ?? 0
    }

    /// The user's answer about a paste the leaf's helper refused as unsafe.
    func answerUnsafePaste(_ id: SessionID, allow: Bool) {
        sessions[id]?.link?.answerPaste(allow: allow)
    }

    /// Tells the helper the user has seen a finished, failed or alerted leaf, which clears its ring.
    func acknowledge(_ id: SessionID) {
        guard let session = sessions[id], let link = session.link, session.acknowledged != session.revision else { return }
        switch session.record.agent {
        case .done(seen: false), .error(seen: false), .alerted:
            session.acknowledged = session.revision
            link.send(.ack(Ack(revision: session.revision)))
        default:
            return
        }
    }

    /// New Folder, Move to Folder, Rename Folder, Ungroup and the rest of SPEC 11.2, applied in the order the user
    /// acts. A folder only ever holds sessions this manager knows.
    func changeFolders(_ input: FolderInput) {
        let known: FolderInput
        switch input {
        case .create(let id, let name, let holding):
            known = .create(id, name: name, holding: holding.filter { sessions[$0] != nil })
        case .move(let id, _) where sessions[id] == nil:
            return
        default:
            known = input
        }
        guard folders.apply(known) else { return }
        if case .create(let id, _, _) = known { folders.place(id, in: room) }
        publish()
        scheduleSave()
    }

    /// Sets a frame's name, which the state file keeps with its record (SPEC 11.1). The name is one trimmed line, an empty
    /// one restores the worktree's own, and a name the frame already has changes and saves nothing.
    func renameFrame(_ id: SessionID, to name: String) {
        guard let session = sessions[id] else { return }
        let line = name.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            .joined(separator: " ")
        let next = line.isEmpty ? LaunchPlan.name(worktree: session.record.worktree, home: environment.home) : line
        guard next != session.record.name else { return }
        session.record.name = next
        sessionChanged(id)
        scheduleSave()
    }

    private func canvasChanged() {
        publish()
        observer?.canvasDidChange()
    }

    private func sessionChanged(_ id: SessionID) {
        publish()
        observer?.sessionDidChange(id)
    }

    private func publish() {
        let onCanvas = canvas.onCanvas.count
        // The oldest frame is first, and two made in one millisecond keep the order of their identities.
        let made = canvas.leaves.compactMap { id in sessions[id].map { (id, $0.record.created) } }
            .sorted { ($0.1, $0.0) < ($1.1, $1.0) }.map(\.0)
        let creation = Dictionary(uniqueKeysWithValues: made.enumerated().map { ($0.element, $0.offset + 1) })
        let summaries = canvas.leaves.enumerated().compactMap { index, id -> SessionSummary? in
            guard let record = sessions[id]?.record else { return nil }
            return SessionSummary(
                id: id, number: index + 1, repository: LaunchPlan.name(worktree: record.repository, home: environment.home),
                worktree: record.name, isOnCanvas: index < onCanvas, isActive: index == 0 && onCanvas > 0, mark: mark(for: id),
                folder: folders.folder(holding: id)?.id, creationOrder: creation[id],
                detail: RoomCatalog.spec(record.room)?.detail?(record),
                model: RoomCatalog.spec(record.room)?.model?(record) ?? sessions[id]?.model)
        }
        let waiting = hidden.compactMapValues { FramesList.rollUp($0.leaves.map { mark(for: $0) }) }
        var running: [Room: Int] = [:]
        for session in sessions.values where session.isRunning { running[session.record.room, default: 0] += 1 }
        sessionsModel.publish(summaries, folders: folders.inRoom(room), waiting: waiting, running: running)
    }

    /// The palette's recent use, which the state file keeps (SPEC 17).
    var paletteUse: [String: PaletteUse] { palette }

    func setPaletteUse(_ use: [String: PaletteUse]) {
        guard use != palette else { return }
        palette = use
        scheduleSave()
    }

    func saveNow() {
        pendingSave?.cancel()
        pendingSave = nil
        let state = AppState(
            favorites: favorites, room: room, canvas: canvas.wanted + hiddenWanted + outside.canvas,
            sessions: (canvas.leaves + hiddenLeaves).compactMap { sessions[$0]?.record } + outside.records, folders: folders,
            palette: palette, parked: canvas.parkedFrames + hiddenParked + outside.parked, sidebarHidden: sidebarHidden,
            roomNames: roomNames)
        let store = self.store
        let log = self.log
        saveQueue.async {
            do {
                try store.save(state)
            } catch {
                log.error("state.json was not saved: \(String(describing: error), privacy: .public)")
            }
        }
    }

    /// What quitting does to the sessions: every link closes and nothing is sent, so each helper runs on with its
    /// session (SPEC 3), for the next launch to reconnect.
    func disconnect() {
        for (id, session) in sessions {
            session.link?.close()
            session.link = nil
            session.linkRole = nil
            session.replacedHelper = nil
            if session.mirror != nil {
                session.mirror = nil
                observer?.mirrorDidChange(id)
            }
        }
        focused = nil
    }

    /// Saves and waits for the write, for quitting.
    func flushSave() {
        saveNow()
        waitForSaves()
    }

    func waitForSaves() {
        pendingSave?.cancel()
        pendingSave = nil
        saveQueue.sync {}
    }

    func scheduleSave() {
        pendingSave?.cancel()
        let item = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.saveNow() }
        }
        pendingSave = item
        let delay = environment.saveDelay.components
        let nanoseconds = Int(delay.seconds) * 1_000_000_000 + Int(delay.attoseconds / 1_000_000_000)
        DispatchQueue.main.asyncAfter(deadline: .now() + .nanoseconds(nanoseconds), execute: item)
    }

    private func apply(_ change: CanvasChange) {
        for id in change.left { leftCanvas(id) }
        for id in change.entered { enteredCanvas(id) }
        canvasChanged()
        scheduleSave()
    }

    private func leftCanvas(_ id: SessionID) {
        guard let session = sessions[id] else { return }
        if focused == id {
            sendFocus(false, to: id)
            focused = nil
        }
        if session.mirror != nil {
            session.mirror = nil
            observer?.mirrorDidChange(id)
        }
        if session.isConnected {
            connect(id)
        }
    }

    private func enteredCanvas(_ id: SessionID) {
        guard let session = sessions[id] else { return }
        switch session.status {
        case .live, .connecting: connect(id)
        case .dormant: restart(id)
        case .starting, .exited, .failed: break
        }
    }

    private func spawn(_ id: SessionID, resume: Bool) {
        guard let session = sessions[id], let size = session.wantedSize ?? Self.defaultSize else { return }
        // A room outside the catalog, or one that refuses, fails the frame before any program starts in its place.
        let launch = RoomLaunch(home: environment.home, record: session.record, defaults: .standard)
        guard let room = RoomCatalog.spec(session.record.room) else { return refuse(session, "This frame's room is not in this build.", size) }
        if let reason = room.refusal?(launch) { return refuse(session, reason, size) }
        if case .failed(.refused) = session.status, session.mirror != nil {
            // The notice of a refusal goes, so the helper's screen takes the frame.
            session.mirror = nil
            observer?.mirrorDidChange(id)
        }
        // An exited helper's link can still be open, and its end must not read as the new helper's.
        session.link?.close()
        session.link = nil
        session.linkRole = nil
        session.linkID = 0
        session.status = .starting
        session.spawned = true
        session.restarting = false
        session.attempt += 1
        let attempt = session.attempt
        let spec = Self.launchSpec(
            session.record, size: size, resume: resume, environment: environment, room: room, claudeArguments: session.firstStart)
        session.firstStart = []
        sessionChanged(id)
        let launcher = self.launcher
        io.async { [weak self] in
            let result = launcher.launch(spec) { event in
                DispatchQueue.main.async { MainActor.assumeIsolated { self?.helper(id, attempt, event) } }
            }
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.launched(id, attempt, result) } }
        }
    }

    private func launched(_ id: SessionID, _ attempt: Int, _ result: Result<HelperProcess, SessionFailure>) {
        guard let session = sessions[id], session.attempt == attempt else {
            if case .success(let process) = result { process.terminate() }
            return
        }
        switch result {
        case .success(let process):
            session.process = process
        case .failure(let failure):
            fail(session, failure)
        }
    }

    private func helper(_ id: SessionID, _ attempt: Int, _ event: HelperProcess.Event) {
        guard let session = sessions[id], session.attempt == attempt else { return }
        switch event {
        case .ready:
            guard session.status == .starting else { return }
            session.status = .connecting
            connect(id)
        case .exited(let exit):
            session.process = nil
            session.helperAnswered = false
            switch session.status {
            case .starting, .connecting: fail(session, .helperExited(exit))
            case .live, .dormant, .exited, .failed: break
            }
        }
    }

    private func connect(_ id: SessionID) {
        guard let session = sessions[id] else { return }
        let role: Role = canvas.onCanvas.contains(id) ? .interactive : .events
        // A leaf leaving the canvas still owes its program what was typed into it.
        if session.linkRole == .interactive, role == .events {
            session.link?.retire()
        } else {
            session.link?.close()
        }
        let (link, linkID) = makeLink(id, role: role)
        session.link = link
        session.linkRole = role
        session.linkID = linkID
        session.sentSize = nil
        session.linkHasState = false
        session.cursor = EventCursor()
        let typed = session.typedAhead
        session.typedAhead = []
        if role == .interactive {
            if session.mirror == nil { session.mirror = makeMirror(id) }
            if focused == id { link.send(input: .focus(true)) }
            for item in typed { link.send(input: item) }
        } else {
            if session.mirror != nil {
                session.mirror = nil
                observer?.mirrorDidChange(id)
            }
            if !typed.isEmpty { carry(typed, to: id) }
        }
        link.open(socketPath: socketPath(id))
    }

    private func makeLink(_ id: SessionID, role: Role) -> (link: HelperLink, id: Int) {
        let attach = role == .interactive
            ? Attach(output: true, formats: [.ghosttySnapshot, .vtReplay], ghosttyBuild: Terminal.libraryVersion)
            : Attach(output: false, formats: [])
        nextLinkID += 1
        let linkID = nextLinkID
        let link = HelperLink(
            queue: io, options: HelperLink.Options(role: role, attach: attach, build: environment.build, colors: palette(of: id).terminalColors)
        ) { [weak self] update in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.linkUpdate(update, session: id, link: linkID) } }
        }
        return (link, linkID)
    }

    /// What was typed into a leaf that left the canvas before its helper was up goes over a link of its own, which
    /// closes once it has sent it all, as a leaving leaf's link does.
    private func carry(_ typed: [InputItem], to id: SessionID) {
        let carrier = HelperLink(
            queue: io,
            options: HelperLink.Options(role: .interactive, attach: Attach(output: false, formats: []), build: environment.build)
        ) { _ in }
        for item in typed { carrier.send(input: item) }
        carrier.retire()
        carrier.open(socketPath: socketPath(id))
    }

    /// A session keeps its room's palette for life, shown or not, so its program's color queries never change under it.
    private func palette(of id: SessionID) -> Appearance {
        RoomCatalog.appearance(of: sessions[id]?.record.room ?? room)
    }

    private func makeMirror(_ id: SessionID) -> Mirror {
        let mirror = Mirror(scrollbackBytes: environment.scrollbackBytes, appearance: palette(of: id))
        mirror.onRenderHold = { [weak self] held in self?.observer?.mirror(id, didHoldRendering: held) }
        return mirror
    }

    /// The ID of the link the session currently listens to, which updates from any other link must not touch.
    func linkID(for id: SessionID) -> Int? { sessions[id]?.linkID }

    /// What a link reports, applied on the main thread. Internal so tests can deliver the updates a link has queued.
    func linkUpdate(_ update: HelperLink.Update, session id: SessionID, link linkID: Int) {
        guard let session = sessions[id] else { return }
        if session.replacedHelper?.id == linkID {
            guard case .ended = update else { return }
            session.replacedHelper = nil
            return respawn(session)
        }
        guard session.linkID == linkID else { return }
        switch update {
        case .received(let messages, let payloadBytes):
            let link = session.link
            for message in messages {
                guard session.linkID == linkID, sessions[id] != nil else { break }
                receive(message, session)
            }
            link?.consumed(payloadBytes)
        case .unsafePaste:
            observer?.sessionAsksAboutUnsafePaste(id)
        case .ended(let end):
            session.link = nil
            session.linkRole = nil
            session.linkID = 0
            linkEnded(session, end)
        }
    }

    private func linkEnded(_ session: Session, _ end: LinkEnd) {
        let id = session.record.id
        switch end {
        case .closedByPeer, .failed(.connect), .failed(.foreignPeer): session.helperAnswered = false
        case .failed: break
        }
        switch (end, session.status) {
        case (_, .exited), (_, .failed):
            break
        case (.closedByPeer, _):
            session.status = .exited(nil)
            // Its mark is a dash now and nothing can acknowledge it, so Cmd-J has no reason to visit.
            attention.remove(id)
        case (.failed(.connect), .connecting) where session.restarting:
            return respawn(session)
        case (.failed(.connect), .connecting) where !session.spawned:
            // Its helper is gone though its info file stayed, as a reboot can leave it. The frame keeps its place: on
            // screen it starts again now, and anywhere else when it comes on canvas.
            session.status = .dormant
            if canvas.onCanvas.contains(id) { return respawn(session) }
        case (.failed(let error), _):
            fail(session, .link(error))
            return
        }
        sessionChanged(id)
    }

    private func receive(_ message: Inbound, _ session: Session) {
        let id = session.record.id
        switch message {
        case .hello(let hello):
            guard hello.version == Wire.major else { return fail(session, .link(.framing(.majorMismatch(local: Wire.major, remote: hello.version)))) }
        case .state(let state):
            guard state.session == id else {
                session.helperAnswered = false
                return fail(session, .wrongSession(state.session))
            }
            session.helperAnswered = true
            session.restarting = false
            session.cursor.reset(to: state.stamp)
            session.foreground = state.foreground
            session.title = state.title
            session.helperSize = state.size
            // The State that answers Attach predates any Resize this link already sent, which still stands.
            if session.linkHasState || session.sentSize == nil { session.sentSize = state.size }
            session.linkHasState = true
            session.status = .live
            setAgent(session, state.agent, revision: state.agentRevision, since: state.agentSince)
            pushSize(session)
            readClaude(session)
        case .event(let event):
            guard session.cursor.accept(event.stamp) == .apply else { return }
            apply(event.change, to: session)
        case .snapshot(let piece):
            guard let mirror = session.mirror, let grid = session.helperSize ?? session.wantedSize ?? Self.defaultSize else {
                return
            }
            switch mirror.receive(piece, size: grid) {
            case .replaced:
                session.attachFailures = 0
                resizeMirror(session, restored: true)
                observer?.mirrorDidChange(id)
            case .needsAttach(let fault):
                reattach(session, fault)
            case .none, .updated:
                break
            }
        case .output(let offset, let bytes):
            guard let mirror = session.mirror else { return }
            switch mirror.receive(output: bytes, at: offset) {
            case .updated: observer?.mirrorDidUpdate(id)
            case .needsAttach(let fault): reattach(session, fault)
            case .none, .replaced: break
            }
        case .resync:
            session.mirror?.resync()
        case .unsupported(let unsupported):
            log.error("a helper did not know \(unsupported.type.description, privacy: .public)")
        case .refused(let refused):
            log.error("a helper refused \(refused.type.description, privacy: .public): \(refused.reason.rawValue, privacy: .public)")
        case .inputAck:
            break
        }
    }

    private func apply(_ change: Event.Change, to session: Session) {
        switch change {
        case .agent(let state, let revision, let since):
            setAgent(session, state, revision: revision, since: since)
        case .title(let title):
            session.title = title
            sessionChanged(session.record.id)
        case .foreground(let name):
            let shellReturned = session.foreground != nil && name == nil
            session.foreground = name
            // The shell has the terminal back, so Claude Code is no longer running in the frame and a reboot resumes nothing.
            if shellReturned, session.record.conversation != nil {
                session.record.conversation = nil
                scheduleSave()
            }
            sessionChanged(session.record.id)
            readClaude(session)
        case .workingDirectory, .bell, .notification, .progress:
            break
        }
    }

    private func setAgent(_ session: Session, _ state: AgentState, revision: UInt64, since: Timestamp) {
        let finished = session.record.agent == .working && state != .working
        session.record.agent = state
        session.revision = revision
        attention.update(session.record.id, to: state, since: since)
        if case .exited(let exit) = state { session.status = .exited(exit) }
        sessionChanged(session.record.id)
        if finished {
            onReplyFinished?(session.record.room)
            readClaude(session)
        }
    }

    /// A frame's Claude Code session is looked for when its helper answers, when its foreground program changes and after
    /// each reply, never on a timer, and off the main thread, since a transcript can run to megabytes. The conversation
    /// running is kept on the record for a reboot to resume (SPEC 6.5), unless the shell took the terminal back
    /// meanwhile. A room that chose its frames' model reads no model. A read that finds no Claude session clears the pill,
    /// as when `claude` exits in a shell frame.
    private func readClaude(_ session: Session) {
        let id = session.record.id
        let worktree = session.record.worktree
        let started: UUID? = if case .claude(let claude) = session.record.kind { claude } else { nil }
        let readsModel = RoomCatalog.spec(session.record.room)?.model == nil
        let config = RoomCatalog.configDirectory(of: session.record.room, home: environment.home) ?? environment.home + "/.claude"
        let claudeSessions = claudeSessions
        io.async { [weak self] in
            let running = claudeSessions.conversation(configDirectory: config, frame: id)
            let model = readsModel ? claudeSessions.model(configDirectory: config, running: running, worktree: worktree, session: started) : nil
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, let session = self.sessions[id] else { return }
                    if let running, session.foreground != nil, session.record.conversation != running {
                        session.record.conversation = running
                        self.scheduleSave()
                    }
                    guard readsModel, session.model != model else { return }
                    session.model = model
                    self.sessionChanged(id)
                }
            }
        }
    }

    private func resizeMirror(_ session: Session, restored: Bool = false) {
        guard let mirror = session.mirror, let wanted = session.wantedSize else { return }
        do {
            if restored {
                try mirror.fit(to: wanted)
            } else {
                try mirror.resize(to: wanted)
            }
        } catch {
            log.error("a mirror could not resize: \(String(describing: error), privacy: .public)")
        }
    }

    private func pushSize(_ session: Session) {
        guard session.linkRole == .interactive, session.status == .live, let wanted = session.wantedSize,
              wanted != session.sentSize, let link = session.link
        else { return }
        session.sentSize = wanted
        link.send(.resize(wanted))
    }

    private func reattach(_ session: Session, _ fault: MirrorFault) {
        session.attachFailures += 1
        log.error("reattaching after \(String(describing: fault), privacy: .public)")
        guard session.attachFailures <= 3 else { return fail(session, .mirror(fault)) }
        connect(session.record.id)
    }

    /// What the helper starts a frame from: its kind, worktree and size, its room's environment, and the variables
    /// its room holds past the login shell.
    /// `claudeArguments` go only to a new Claude session; a resume or a shell drops them. A resume runs the conversation
    /// last seen in the frame, in the folder it ran in, while that folder is there, so a shell frame that was running
    /// Claude Code starts it again and becomes a shell when it exits, as a Claude frame does (SPEC 6.5).
    static func launchSpec(
        _ record: SessionRecord, size: TerminalSize, resume: Bool, environment: SessionEnvironment, room: RoomSpec,
        claudeArguments: [String] = [], folderExists: (String) -> Bool = SessionManager.folderExists
    ) -> LaunchSpec {
        var kind = LaunchSpec.Kind.shell
        var claude: UUID?
        var folder = record.worktree
        if case .claude(let conversation) = record.kind {
            kind = .claude
            claude = conversation
        }
        if resume, let running = record.conversation, folderExists(running.folder) {
            kind = .claude
            claude = running.session
            folder = running.folder
        }
        let resume = resume && kind == .claude
        return LaunchSpec(
            session: record.id, kind: kind, worktree: folder, size: size, scrollbackBytes: environment.scrollbackBytes,
            claudeSession: claude, resume: resume,
            environment: LaunchPlan.environment(
                base: environment.processEnvironment, runtime: environment.runtime, locale: environment.locale,
                loginShell: environment.loginShell, room: room.room, home: environment.home, record: record,
                cliFolder: environment.cliFolder),
            held: room.held, claudeArguments: kind == .claude && !resume ? claudeArguments : [])
    }

    nonisolated static func folderExists(_ path: String) -> Bool {
        var folder: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &folder) && folder.boolValue
    }

    /// The frame fails with `reason`, and its screen says it, since no program will.
    private func refuse(_ session: Session, _ reason: String, _ size: TerminalSize) {
        fail(session, .refused(reason))
        let mirror = makeMirror(session.record.id)
        do {
            try mirror.notice("\r\n " + reason.replacingOccurrences(of: "\n", with: "\r\n ") + "\r\n", size: size)
            session.mirror = mirror
        } catch {
            log.error("a refusal could not show: \(String(describing: error), privacy: .public)")
        }
        observer?.mirrorDidChange(session.record.id)
    }

    private func fail(_ session: Session, _ failure: SessionFailure) {
        log.error("a session failed: \(String(describing: failure), privacy: .public)")
        session.link?.close()
        session.link = nil
        session.linkRole = nil
        // Whatever the closed link already queued, in this batch or after it, is no longer heard.
        session.linkID = 0
        session.restarting = false
        session.typedAhead = []
        session.status = .failed(failure)
        sessionChanged(session.record.id)
    }
}
