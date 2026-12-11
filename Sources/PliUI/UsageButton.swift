import AppKit

/// The gauges' click target. The pointer turns to a hand over it, and nothing runs while it rests. Off, in a room
/// whose dials open no card, it takes no hand, no hover and no click.
@MainActor
final class UsageButton: NSView {
    var onActivate: (() -> Void)?
    var onHighlight: ((Bool) -> Void)?
    private(set) var isHovered = false
    var isEnabled = true {
        didSet {
            guard isEnabled != oldValue else { return }
            if !isEnabled { setHovered(false) }
            setAccessibilityEnabled(isEnabled)
            window?.invalidateCursorRects(for: self)
        }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
        setAccessibilityRole(.button)
        setAccessibilityLabel("Usage")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }

    override func resetCursorRects() {
        if isEnabled { addCursorRect(bounds, cursor: .pointingHand) }
    }

    func setHovered(_ hovered: Bool) {
        guard hovered != isHovered, !hovered || isEnabled else { return }
        isHovered = hovered
        onHighlight?(hovered)
    }

    override func mouseEntered(with event: NSEvent) { setHovered(true) }
    override func mouseExited(with event: NSEvent) { setHovered(false) }
    override func mouseDown(with event: NSEvent) {}

    override func mouseUp(with event: NSEvent) {
        if isEnabled, bounds.contains(convert(event.locationInWindow, from: nil)) { onActivate?() }
    }

    override func accessibilityPerformPress() -> Bool {
        guard isEnabled else { return false }
        onActivate?()
        return true
    }
}
