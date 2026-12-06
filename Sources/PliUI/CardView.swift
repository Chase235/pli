import AppKit
import PliDesign

/// A view whose layer is a ``CardLayer``, so the card follows the view's frame and every subview draws above it. It
/// is flipped, so the card lays out top down, and it lets clicks through to the views around it.
@MainActor
public final class CardView: NSView {
    public let card = CardLayer()

    public override init(frame: NSRect) {
        super.init(frame: frame)
        layer = card
        wantsLayer = true
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { nil }

    public override var isFlipped: Bool { true }
    public override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
