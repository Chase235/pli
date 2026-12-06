import AppKit

/// The gauges' click target. The pointer turns to a hand over it, and nothing runs while it rests.
@MainActor
final class UsageButton: NSView {
    var onActivate: (() -> Void)?
    var onHighlight: ((Bool) -> Void)?
    private(set) var isHovered = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
        setAccessibilityRole(.button)
        setAccessibilityLabel("Usage")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }

    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }

    func setHovered(_ hovered: Bool) {
        guard hovered != isHovered else { return }
        isHovered = hovered
        onHighlight?(hovered)
    }

    override func mouseEntered(with event: NSEvent) { setHovered(true) }
    override func mouseExited(with event: NSEvent) { setHovered(false) }
    override func mouseDown(with event: NSEvent) {}

    override func mouseUp(with event: NSEvent) {
        if bounds.contains(convert(event.locationInWindow, from: nil)) { onActivate?() }
    }

    override func accessibilityPerformPress() -> Bool {
        onActivate?()
        return true
    }
}
