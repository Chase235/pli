import AppKit
import PliState

/// How the sidebar shows rooms (SPEC 11.13): what sits between the favorites and the list, what a click there chooses,
/// and what the plate under the wordmark does. The sidebar draws the rest.
@MainActor
protocol RoomNavigator: AnyObject {
    /// The header's height in a card `width` across.
    func headerHeight(width: CGFloat) -> CGFloat
    /// Draws the header into `layer`, the list's scrolling body, inside `frame`.
    func layoutHeader(in frame: CGRect, drawing: SidebarDrawing, into layer: CALayer)
    /// The room a click at `point`, in the body's coordinates, chooses, or nil.
    func room(at point: CGPoint, in frame: CGRect) -> Room?
    /// A click that ends at `point`, in the body's coordinates, inside the header. The sidebar asks this before it asks
    /// for the room under the point, and returns whether the navigator took the click.
    func headerClick(at point: CGPoint, in frame: CGRect) -> Bool
    /// Where a room's name editor sits, in the body's coordinates, or nil when this navigator does not rename rooms,
    /// which turns Rename Room off.
    func renameFrame(for room: Room, in frame: CGRect) -> CGRect?
    func plateActivated()
    /// Something took the sidebar's attention: it hid, or Settings or the command palette opened. Whatever the
    /// navigator has open closes.
    func dismiss()
    func attach(to sidebar: SidebarView)
    /// Another navigator takes this one's place: it removes what it drew.
    func detach()
}

extension RoomNavigator {
    /// A header that only chooses rooms leaves its clicks to ``room(at:in:)``.
    func headerClick(at point: CGPoint, in frame: CGRect) -> Bool { false }
}
