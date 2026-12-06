import AppKit
import CoreGraphics
import PliDesign
import PliProtocol
import PliState

/// What a row in the sidebar stands for. Each is the identity a row keeps across updates, so a mark that changes
/// state changes in place and a collapsed folder keeps its place.
enum SidebarRowID: Hashable, Sendable {
    case favorite(String)
    case favoritesEmpty
    case folder(FolderID)
    case frame(SessionID)
}

/// One row of the sidebar's list or favorites, with everything it draws.
struct SidebarRow: Hashable, Sendable {
    enum Content: Hashable, Sendable {
        case favorite(label: String)
        /// A collapsed folder carries the mark of its most urgent frame, and an open one none.
        case folder(name: String, count: Int, isOpen: Bool, mark: Mark?)
        case frame(SessionSummary, indented: Bool)
    }

    var id: SidebarRowID
    var content: Content
}

extension Mark {
    /// SPEC 11.1's second line names the state as a word.
    var stateWord: String {
        switch self {
        case .filledDot: "working"
        case .ring: "needs you"
        case .smallDimDot: "idle"
        case .dash: "exited"
        }
    }

    /// Lower is more urgent, in SPEC 11.2's order: needs you, working, idle, exited.
    fileprivate var urgency: Int {
        switch self {
        case .ring: 0
        case .filledDot: 1
        case .smallDimDot: 2
        case .dash: 3
        }
    }
}

/// The Frames view's rows, in SPEC 11.2's order.
enum FramesList {
    /// Folders first, in the order made, each followed by its members in the order they were added when it is open,
    /// then the loose frames in the order they were made. Nothing about a frame's number or its being active moves
    /// its row. A member no session knows is not counted.
    static func rows(sessions: [SessionSummary], folders: Folders) -> [SidebarRow] {
        let byID = Dictionary(sessions.map { ($0.id, $0) }) { first, _ in first }
        var held = Set<SessionID>()
        var rows: [SidebarRow] = []
        for folder in folders {
            let members = folder.members.compactMap { byID[$0] }
            held.formUnion(members.map(\.id))
            let mark = folder.isOpen ? nil : rollUp(members.map(\.mark))
            rows.append(SidebarRow(
                id: .folder(folder.id),
                content: .folder(name: folder.name, count: members.count, isOpen: folder.isOpen, mark: mark)))
            guard folder.isOpen else { continue }
            for member in members {
                rows.append(SidebarRow(id: .frame(member.id), content: .frame(member, indented: true)))
            }
        }
        for session in sessions.sorted(by: { $0.creationOrder < $1.creationOrder }) where !held.contains(session.id) {
            rows.append(SidebarRow(id: .frame(session.id), content: .frame(session, indented: false)))
        }
        return rows
    }

    /// The most urgent state among a folder's frames, so a waiting session never hides inside a collapsed folder.
    static func rollUp(_ marks: [Mark]) -> Mark? {
        marks.min { $0.urgency < $1.urgency }
    }
}

/// Where every part of the sidebar sits, in card coordinates counted down from the card's top with nothing scrolled
/// (SPEC 11 and 15.3). Pure geometry, so a test can hold it to the reference render.
struct SidebarLayout {
    let width: CGFloat
    /// The "Favorites" label's line.
    let label: CGRect
    let switchFrame: CGRect
    /// Where the list's first row starts.
    let listTop: CGFloat
    /// The top of the scrolling part: the card's padding.
    let clipTop = Metrics.Sidebar.padding
    let frames: [SidebarRowID: CGRect]
    /// Every row a key can reach, top to bottom: the favorites, then the list.
    let order: [SidebarRowID]
    let contentBottom: CGFloat

    init(width: CGFloat, favorites: [SidebarRow], list: [SidebarRow]) {
        let sidebar = Metrics.Sidebar.self
        self.width = width
        let inner = max(0, width - 2 * sidebar.padding)
        let row = { (y: CGFloat, height: CGFloat) in
            CGRect(x: sidebar.rowInset, y: y, width: max(0, width - 2 * sidebar.rowInset), height: height)
        }
        label = CGRect(x: sidebar.padding, y: sidebar.padding, width: inner, height: sidebar.labelRow)
        var frames: [SidebarRowID: CGRect] = [:]
        var order: [SidebarRowID] = []
        var y = label.maxY + sidebar.labelGap
        for favorite in favorites {
            frames[favorite.id] = row(y, sidebar.favoritePitch)
            order.append(favorite.id)
            y += sidebar.favoritePitch
        }
        if favorites.isEmpty {
            frames[.favoritesEmpty] = row(y, sidebar.favoritePitch)
            y += sidebar.favoritePitch
        }
        y += sidebar.sectionGap
        switchFrame = CGRect(x: sidebar.padding, y: y, width: inner, height: Metrics.ViewSwitch.height)
        y = switchFrame.maxY + sidebar.listGap
        listTop = y
        var bottom = y
        var previous: SidebarRow.Content?
        for item in list {
            y += Self.gap(before: item.content, after: previous)
            let height = Self.height(of: item.content)
            frames[item.id] = row(y, height)
            order.append(item.id)
            bottom = y + height
            y += Self.pitch(of: item.content)
            previous = item.content
        }
        self.frames = frames
        self.order = order
        contentBottom = bottom
    }

    private static func height(of content: SidebarRow.Content) -> CGFloat {
        switch content {
        case .folder: Metrics.Sidebar.folderRow
        case .frame: Metrics.Sidebar.leafRow
        case .favorite: Metrics.Sidebar.worktreeRow
        }
    }

    /// From a row's top to the next row's top, before any gap between groups.
    private static func pitch(of content: SidebarRow.Content) -> CGFloat {
        switch content {
        case .folder: Metrics.Sidebar.folderRow + Metrics.Sidebar.folderTail
        case .frame: Metrics.Sidebar.leafRowPitch
        case .favorite: Metrics.Sidebar.worktreeRow
        }
    }

    private static func gap(before content: SidebarRow.Content, after previous: SidebarRow.Content?) -> CGFloat {
        guard let previous else { return 0 }
        switch (content, previous) {
        case (.folder, _): return Metrics.Sidebar.groupGap
        case (.frame(_, let indented), .folder), (.frame(_, let indented), .frame(_, indented: true)):
            // A member follows its folder at once, and the first loose frame sits a section below the folders.
            return indented ? 0 : Metrics.Sidebar.sectionGap
        default: return 0
        }
    }

    /// How far the list may scroll when the clip ends at `clipBottom`.
    func maxScroll(clipBottom: CGFloat) -> CGFloat {
        max(0, contentBottom - clipBottom)
    }
}

/// The switch's segments are the two rooms (SPEC 11.13).
typealias SidebarChoice = Room
