import AppKit
import QuartzCore

/// The layer a room's page draws into. It flips its geometry unless its parent already reads top down, as `CardLayer`
/// does for its stack, so canvas points count from the top left and y-down paths stand upright both in a window and in
/// an offscreen capture.
final class PageLayer: CALayer {
    override func layoutSublayers() {
        super.layoutSublayers()
        let flipped = !(superlayer?.contentsAreFlipped() ?? false)
        if isGeometryFlipped != flipped { isGeometryFlipped = flipped }
    }
}

/// A line, figure or control of a page for VoiceOver, which a press activates. One placed `in` a view finds its screen
/// frame from the view each time it is asked, so it stays right as the window moves.
final class PageElement: NSAccessibilityElement {
    private let activate: () -> Bool
    private weak var view: NSView?
    private let rect: CGRect

    init(in view: NSView? = nil, rect: CGRect = .zero, activate: @escaping () -> Bool = { false }) {
        self.activate = activate
        self.view = view
        self.rect = rect
        super.init()
    }

    override func accessibilityFrame() -> NSRect {
        guard let view else { return super.accessibilityFrame() }
        let inWindow = view.convert(rect, to: nil)
        return view.window?.convertToScreen(inWindow) ?? inWindow
    }

    override func accessibilityPerformPress() -> Bool { activate() }
}
