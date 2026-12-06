import AppKit
import PliDesign
import PliState
import QuartzCore

/// The sidebar's list as layers: the "Favorites" label, the favorites, the room switch and the rows, all in one body
/// that scrolls under a clip. It lives in the card's content, counts y down in card coordinates, and draws nothing
/// until told. Nothing in it animates but a state mark's own transition, and nothing in it runs while nothing changes.
final class SidebarLayer: QuietLayer {
    /// Everything that scrolls. Its origin sits at the card's top left, less the scroll.
    let body = QuietLayer()
    private var rows: [SidebarRowID: SidebarRowLayer] = [:]
    private let label = TextLayer()
    private let empty = TextLayer()
    private let switchOutline = QuietLayer()
    /// The fill under the shown room's segment.
    let currentSegment = QuietLayer()
    private let workTitle = TextLayer()
    private let personalTitle = TextLayer()
    /// The hidden room's mark, made when a session there first needs one.
    private(set) var roomMark: MarkLayer?
    private let ring = QuietLayer()
    private let thumb = QuietLayer()

    override init() {
        super.init()
        masksToBounds = true
        addSublayer(body)
        addSublayer(thumb)
        switchOutline.cornerRadius = Metrics.ViewSwitch.radius
        switchOutline.cornerCurve = .continuous
        switchOutline.borderWidth = Metrics.hairline
        currentSegment.cornerRadius = Metrics.ViewSwitch.segmentRadius
        currentSegment.cornerCurve = .continuous
        ring.cornerRadius = Metrics.Sidebar.rowRadius
        ring.cornerCurve = .continuous
        ring.borderWidth = Metrics.Sidebar.focusRing
        thumb.cornerRadius = Metrics.Sidebar.scrollMark / 2
        for layer in [label, empty, switchOutline, currentSegment, workTitle, personalTitle] { body.addSublayer(layer) }
        body.addSublayer(ring)
        ring.isHidden = true
        thumb.isHidden = true
    }

    override init(layer: Any) {
        super.init(layer: layer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    /// The two segments of the room switch, Work then Personal, inside its outline and equal in width: the current one is
    /// 24 pt tall, 3 pt in.
    static func segments(in frame: CGRect) -> (work: CGRect, personal: CGRect) {
        let inset = (frame.height - Metrics.ViewSwitch.segmentHeight) / 2
        let width = (frame.width - 2 * inset) / 2
        let y = frame.minY + inset
        func segment(_ index: CGFloat) -> CGRect {
            CGRect(x: frame.minX + inset + index * width, y: y, width: width, height: Metrics.ViewSwitch.segmentHeight)
        }
        return (segment(0), segment(1))
    }

    static func segment(_ room: Room, in frame: CGRect) -> CGRect {
        let both = segments(in: frame)
        return room == .work ? both.work : both.personal
    }

    func rowLayer(_ id: SidebarRowID) -> SidebarRowLayer? { rows[id] }

    /// `clip` is where the list shows, in card coordinates. `scroll` is how far the body has moved up under it.
    @MainActor
    func update(layout: SidebarLayout, favorites: [SidebarRow], list: [SidebarRow], drawing: SidebarDrawing, clip: CGRect, scroll: CGFloat) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let tokens = drawing.palette.tokens
        let sidebar = Metrics.Sidebar.self
        frame = clip
        body.frame = CGRect(x: 0, y: -clip.minY - scroll, width: clip.width, height: max(clip.height, layout.contentBottom))

        label.isHidden = false
        label.set(
            "Favorites", font: Fonts.label, color: tokens[.textFaint], kern: Fonts.labelKern, scale: drawing.scale)
        label.place(x: layout.label.minX, centerY: layout.label.midY, width: layout.label.width)

        if let line = layout.frames[.favoritesEmpty] {
            empty.isHidden = false
            empty.set("Cmd-D pins a worktree", font: Fonts.name, color: tokens[.textFaint], scale: drawing.scale)
            empty.place(x: sidebar.padding, centerY: line.midY, width: layout.label.width)
        } else {
            empty.isHidden = true
        }

        switchOutline.frame = layout.switchFrame
        switchOutline.borderColor = tokens[.hairline]
        currentSegment.frame = Self.segment(drawing.view, in: layout.switchFrame)
        currentSegment.backgroundColor = tokens[.surfaceRaised]
        for (title, room) in [(workTitle, Room.work), (personalTitle, .personal)] {
            let rect = Self.segment(room, in: layout.switchFrame)
            title.set(
                drawing.roomNames[room] ?? room.name, font: Fonts.name, color: tokens[drawing.view == room ? .text : .textDim],
                alignment: .center, scale: drawing.scale)
            title.isHidden = drawing.renaming == .room(room)
            // A mark at the hidden room's edge takes its room from the title, which centers in what is left.
            let marked = room != drawing.view && drawing.otherRoomMark != nil
            let taken = marked ? Metrics.ViewSwitch.markInset + Metrics.Mark.diameter + Metrics.ViewSwitch.markGap : 0
            title.place(x: rect.minX, centerY: rect.midY, width: rect.width - taken)
        }
        placeRoomMark(drawing.otherRoomMark, in: Self.segment(drawing.view.other, in: layout.switchFrame), drawing: drawing)

        var live = Set<SidebarRowID>()
        for row in favorites + list {
            guard let rect = layout.frames[row.id] else { continue }
            live.insert(row.id)
            let layer = rows[row.id] ?? makeRow(row.id)
            layer.frame = rect
            layer.update(row, size: rect.size, drawing: drawing)
        }
        for (id, layer) in rows where !live.contains(id) {
            layer.removeFromSuperlayer()
            rows[id] = nil
        }

        if drawing.showsFocus, let id = drawing.focused, let rect = layout.frames[id] {
            ring.isHidden = false
            ring.frame = rect
            ring.borderColor = tokens[.text]
        } else {
            ring.isHidden = true
        }

        let range = layout.maxScroll(clipBottom: clip.maxY)
        if range > 0 {
            let track = clip.height - 2 * sidebar.scrollMark
            let length = max(24, track * clip.height / max(clip.height, layout.contentBottom - clip.minY))
            let travel = track - length
            thumb.isHidden = false
            thumb.frame = CGRect(
                x: clip.width - 2 * sidebar.scrollMark, y: sidebar.scrollMark + travel * scroll / range,
                width: sidebar.scrollMark, height: length)
            thumb.backgroundColor = tokens[.hairlineActive]
        } else {
            thumb.isHidden = true
        }
    }

    /// The mark sits where a folder's does, at the hidden room's right edge, so a session there that needs the owner never
    /// hides (SPEC 11.13).
    private func placeRoomMark(_ state: Mark?, in segment: CGRect, drawing: SidebarDrawing) {
        guard let state else {
            roomMark?.isHidden = true
            return
        }
        let layer = roomMark ?? MarkLayer(mark: state)
        if roomMark == nil {
            roomMark = layer
            body.addSublayer(layer)
        }
        layer.appearance = drawing.palette
        layer.setMark(state, animated: true)
        layer.isHidden = false
        layer.position = CGPoint(x: segment.maxX - Metrics.ViewSwitch.markInset - Metrics.Mark.diameter / 2, y: segment.midY)
    }

    private func makeRow(_ id: SidebarRowID) -> SidebarRowLayer {
        let layer = SidebarRowLayer()
        body.insertSublayer(layer, below: ring)
        rows[id] = layer
        return layer
    }
}
