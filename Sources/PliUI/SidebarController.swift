import AppKit
import PliDesign
import PliProtocol
import PliState

/// A key the list answers (SPEC 11.3). J and K are Down and Up, Return opens, P pins, Delete starts a removal, and
/// Esc returns to the active frame.
enum SidebarKey: Hashable {
    case up, down, left, right, open, pin, remove, escape
}

/// What a point on the sidebar can hit.
enum SidebarTarget: Hashable {
    case row(SidebarRowID)
    case segment(SidebarChoice)
}

/// Where a dragged row can land.
enum SidebarDrop: Hashable {
    case folder(FolderID)
    /// Out of every folder: the loose frames.
    case loose
}

/// What the inline editor is naming: a folder, or a frame whose name sits on its row's first line.
enum SidebarRename: Hashable {
    case folder(FolderID)
    case frame(SessionID)
    /// A room's name, on its segment of the switch, which is no row.
    case room(Room)

    var row: SidebarRowID? {
        switch self {
        case .folder(let id): .folder(id)
        case .frame(let id): .frame(id)
        case .room: nil
        }
    }
}

/// Everything the sidebar does, apart from drawing it: the rows from the model, the focus and the selection, the lift
/// of a folder's frames, collapsing and dragging, and the folder commands (SPEC 11). The view draws what it holds and
/// forwards the pointer and the keys.
@MainActor
final class SidebarController {
    let host: any SidebarHost
    weak var lifts: (any LiftCoordinator)?

    var palette: Appearance = .graphite { didSet { if palette != oldValue { changed() } } }
    var scale: CGFloat = 2 { didSet { if scale != oldValue { changed() } } }
    private(set) var width: CGFloat = 0
    /// Where the list shows, in card coordinates.
    private(set) var clip: CGRect = .zero

    private(set) var favoriteRows: [SidebarRow] = []
    private(set) var listRows: [SidebarRow] = []
    private(set) var layout = SidebarLayout(width: 0, favorites: [], list: [])
    private(set) var scroll: CGFloat = 0
    private(set) var focused: SidebarRowID?
    private(set) var selection: Set<SidebarRowID> = []
    /// The folder under the pointer, which lifts its frames (SPEC 11.2).
    private(set) var hovered: FolderID?
    /// The row under the pointer, whatever it is, which takes the hover band (SPEC 11).
    private(set) var hoveredRow: SidebarRowID?
    private(set) var dropTarget: SidebarDrop?
    private(set) var renaming: SidebarRename?
    private(set) var dragged: Set<SidebarRowID> = []
    private(set) var dragOffset: CGFloat = 0
    private var anchor: SidebarRowID?
    private var dragStart: CGPoint?
    private var pressedRow: SidebarRowID?
    private var lifting: (folder: FolderID, source: LiftSource)?
    private var observation: Observation?

    /// Whether the list holds keyboard focus, which shows the ring and lifts a focused folder's frames.
    var hasKeyboardFocus = false {
        didSet {
            guard hasKeyboardFocus != oldValue else { return }
            if hasKeyboardFocus { focusChanged() } else if lifting?.source == .keyboard { settleLift() }
            changed()
        }
    }

    /// Called after every change the view must draw.
    var onChange: (() -> Void)?
    /// Returns focus to the active frame, as Esc does.
    var returnFocus: (() -> Void)?
    /// What the open field holds now, which only the list can read.
    var editedText: (() -> String?)?
    /// Delete on a row. Closing a frame belongs to the app, which guards work that could be lost.
    var onRemove: ((SidebarRowID) -> Void)?
    /// Asks where a frame should go, for Move to Folder. A test stands in for the menu.
    var chooseFolder: (_ choices: [Folder], _ done: @escaping (FolderID?) -> Void) -> Void = { _, done in done(nil) }

    init(host: any SidebarHost, lifts: (any LiftCoordinator)? = nil) {
        self.host = host
        self.lifts = lifts
        shownRoom = host.room
        observation = host.sessionsModel.observe { [weak self] _ in self?.reload() }
        reload()
    }

    /// The room on screen, which the switch shows as its current segment.
    var choice: SidebarChoice { host.room }
    /// The room the rows were last read for. A switch from anywhere, the switch itself, Cmd-J or a frame's number, puts
    /// away what the list held for the other room's frames.
    private var shownRoom: Room
    private var model: SessionsModel { host.sessionsModel }

    var drawing: SidebarDrawing {
        let names = Dictionary(uniqueKeysWithValues: Room.allCases.map { ($0, host.roomName($0)) })
        return SidebarDrawing(
            palette: palette, view: choice, focused: focused, showsFocus: hasKeyboardFocus, selection: selection, hovered: hovered, hoveredRow: hoveredRow,
            dropTarget: { if case .folder(let id)? = dropTarget { id } else { nil } }(), dragged: dragged, dragOffset: dragOffset,
            renaming: renaming, scale: scale, otherRoomMark: model.otherRoom,
            roomNames: names)
    }

    // MARK: Rows

    /// Sets the card's width and where the list shows, then lays the rows out again.
    func resize(width: CGFloat, clip: CGRect) {
        guard width != self.width || clip != self.clip else { return }
        self.width = width
        self.clip = clip
        reload()
    }

    func reload() {
        if host.room != shownRoom {
            shownRoom = host.room
            scroll = 0
            focused = nil
            selection = []
            anchor = nil
            renaming = nil
            settleLift()
            hovered = nil
            hoveredRow = nil
        }
        favoriteRows = host.favorites.map { favorite in
            SidebarRow(id: .favorite(favorite.worktree), content: .favorite(label: Self.label(of: favorite)))
        }
        listRows = FramesList.rows(sessions: model.sessions, folders: model.folders)
        layout = SidebarLayout(width: width, favorites: favoriteRows, list: listRows)
        let present = Set(layout.order)
        if let focused, !present.contains(focused) { self.focused = nil }
        selection.formIntersection(present)
        if let hovered, !present.contains(.folder(hovered)) {
            self.hovered = nil
            if lifting?.source == .pointer { settleLift() }
        }
        if let hoveredRow, !present.contains(hoveredRow) { self.hoveredRow = nil }
        if let row = renaming?.row, !present.contains(row) { renaming = nil }
        if let anchor, !present.contains(anchor) { self.anchor = nil }
        scroll = min(max(0, scroll), maxScroll)
        refreshLift()
        changed()
    }

    /// "atlas / fix-totals": the repository and the worktree's folder, and "main" for the repository's own worktree.
    static func label(of favorite: Favorite) -> String {
        let repository = URL(fileURLWithPath: favorite.repository).lastPathComponent
        let isMain = trimmed(favorite.worktree) == trimmed(favorite.repository)
        return "\(repository) / \(isMain ? "main" : URL(fileURLWithPath: favorite.worktree).lastPathComponent)"
    }

    /// A path without its trailing slashes, so two spellings of one worktree compare equal.
    static func trimmed(_ path: String) -> String {
        var path = path
        while path.count > 1, path.hasSuffix("/") { path.removeLast() }
        return path
    }

    func row(_ id: SidebarRowID) -> SidebarRow? {
        favoriteRows.first { $0.id == id } ?? listRows.first { $0.id == id }
    }

    func rect(of id: SidebarRowID) -> CGRect? { layout.frames[id] }

    private func changed() { onChange?() }

    // MARK: Room switch

    func setChoice(_ next: SidebarChoice) {
        guard next != choice else { return }
        host.setRoom(next)
        reload()
    }

    /// Cmd-Shift-L.
    func toggleChoice() {
        setChoice(choice.other)
    }

    // MARK: Scrolling

    var maxScroll: CGFloat { layout.maxScroll(clipBottom: clip.maxY) }

    func scroll(by delta: CGFloat) {
        scrollTo(scroll + delta)
    }

    func scrollTo(_ offset: CGFloat) {
        let next = min(max(0, offset), maxScroll)
        guard next != scroll else { return }
        scroll = next
        changed()
    }

    private func scrollToVisible(_ id: SidebarRowID) {
        guard let rect = layout.frames[id] else { return }
        // The ends of the list show what lies beyond them: the header above the first row, and the foot below the last.
        if id == layout.order.first { return scrollTo(0) }
        if id == layout.order.last { return scrollTo(maxScroll) }
        if rect.minY - scroll < clip.minY {
            scrollTo(rect.minY - clip.minY)
        } else if rect.maxY - scroll > clip.maxY {
            scrollTo(rect.maxY - clip.maxY)
        }
    }

    // MARK: Hit testing

    /// What lies at `point`, in card coordinates, or nothing when the point is outside the list.
    func target(at point: CGPoint) -> SidebarTarget? {
        guard clip.contains(point) else { return nil }
        let document = CGPoint(x: point.x, y: point.y + scroll)
        if layout.switchFrame.contains(document) {
            return .segment(document.x < SidebarLayer.segments(in: layout.switchFrame).personal.minX ? .work : .personal)
        }
        for id in layout.order where layout.frames[id]?.contains(document) == true { return .row(id) }
        return nil
    }

    // MARK: Focus

    func focus(_ id: SidebarRowID?) {
        guard id != focused else { return }
        focused = id
        if let id { scrollToVisible(id) }
        focusChanged()
        changed()
    }

    /// Keyboard focus on a folder row lifts its frames with no wait, as a hover does after its dwell.
    private func focusChanged() {
        guard hasKeyboardFocus, case .folder(let id)? = focused else {
            if lifting?.source == .keyboard { settleLift() }
            return
        }
        lift(id, from: .keyboard)
    }

    func moveFocus(by step: Int) {
        let order = layout.order
        guard !order.isEmpty else { return }
        guard let focused, let index = order.firstIndex(of: focused) else {
            return focus(step > 0 ? order.first : order.last)
        }
        focus(order[min(max(0, index + step), order.count - 1)])
    }

    /// Cmd-L: the list takes keys, on the first row when none holds focus.
    func prepareToFocus() {
        if focused == nil { focus(layout.order.first) }
    }

    // MARK: Keys

    @discardableResult
    func handle(_ key: SidebarKey) -> Bool {
        if renaming != nil {
            guard key == .escape else { return false }
            cancelRename()
            return true
        }
        switch key {
        case .up: moveFocus(by: -1)
        case .down: moveFocus(by: 1)
        case .left:
            guard case .folder(let id)? = focused else { return false }
            host.changeFolders(.collapse(id))
        case .right:
            guard case .folder(let id)? = focused else { return false }
            host.changeFolders(.expand(id))
        case .open:
            guard let focused else { return false }
            open(focused)
        case .pin:
            guard let focused else { return false }
            togglePin(of: focused)
        case .remove:
            guard let focused else { return false }
            onRemove?(focused)
        case .escape:
            returnFocus?()
        }
        return true
    }

    // MARK: Opening

    /// Return, or a click, on a row.
    func open(_ id: SidebarRowID) {
        switch id {
        case .folder(let folder):
            toggle(folder)
        case .frame(let session):
            host.activate(session)
        case .favorite(let path):
            guard let favorite = host.favorites.first(where: { $0.worktree == path }) else { return }
            open(SessionPlace(worktree: favorite.worktree, repository: favorite.repository))
        case .favoritesEmpty:
            break
        }
    }

    /// An existing frame of the shown room in the worktree takes focus, the lowest number first, and a worktree with none
    /// starts one there (SPEC 11.13).
    func open(_ place: SessionPlace) {
        let path = Self.trimmed(place.worktree)
        let held = model.sessions.first { session in
            host.place(of: session.id).map { Self.trimmed($0.worktree) == path } ?? false
        }
        if let held {
            host.activate(held.id)
        } else {
            host.openFrame(at: place)
        }
    }

    func toggle(_ folder: FolderID) {
        guard let current = model.folders[id: folder] else { return }
        host.changeFolders(current.isOpen ? .collapse(folder) : .expand(folder))
    }

    // MARK: Clicks and selection

    /// A press that ends without a drag. A plain click opens the row and clears the selection. With Command it joins
    /// or leaves the selection, and with Shift it extends the selection from the last row chosen.
    func click(_ target: SidebarTarget, command: Bool = false, shift: Bool = false, clicks: Int = 1) {
        defer {
            // The first click of the pair has already made the frame active, so renaming it brings it forward too.
            if clicks == 2, !command, !shift, case .row(.frame(let session)) = target { beginRename(frame: session) }
            if clicks == 2, !command, !shift, case .segment(let room) = target { beginRename(room: room) }
        }
        switch target {
        case .segment(let next):
            setChoice(next)
        case .row(let id):
            focus(id)
            guard case .frame = id else {
                selection = []
                return open(id)
            }
            if command {
                if !selection.insert(id).inserted { selection.remove(id) }
                anchor = id
                changed()
            } else if shift, let anchor, let from = layout.order.firstIndex(of: anchor), let to = layout.order.firstIndex(of: id) {
                selection = Set(layout.order[min(from, to)...max(from, to)].filter { if case .frame = $0 { true } else { false } })
                changed()
            } else {
                selection = []
                anchor = id
                open(id)
                changed()
            }
        }
    }

    // MARK: Lift

    /// Whether a row answers the pointer with a band: every row a click does something with.
    static func tracksHover(_ id: SidebarRowID) -> Bool {
        switch id {
        case .favoritesEmpty: false
        case .favorite, .folder, .frame: true
        }
    }

    func pointerEntered(_ folder: FolderID) {
        pointerEntered(.folder(folder))
    }

    func pointerExited(_ folder: FolderID) {
        pointerExited(.folder(folder))
    }

    /// The pointer came into a row. One row holds the hover at a time, so an enter that beats the exit from the row
    /// before it takes the hover and leaves that exit nothing to do. A folder row also lifts its frames.
    func pointerEntered(_ id: SidebarRowID) {
        guard Self.tracksHover(id), hoveredRow != id else { return }
        hoveredRow = id
        if case .folder(let folder) = id {
            hovered = folder
            lift(folder, from: .pointer)
        } else if hovered != nil {
            hovered = nil
            if lifting?.source == .pointer { settleLift() }
        }
        changed()
    }

    func pointerExited(_ id: SidebarRowID) {
        guard hoveredRow == id else { return }
        hoveredRow = nil
        if case .folder = id {
            hovered = nil
            if lifting?.source == .pointer { settleLift() }
        }
        changed()
    }

    /// The window stopped being key, so no pointer is tracked and a lift could miss its exit.
    func windowResignedKey() {
        clearHover()
    }

    /// The pointer can no longer be followed over the list, as when the window stops being key or the sidebar leaves the
    /// window, so nothing stays hovered or lifted waiting for an exit that will not come.
    func clearHover() {
        let wasHovered = hoveredRow != nil || hovered != nil
        hovered = nil
        hoveredRow = nil
        if lifting != nil { settleLift() }
        if wasHovered { changed() }
    }

    private func members(of folder: FolderID) -> Set<SessionID> {
        Set(model.sessions.filter { $0.folder == folder }.map(\.id))
    }

    private func lift(_ folder: FolderID, from source: LiftSource) {
        lifting = (folder, source)
        lifts?.lift(members(of: folder), from: source)
    }

    private func settleLift() {
        guard lifting != nil || !(lifts?.liftedSessions.isEmpty ?? true) else { return }
        lifting = nil
        lifts?.settle()
    }

    /// A folder that gained or lost frames while lifted lifts the frames it holds now.
    private func refreshLift() {
        guard let lifting else { return }
        guard model.folders[id: lifting.folder] != nil else { return settleLift() }
        let held = members(of: lifting.folder)
        if held != lifts?.liftedSessions { lifts?.lift(held, from: lifting.source) }
    }

    // MARK: Favorites

    /// Pins the row's worktree, or unpins it when it is pinned already.
    func togglePin(of id: SidebarRowID) {
        guard let place = place(of: id) else { return }
        togglePin(place)
    }

    func togglePin(_ place: SessionPlace) {
        var favorites = host.favorites
        if let index = favorites.firstIndex(where: { Self.trimmed($0.worktree) == Self.trimmed(place.worktree) }) {
            favorites.remove(at: index)
        } else {
            favorites.append(Favorite(worktree: place.worktree, repository: place.repository))
        }
        host.setFavorites(favorites)
        reload()
    }

    func isPinned(_ place: SessionPlace) -> Bool {
        host.favorites.contains { Self.trimmed($0.worktree) == Self.trimmed(place.worktree) }
    }

    /// The worktree a row stands for.
    func place(of id: SidebarRowID) -> SessionPlace? {
        switch id {
        case .frame(let session):
            host.place(of: session)
        case .favorite(let path):
            host.favorites.first { $0.worktree == path }.map { SessionPlace(worktree: $0.worktree, repository: $0.repository) }
        case .folder, .favoritesEmpty:
            nil
        }
    }

    // MARK: Folders

    /// New Folder: it holds the selected frames, or the active frame, takes a name that is free, and opens for
    /// renaming. Nothing happens when there is no frame to hold.
    @discardableResult
    func newFolder() -> FolderID? {
        var holding = layout.order.compactMap { id -> SessionID? in
            if case .frame(let session) = id, selection.contains(id) { session } else { nil }
        }
        if holding.isEmpty, let active = model.active { holding = [active.id] }
        guard !holding.isEmpty else { return nil }
        let id = FolderID()
        host.changeFolders(.create(id, name: freeName(), holding: holding))
        selection = []
        focus(.folder(id))
        beginRename(id)
        return id
    }

    private func freeName() -> String {
        let taken = Set(model.folders.map(\.name))
        guard taken.contains("New Folder") else { return "New Folder" }
        var number = 2
        while taken.contains("New Folder \(number)") { number += 1 }
        return "New Folder \(number)"
    }

    /// The frames a folder command acts on: the selection, else the focused row.
    private var subjects: [SessionID] {
        let chosen = layout.order.compactMap { id -> SessionID? in
            if case .frame(let session) = id, selection.contains(id) { session } else { nil }
        }
        if !chosen.isEmpty { return chosen }
        if case .frame(let session)? = focused { return [session] }
        return []
    }

    /// The folder a folder command acts on: the focused folder row, else the folder of the focused frame, else the one
    /// under the pointer.
    var subjectFolder: FolderID? {
        switch focused {
        case .folder(let id)?: return id
        case .frame(let session)?: return model[session]?.folder ?? hovered
        default: return hovered
        }
    }

    /// Whether New Folder has a frame to hold: the selection, or the active frame.
    var canMakeFolder: Bool { !subjects.isEmpty || model.active != nil }

    /// The worktree Cmd-D pins: the focused row's while the list holds keys, else the active frame's.
    var pinSubject: SessionPlace? {
        if hasKeyboardFocus, let focused, let place = place(of: focused) { return place }
        return model.active.flatMap { host.place(of: $0.id) }
    }

    /// The frame Rename Frame acts on: the focused row's while the list holds the keys, else the active frame.
    var subjectFrame: SessionID? {
        if hasKeyboardFocus, let focused {
            switch focused {
            case .frame(let session): return session
            default: break
            }
        }
        return model.active?.id
    }

    var canRenameFrame: Bool { subjectFrame != nil }

    func renameFrame() {
        guard canRenameFrame, let session = subjectFrame else { return }
        beginRename(frame: session)
    }

    var canMoveToFolder: Bool { !subjects.isEmpty && !model.folders.isEmpty }

    /// Move to Folder: asks where, and moves the subjects there.
    func moveToFolder() {
        let frames = subjects
        guard !frames.isEmpty, !model.folders.isEmpty else { return }
        chooseFolder(Array(model.folders)) { [weak self] chosen in
            guard let self, let chosen else { return }
            self.move(frames, to: chosen)
        }
    }

    func move(_ sessions: [SessionID], to folder: FolderID) {
        for session in sessions { host.changeFolders(.move(session, to: folder)) }
        selection = []
        changed()
    }

    func ungroup(_ folder: FolderID) {
        if hovered == folder { pointerExited(folder) }
        host.changeFolders(.ungroup(folder))
    }

    func beginRename(_ folder: FolderID) {
        guard model.folders[id: folder] != nil else { return }
        begin(.folder(folder))
    }

    /// Opens the editor over a frame's name. It starts only with the sidebar showing.
    func beginRename(frame session: SessionID) {
        guard model[session] != nil, !host.sidebarHidden else { return }
        begin(.frame(session))
    }

    var canRenameRoom: Bool { !host.sidebarHidden }

    /// Rename Room in the palette names the room on screen.
    func renameRoom() { beginRename(room: host.room) }

    /// A room's name fits its half of the switch at the sidebar's narrowest.
    static let roomNameLimit = 20

    /// The room's name, on its segment. The first click of a double-click has switched to it already.
    func beginRename(room: Room) {
        guard !host.sidebarHidden else { return }
        begin(.room(room))
    }

    private func begin(_ next: SidebarRename) {
        commitOpenRename()
        renaming = next
        if let row = next.row { focus(row) }
        changed()
    }

    /// The name the editor starts with.
    var renamingText: String? {
        switch renaming {
        case .folder(let id)?: model.folders[id: id]?.name
        case .frame(let id)?: model[id]?.worktree
        case .room(let room)?: host.roomName(room)
        case nil: nil
        }
    }

    func commitRename(_ text: String) {
        guard let current = renaming else { return }
        renaming = nil
        switch current {
        case .folder(let folder):
            let name = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !name.isEmpty, name != model.folders[id: folder]?.name {
                host.changeFolders(.rename(folder, to: name))
            }
        case .frame(let session):
            let name = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                .joined(separator: " ")
            if name.isEmpty || name != model[session]?.worktree { host.renameFrame(session, to: name) }
        case .room(let room):
            let name = String(text.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces)
                .prefix(Self.roomNameLimit)).trimmingCharacters(in: .whitespaces)
            if name != host.roomName(room) { host.renameRoom(room, to: name) }
        }
        changed()
    }

    /// Writes the open edit with what the field holds, as a click away does. With no field to read it drops the edit.
    func commitOpenRename() {
        guard renaming != nil else { return }
        if let text = editedText?() { commitRename(text) } else { cancelRename() }
    }

    func cancelRename() {
        guard renaming != nil else { return }
        renaming = nil
        changed()
    }

    // MARK: Dragging

    /// A press on a frame row that may become a drag.
    func pressed(_ target: SidebarTarget, at point: CGPoint) {
        guard case .row(let id) = target, case .frame = id else {
            dragStart = nil
            pressedRow = nil
            return
        }
        dragStart = point
        pressedRow = id
        dragged = []
    }

    /// The pointer moved with the button down. Past the threshold the row follows it, and a folder row under it
    /// takes the drop. Returns whether a drag is running.
    @discardableResult
    func dragged(to point: CGPoint) -> Bool {
        guard let start = dragStart, let id = pressedRow else { return false }
        if dragged.isEmpty {
            guard abs(point.y - start.y) > Metrics.Sidebar.dragThreshold || abs(point.x - start.x) > Metrics.Sidebar.dragThreshold else {
                return false
            }
            dragged = selection.contains(id) ? selection : [id]
        }
        dragOffset = point.y - start.y
        dropTarget = drop(at: point, dragging: dragged)
        changed()
        return true
    }

    /// Ends a press. A drag lands on its target, and a press with no drag is a click. Returns whether it was a drag.
    @discardableResult
    func released(at point: CGPoint) -> Bool {
        defer {
            dragStart = nil
            pressedRow = nil
            dragged = []
            dragOffset = 0
            dropTarget = nil
            changed()
        }
        guard !dragged.isEmpty else { return false }
        let moving = layout.order.compactMap { id -> SessionID? in
            if case .frame(let session) = id, dragged.contains(id) { session } else { nil }
        }
        switch dropTarget {
        case .folder(let folder)?:
            move(moving, to: folder)
        case .loose?:
            for session in moving { host.changeFolders(.remove(session)) }
        case nil:
            break
        }
        return true
    }

    /// What a dragged row would land on at `point`: a folder row, a member of a folder, or the loose frames.
    func drop(at point: CGPoint, dragging: Set<SidebarRowID>) -> SidebarDrop? {
        guard clip.contains(point) else { return nil }
        let document = CGPoint(x: point.x, y: point.y + scroll)
        guard document.y >= layout.listTop else { return nil }
        for row in listRows {
            guard let rect = layout.frames[row.id], rect.minY - 1 <= document.y, document.y < rect.maxY + 1 else { continue }
            switch row.content {
            case .folder:
                if case .folder(let id) = row.id { return .folder(id) }
            case .frame(let summary, _):
                if let folder = summary.folder { return .folder(folder) }
                return .loose
            default:
                return nil
            }
        }
        return .loose
    }

    // MARK: Context menu

    /// What the context menu offers for a row, as titles and what each does.
    func menu(for id: SidebarRowID) -> [(title: String, action: () -> Void)] {
        var items: [(String, () -> Void)] = []
        if let place = place(of: id) {
            items.append((isPinned(place) ? "Unpin Worktree" : "Pin Worktree", { [weak self] in self?.togglePin(place) }))
        }
        switch id {
        case .frame(let session):
            items.append(("Rename Frame", { [weak self] in
                self?.focus(id)
                self?.beginRename(frame: session)
            }))
            if !model.folders.isEmpty {
                items.append(("Move to Folder", { [weak self] in
                    self?.focus(id)
                    self?.selection = []
                    self?.moveToFolder()
                }))
            }
            if model[session]?.folder != nil {
                items.append(("Remove from Folder", { [weak self] in self?.host.changeFolders(.remove(session)) }))
            }
        case .folder(let folder):
            items.append(("Rename Folder", { [weak self] in self?.beginRename(folder) }))
            items.append(("Ungroup", { [weak self] in self?.ungroup(folder) }))
        default:
            break
        }
        return items
    }
}
