import AppKit
import PliState

/// The part of a row that answers the pointer and assistive technology. It draws nothing: the row's layers live in
/// the card, so a capture shows them, and this view sits over them to hold a tracking area and an accessibility
/// element. It lets every click through to the list, which routes it by the row's place.
final class SidebarRowView: NSView {
    let id: SidebarRowID
    weak var controller: SidebarController?

    init(id: SidebarRowID, controller: SidebarController?) {
        self.id = id
        self.controller = controller
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.row)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// A row follows the pointer with enter and exit events over its visible part, never with mouse moves, so a row
    /// scrolled out of sight tracks nothing and nothing runs while the pointer rests or moves within a row.
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas { removeTrackingArea(area) }
        guard SidebarController.tracksHover(id) else { return }
        addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self, userInfo: nil))
    }

    override func mouseEntered(with event: NSEvent) {
        if let list = superview as? SidebarListView, list.drawerCovers(event.locationInWindow) { return }
        controller?.pointerEntered(id)
    }

    override func mouseExited(with event: NSEvent) {
        controller?.pointerExited(id)
    }

    override func accessibilityPerformPress() -> Bool {
        controller?.open(id)
        return true
    }

    override func isAccessibilitySelected() -> Bool {
        controller?.focused == id
    }

    override func isAccessibilityDisclosed() -> Bool {
        guard case .folder(let folder) = id else { return false }
        return controller?.host.sessionsModel.folders[id: folder]?.isOpen ?? false
    }

    /// What a screen reader says: the frame's number, name, repository and state, or the folder's name and size.
    func describe(_ row: SidebarRow) {
        switch row.content {
        case .folder(let name, let count, let isOpen, _):
            setAccessibilityLabel("\(name), folder, \(count) \(count == 1 ? "frame" : "frames"), \(isOpen ? "expanded" : "collapsed")")
            setAccessibilitySubrole(.outlineRow)
        case .frame(let summary, _):
            let place = summary.isOnCanvas ? "" : ", off canvas"
            setAccessibilityLabel(summary.spokenName + place)
        }
    }
}

extension SessionSummary {
    /// What a screen reader says for a frame: its number, worktree, repository, model and state. A sidebar row and a
    /// miniature on the canvas say it the same way.
    var spokenName: String {
        (["Frame \(number)", worktree, repository] + [model].compactMap(\.self) + [mark.stateWord]).joined(separator: ", ")
    }
}
