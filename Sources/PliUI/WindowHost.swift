import AppKit

/// The window's content: the canvas, and above it whatever floats over the canvas, so a frame that opens while an
/// overlay shows never lands on top of it.
@MainActor
final class WindowHost: NSView {
    let canvas: NSView

    init(canvas: NSView) {
        self.canvas = canvas
        super.init(frame: .zero)
        wantsLayer = true
        canvas.frame = bounds
        canvas.autoresizingMask = [.width, .height]
        addSubview(canvas)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }

    /// Puts an overlay above the canvas, filling the host.
    func addOverlay(_ overlay: NSView) {
        overlay.frame = bounds
        addSubview(overlay, positioned: .above, relativeTo: nil)
    }
}
