import AppKit
import PliDesign
import PliState
import QuartzCore

/// The sidebar's list as layers: the room navigator's header and the rows, all in one body
/// that scrolls under a clip. It lives in the card's content, counts y down in card coordinates, and draws nothing
/// until told. Nothing in it animates but a state mark's own transition, and nothing in it runs while nothing changes.
final class SidebarLayer: QuietLayer {
    /// Everything that scrolls. Its origin sits at the card's top left, less the scroll.
    let body = QuietLayer()
    private var rows: [SidebarRowID: SidebarRowLayer] = [:]
    private let ring = QuietLayer()
    private let thumb = QuietLayer()

    override init() {
        super.init()
        masksToBounds = true
        addSublayer(body)
        addSublayer(thumb)
        ring.cornerRadius = Metrics.Sidebar.rowRadius
        ring.cornerCurve = .continuous
        ring.borderWidth = Metrics.Sidebar.focusRing
        thumb.cornerRadius = Metrics.Sidebar.scrollMark / 2
        body.addSublayer(ring)
        ring.isHidden = true
        thumb.isHidden = true
    }

    override init(layer: Any) {
        super.init(layer: layer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func rowLayer(_ id: SidebarRowID) -> SidebarRowLayer? { rows[id] }

    /// `clip` is where the list shows, in card coordinates. `scroll` is how far the body has moved up under it.
    @MainActor
    func update(
        layout: SidebarLayout, list: [SidebarRow], drawing: SidebarDrawing, clip: CGRect, scroll: CGFloat,
        navigator: RoomNavigator
    ) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let tokens = drawing.palette.tokens
        let sidebar = Metrics.Sidebar.self
        frame = clip
        body.frame = CGRect(x: 0, y: -clip.minY - scroll, width: clip.width, height: max(clip.height, layout.contentBottom))

        navigator.layoutHeader(in: layout.headerFrame, drawing: drawing, into: body)

        var live = Set<SidebarRowID>()
        for row in list {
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

    private func makeRow(_ id: SidebarRowID) -> SidebarRowLayer {
        let layer = SidebarRowLayer()
        body.insertSublayer(layer, below: ring)
        rows[id] = layer
        return layer
    }
}
