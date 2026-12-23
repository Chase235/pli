import AppKit

/// The drawer as AppKit sees it. It covers the part of the panel above the plate, takes the scroll, the clicks and the
/// pointer there for the content, and gives VoiceOver the content's elements while the drawer is open. Points it is
/// handed are in sidebar coordinates.
final class SidebarDrawerView: NSView {
    var content: SidebarDrawerContent?
    var pull: SidebarDrawerPull?
    /// The panel's top left corner in sidebar coordinates, where the content's own coordinates start.
    var contentOrigin: CGPoint = .zero
    /// The pointer came over the drawer, so no row under it may keep the hover.
    var onEnter: () -> Void = {}
    private var pressed = false
    private var tracking: NSTrackingArea?

    override var isFlipped: Bool { true }

    func scroll(delta: CGFloat, phase: ScrollPhase) {
        guard let content, let pull else { return }
        if !pull.fromDrawer(delta, phase: phase, rowsAtTop: content.rowsAtTop) { content.scrollRows(by: delta) }
    }

    func click(at point: CGPoint) {
        content?.click(at: inContent(point))
    }

    func hover(at point: CGPoint?) {
        content?.hover(at: point.map(inContent))
    }

    private func inContent(_ point: CGPoint) -> CGPoint {
        CGPoint(x: point.x - contentOrigin.x, y: point.y - contentOrigin.y)
    }

    private func inSidebar(_ event: NSEvent) -> CGPoint {
        let local = convert(event.locationInWindow, from: nil)
        return CGPoint(x: local.x + frame.minX, y: local.y + frame.minY)
    }

    override func scrollWheel(with event: NSEvent) {
        let reading = ScrollPhase.reading(event)
        scroll(delta: reading.delta, phase: reading.phase)
    }

    override func mouseDown(with event: NSEvent) {
        pressed = true
    }

    override func mouseUp(with event: NSEvent) {
        defer { pressed = false }
        guard pressed, bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
        click(at: inSidebar(event))
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(
            rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeInKeyWindow, .inVisibleRect], owner: self)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) {
        onEnter()
        hover(at: inSidebar(event))
    }
    override func mouseMoved(with event: NSEvent) { hover(at: inSidebar(event)) }
    override func mouseExited(with event: NSEvent) { hover(at: nil) }

    override func isAccessibilityElement() -> Bool { false }

    override func accessibilityChildren() -> [Any]? {
        guard let content, pull?.isOpen == true else { return [] }
        let rect = window.map { $0.convertToScreen(convert(bounds, to: nil)) } ?? frame
        return content.accessibilityElements(parent: self, frame: rect)
    }
}
