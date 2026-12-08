import AppKit
import PliDesign
import PliState

/// The room switch (SPEC 11.13): one equal segment per room, the shown room's filled, each hidden room's most urgent
/// mark at its segment's right edge. The plate opens Settings.
@MainActor
final class SwitchNavigator: RoomNavigator {
    private weak var sidebar: SidebarView?
    private let outline = QuietLayer()
    /// The fill under the shown room's segment.
    let currentSegment = QuietLayer()
    private var titles: [Room: TextLayer] = [:]
    /// Each hidden room's mark, made when a session there first needs one.
    private(set) var roomMarks: [Room: MarkLayer] = [:]
    private weak var host: CALayer?

    init() {
        outline.cornerRadius = Metrics.ViewSwitch.radius
        outline.cornerCurve = .continuous
        outline.borderWidth = Metrics.hairline
        currentSegment.cornerRadius = Metrics.ViewSwitch.segmentRadius
        currentSegment.cornerCurve = .continuous
    }

    func attach(to sidebar: SidebarView) { self.sidebar = sidebar }

    func detach() {
        for layer in [outline, currentSegment] + Array(titles.values) + Array(roomMarks.values) as [CALayer] {
            layer.removeFromSuperlayer()
        }
        titles = [:]
        roomMarks = [:]
        host = nil
        sidebar = nil
    }

    func plateActivated() { sidebar?.commands?.perform(.settings) }

    func dismiss() {}

    func renameFrame(for room: Room, in frame: CGRect) -> CGRect? { Self.segment(room, in: frame) }

    func headerHeight(width: CGFloat) -> CGFloat { Metrics.ViewSwitch.height }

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
        guard frame.contains(point) else { return nil }
        let segments = Self.segments(in: frame, count: RoomCatalog.rooms.count)
        let index = segments.lastIndex { point.x >= $0.minX } ?? 0
        return RoomCatalog.rooms[index].room
    }

    func layoutHeader(in frame: CGRect, drawing: SidebarDrawing, into layer: CALayer) {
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
