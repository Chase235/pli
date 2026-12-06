import CoreGraphics
import PliTerminal
import QuartzCore

/// The seam between the canvas and the renderer, SPEC 8.1. The canvas places `layer`, which
/// shows the attached terminal's last finished frame. `freeze` holds that image through a
/// transition, and `capture` returns it, or nil before the first frame.
public protocol LeafSurface: AnyObject {
    var layer: CALayer { get }

    /// Every switch to another terminal, such as a fresh mirror after a resync, comes through here.
    func attach(_ terminal: Terminal) throws(RenderError)

    func setSize(points: CGSize, scale: CGFloat) throws(RenderError)
    func freeze()
    func thaw()
    func capture() throws(RenderError) -> CGImage?
}
