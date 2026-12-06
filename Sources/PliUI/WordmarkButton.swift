import AppKit
import PliDesign

/// The plate as a button (SPEC 11.5): a transparent view over the whole plate under the wordmark, with the
/// pointing-hand cursor, a hover and pli's own focus ring. It takes the plate's drawn shape, so the two bottom corners
/// the card's curve cuts away are not the button. A click opens settings. A click never takes focus, as in
/// the list, so typing after it still reaches the frame that holds the keys.
@MainActor
final class WordmarkButton: NSView {
    var onActivate: (() -> Void)?
    var onHighlight: ((Bool) -> Void)?
    var returnFocus: (() -> Void)?
    var allowsFocus = false
    private(set) var isHovered = false
    private(set) var hasFocus = false
    private var pressedInside = false

    /// The plate's drawn shape in this view's coordinates. Without one the whole rectangle is the button.
    var shape: CGPath? {
        didSet { window?.invalidateCursorRects(for: self) }
    }

    /// The sidebar's palette. The ring takes the plate's `text`, the opposite palette's, so it reads on the plate.
    var palette: Appearance = .graphite {
        didSet { ring.borderColor = palette.opposite.tokens[.text] }
    }

    /// The focus ring, inside the plate where the card's corners leave it room, in the shape of a list row's.
    let ring = QuietLayer()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        ring.cornerRadius = Metrics.Sidebar.rowRadius
        ring.cornerCurve = .continuous
        ring.borderColor = palette.opposite.tokens[.text]
        layer?.addSublayer(ring)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeInKeyWindow, .inVisibleRect], owner: self))
        setAccessibilityRole(.button)
        setAccessibilityLabel("Settings")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { allowsFocus }
    override var focusRingType: NSFocusRingType {
        get { .none }
        set {}
    }

    override func becomeFirstResponder() -> Bool {
        guard allowsFocus else { return false }
        hasFocus = true
        showFocus()
        return true
    }

    override func resignFirstResponder() -> Bool {
        allowsFocus = false
        hasFocus = false
        showFocus()
        return true
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        ring.frame = CGRect(origin: .zero, size: newSize).insetBy(dx: Metrics.Sidebar.rowInset, dy: Metrics.Sidebar.rowInset)
    }

    private func showFocus() {
        ring.borderWidth = hasFocus ? Metrics.Sidebar.focusRing : 0
        onHighlight?(isHovered || hasFocus)
    }

    private func covers(_ point: CGPoint) -> Bool {
        bounds.contains(point) && (shape?.contains(point) ?? true)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        isHidden || !covers(convert(point, from: superview)) ? nil : self
    }

    /// The shape as full-width bands, one point tall down the corners where the curve narrows, so the pointing hand
    /// stops at the curve. Each band takes the width the shape has along its lower edge.
    var cursorRects: [CGRect] {
        guard let shape else { return [bounds] }
        var rects: [CGRect] = []
        var top = bounds.height
        while top > 0 {
            let band = min(1, top)
            let edge = top - 0.001
            var inset: CGFloat = 0
            while inset < bounds.midX, !shape.contains(CGPoint(x: inset, y: edge)) { inset += 0.25 }
            if inset == 0 { break }
            rects.append(CGRect(x: inset, y: top - band, width: bounds.width - 2 * inset, height: band))
            top -= band
        }
        if top > 0 { rects.append(CGRect(x: 0, y: 0, width: bounds.width, height: top)) }
        return rects
    }

    override func resetCursorRects() {
        for rect in cursorRects { addCursorRect(rect, cursor: .pointingHand) }
    }

    private func track(_ event: NSEvent) {
        let inside = covers(convert(event.locationInWindow, from: nil))
        guard inside != isHovered else { return }
        isHovered = inside
        onHighlight?(inside || hasFocus)
    }

    override func mouseEntered(with event: NSEvent) { track(event) }

    override func mouseMoved(with event: NSEvent) { track(event) }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        onHighlight?(hasFocus)
    }

    override func mouseDown(with event: NSEvent) { pressedInside = true }

    override func mouseUp(with event: NSEvent) {
        let inside = covers(convert(event.locationInWindow, from: nil))
        defer { pressedInside = false }
        if pressedInside, inside { onActivate?() }
    }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 36, 76, 49: onActivate?()
        case 53, 48: returnFocus?()
        default: super.keyDown(with: event)
        }
    }

    override func accessibilityPerformPress() -> Bool {
        onActivate?()
        return true
    }
}
