import AppKit
import PliDesign
import PliState

/// The room switch (SPEC 11.13): one equal segment per room, the shown room's filled, each hidden room's most urgent
/// mark at its segment's right edge. The plate opens Settings. A room that holds no frames draws its header from
/// `headers` under the switch, where a room of frames starts its list.
@MainActor
final class SwitchNavigator: RoomNavigator {
    let headers: RoomHeaders
    private weak var sidebar: SidebarView?
    private let outline = QuietLayer()
    /// The fill under the shown room's segment.
    let currentSegment = QuietLayer()
    private var titles: [Room: TextLayer] = [:]
    /// Each hidden room's mark, made when a session there first needs one.
    private(set) var roomMarks: [Room: MarkLayer] = [:]
    private weak var host: CALayer?

    init(headers: RoomHeaders = RoomHeaders()) {
        self.headers = headers
        outline.cornerRadius = Metrics.ViewSwitch.radius
        outline.cornerCurve = .continuous
        outline.borderWidth = Metrics.hairline
        currentSegment.cornerRadius = Metrics.ViewSwitch.segmentRadius
        currentSegment.cornerCurve = .continuous
    }

    func attach(to sidebar: SidebarView) {
        self.sidebar = sidebar
        headers.onChange = { [weak sidebar] in sidebar?.controller?.reload() }
    }

    func detach() {
        for layer in [outline, currentSegment] + Array(titles.values) + Array(roomMarks.values) as [CALayer] {
            layer.removeFromSuperlayer()
        }
        titles = [:]
        roomMarks = [:]
        headers.detach(except: nil)
        headers.onChange = {}
        host = nil
        sidebar = nil
    }

    func plateActivated() { sidebar?.commands?.perform(.settings) }

    func dismiss() {}

    func renameFrame(for room: Room, in frame: CGRect) -> CGRect? { Self.segment(room, in: Self.switchFrame(in: frame)) }

    private var shownHeader: (any RoomContentHeader)? {
        guard let room = sidebar?.controller?.host.room else { return nil }
        return headers[RoomCatalog.content(of: room)]
    }

    func headerHeight(width: CGFloat) -> CGFloat {
        guard let header = shownHeader else { return Metrics.ViewSwitch.height }
        return Metrics.ViewSwitch.height + Metrics.Sidebar.listGap + header.height(width: width)
    }

    /// The switch at the header's top.
    nonisolated static func switchFrame(in frame: CGRect) -> CGRect {
        CGRect(x: frame.minX, y: frame.minY, width: frame.width, height: min(frame.height, Metrics.ViewSwitch.height))
    }

    /// A room's own header, a list gap under the switch.
    nonisolated static func contentFrame(in frame: CGRect) -> CGRect {
        let top = frame.minY + Metrics.ViewSwitch.height + Metrics.Sidebar.listGap
        return CGRect(x: frame.minX, y: top, width: frame.width, height: max(0, frame.maxY - top))
    }

    func headerClick(at point: CGPoint, in frame: CGRect) -> Bool {
        guard let header = shownHeader else { return false }
        return header.click(at: point, in: Self.contentFrame(in: frame))
    }

    /// The segments, one per room in the catalog's order, inside the outline and equal in width: the current one is
    /// 24 pt tall, 3 pt in.
    static func segments(in frame: CGRect, count: Int) -> [CGRect] {
        let inset = (frame.height - Metrics.ViewSwitch.segmentHeight) / 2
        let width = (frame.width - 2 * inset) / CGFloat(max(count, 1))
        let y = frame.minY + inset
        return (0..<count).map { index in
            CGRect(x: frame.minX + inset + CGFloat(index) * width, y: y, width: width, height: Metrics.ViewSwitch.segmentHeight)
        }
    }

    static func segment(_ room: Room, in frame: CGRect) -> CGRect {
        let rooms = RoomCatalog.rooms.map(\.room)
        return segments(in: frame, count: rooms.count)[rooms.firstIndex(of: room) ?? 0]
    }

    func room(at point: CGPoint, in frame: CGRect) -> Room? {
        let frame = Self.switchFrame(in: frame)
        guard frame.contains(point) else { return nil }
        let segments = Self.segments(in: frame, count: RoomCatalog.rooms.count)
        let index = segments.lastIndex { point.x >= $0.minX } ?? 0
        return RoomCatalog.rooms[index].room
    }

    func layoutHeader(in header: CGRect, drawing: SidebarDrawing, into layer: CALayer) {
        let frame = Self.switchFrame(in: header)
        var drawing = drawing
        drawing.waiting.merge(headers.waiting) { FramesList.rollUp([$0, $1]) ?? $0 }
        _ = headers.layout(
            RoomCatalog.content(of: drawing.view), in: Self.contentFrame(in: header), drawing: drawing, into: layer, sidebar: sidebar)
        if host !== layer {
            host = layer
            for sublayer in [outline, currentSegment] { layer.addSublayer(sublayer) }
        }
        let tokens = drawing.palette.tokens
        outline.frame = frame
        outline.borderColor = tokens[.hairline]
        currentSegment.frame = Self.segment(drawing.view, in: frame)
        currentSegment.backgroundColor = tokens[.surfaceRaised]
        let segments = Self.segments(in: frame, count: RoomCatalog.rooms.count)
        for (spec, rect) in zip(RoomCatalog.rooms, segments) {
            let room = spec.room
            let title = titles[room] ?? makeTitle(room, in: layer)
            title.set(
                drawing.roomNames[room] ?? RoomCatalog.name(of: room), font: Fonts.name, color: tokens[drawing.view == room ? .text : .textDim],
                alignment: .center, scale: drawing.scale)
            title.isHidden = drawing.renaming == .room(room)
            // A mark at a hidden room's edge takes its room from the title, which centers in what is left.
            let marked = room != drawing.view && drawing.waiting[room] != nil
            let taken = marked ? Metrics.ViewSwitch.markInset + Metrics.Mark.diameter + Metrics.ViewSwitch.markGap : 0
            title.place(x: rect.minX, centerY: rect.midY, width: rect.width - taken)
            placeMark(room == drawing.view ? nil : drawing.waiting[room], for: room, in: rect, drawing: drawing, layer: layer)
        }
    }

    private func makeTitle(_ room: Room, in layer: CALayer) -> TextLayer {
        let title = TextLayer()
        layer.insertSublayer(title, above: currentSegment)
        titles[room] = title
        return title
    }

    /// The mark sits where a folder's does, at the hidden room's right edge, so a session there that needs the owner never
    /// hides (SPEC 11.13).
    private func placeMark(_ state: Mark?, for room: Room, in segment: CGRect, drawing: SidebarDrawing, layer: CALayer) {
        guard let state else {
            roomMarks[room]?.isHidden = true
            return
        }
        let mark = roomMarks[room] ?? MarkLayer(mark: state)
        if roomMarks[room] == nil {
            roomMarks[room] = mark
            layer.addSublayer(mark)
        }
        mark.appearance = drawing.palette
        mark.setMark(state, animated: true)
        mark.isHidden = false
        mark.position = CGPoint(x: segment.maxX - Metrics.ViewSwitch.markInset - Metrics.Mark.diameter / 2, y: segment.midY)
    }
}
