import AppKit
import PliDesign
import PliLayout
import PliProtocol
import PliState
import PliTerminal

enum MousePhase {
    case down, dragged, up, moved, scrolled
}

/// What a leaf hands to the canvas. Every call comes on the main thread.
@MainActor
protocol LeafViewDelegate: AnyObject {
    func leafView(_ view: LeafView, didPress key: KeyEvent)
    func leafView(_ view: LeafView, didCommit text: String)
    func leafView(_ view: LeafView, mouse event: NSEvent, phase: MousePhase)
    func leafViewCopy(_ view: LeafView)
    func leafViewPaste(_ view: LeafView)
    func leafViewSendsAlt(_ view: LeafView, modifiers: KeyModifiers) -> Bool
    /// The cursor cell in the leaf's coordinates, for placing an input method's candidates.
    func leafViewCursorRect(_ view: LeafView) -> NSRect
    /// A miniature was pressed through assistive technology, which makes its frame active as a click does.
    func leafViewActivate(_ view: LeafView)
}

/// One on-canvas leaf. It takes keys through the text input system, so dead keys and input methods compose,
/// and hands raw keys, committed text and mouse events to its delegate.
///
/// The leaf is a card with a label strip and the terminal's host layer inside it (``LeafCard``). Its backing layer carries
/// the lift's 2 pt rise on `sublayerTransform`, and the card is a subview, so the rise moves the whole card, shadows
/// and all. The view has no background of its own and no subview but the card.
final class LeafView: NSView, @preconcurrency NSTextInputClient {
    let session: SessionID
    weak var delegate: (any LeafViewDelegate)?
    let cardView = CardView(frame: .zero)
    /// Built once the view has its backing layer, which is the root the rise moves.
    private(set) lazy var card = LeafCard(root: layer ?? CALayer(), card: cardView.card)
    private(set) var grid = CGRect.zero
    private var composed: String?
    private var interpreting = false
    private var marked = NSAttributedString()

    /// The label strip: the frame's number, its name and its state mark.
    var strip: LabelStrip { card.strip }
    /// Where the terminal's layer goes.
    var surface: CALayer { card.surface }

    var isActiveLeaf: Bool {
        get { card.isActive }
        set { card.isActive = newValue }
    }

    /// The palette it draws in. NSView's own `appearance` is AppKit's.
    var palette: Appearance {
        get { card.appearance }
        set {
            card.appearance = newValue
            setupPanel?.palette = newValue
        }
    }

    /// The install panel over a Setup frame whose `claude` is missing (SPEC 11.15), and nil for every other frame.
    private(set) var setupPanel: SetupPanelView?

    /// False while the panel covers the frame: its keys, text and pastes go nowhere but the panel.
    var acceptsTyping: Bool { setupPanel == nil }

    func showSetupPanel(open: @escaping (URL) -> Void) {
        guard setupPanel == nil else { return }
        let panel = SetupPanelView(appearance: palette, open: open)
        addSubview(panel)
        panel.host(in: card.card.content)
        setupPanel = panel
        placeSetupPanel()
    }

    func hideSetupPanel() {
        setupPanel?.layers.removeFromSuperlayer()
        setupPanel?.removeFromSuperview()
        setupPanel = nil
    }

    /// The panel covers the grid, and its block centers on the whole card as Figma C draws it.
    private func placeSetupPanel() {
        guard let setupPanel else { return }
        setupPanel.place(grid, lift: (grid.minY - (bounds.height - grid.maxY)) / 2, scale: card.scale)
    }

    var isLifted: Bool { card.isLifted }

    /// What a screen reader says for a miniature, or nil for a frame that shows its text. A miniature's name is not
    /// always on screen and its image is not text, so it speaks for itself as the sidebar's row does; for a text frame
    /// the terminal is the content.
    var miniatureLabel: String?

    override func isAccessibilityElement() -> Bool { miniatureLabel != nil }
    override func accessibilityRole() -> NSAccessibility.Role? { miniatureLabel == nil ? super.accessibilityRole() : .button }
    override func accessibilityLabel() -> String? { miniatureLabel ?? super.accessibilityLabel() }

    override func accessibilityPerformPress() -> Bool {
        guard miniatureLabel != nil else { return false }
        delegate?.leafViewActivate(self)
        return true
    }

    init(session: SessionID) {
        self.session = session
        super.init(frame: .zero)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        addSubview(cardView)
        _ = card
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeInKeyWindow, .inVisibleRect], owner: self))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        if let scale = window?.backingScaleFactor { card.scale = scale }
        placeSetupPanel()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let scale = window?.backingScaleFactor { card.scale = scale }
    }

    /// The layer geometry of everything in this leaf now, for a move to carry its layers from.
    func beginMove() -> GeometrySnapshot {
        GeometrySnapshot(layer ?? card.root)
    }

    /// Carries every layer from the snapshot's geometry to where it now is on the relayout spring. The card lays its
    /// parts out first, so each part's final place is settled before the springs start.
    func endMove(_ snapshot: GeometrySnapshot, spring: Spring) {
        cardView.card.layoutIfNeeded()
        snapshot.animateChanges(spring: spring)
    }

    /// Places the strip and the grid from the layout, both in the canvas's coordinates.
    func place(_ leaf: LeafLayout) {
        frame = leaf.frame
        cardView.frame = bounds
        let strip = leaf.labelStrip.offsetBy(dx: -leaf.frame.minX, dy: -leaf.frame.minY)
        grid = leaf.grid.offsetBy(dx: -leaf.frame.minX, dy: -leaf.frame.minY)
        card.place(strip: strip, grid: grid)
        placeSetupPanel()
    }

    /// A lift rises and settles with the card's springs, or all at once when motion is reduced. A lifted frame stacks
    /// above the others at once, and drops back once its settling motion ends (SPEC 15.4).
    func setLifted(_ lifted: Bool, animated: Bool) {
        guard lifted != card.isLifted else { return }
        CATransaction.begin()
        if lifted {
            layer?.zPosition = 1
        } else {
            CATransaction.setCompletionBlock { [weak self] in
                MainActor.assumeIsolated {
                    if let self, !self.card.isLifted { self.layer?.zPosition = 0 }
                }
            }
        }
        card.setLifted(lifted, animated: animated)
        CATransaction.commit()
    }

    override func keyDown(with event: NSEvent) {
        if let setupPanel { return setupPanel.keyDown(with: event) }
        guard let delegate else { return }
        if delegate.leafViewSendsAlt(self, modifiers: KeyTranslation.modifiers(event.modifierFlags)) {
            delegate.leafView(self, didPress: KeyTranslation.keyEvent(event, text: KeyTranslation.altText(event)))
            return
        }
        let wasComposing = hasMarkedText()
        composed = nil
        interpreting = true
        interpretKeyEvents([event])
        interpreting = false
        if hasMarkedText() { return }
        if let text = composed {
            composed = nil
            if wasComposing {
                delegate.leafView(self, didCommit: text)
            } else {
                delegate.leafView(self, didPress: KeyTranslation.keyEvent(event, text: text))
            }
            return
        }
        if wasComposing { return }
        delegate.leafView(self, didPress: KeyTranslation.keyEvent(event, text: nil))
    }

    override func keyUp(with event: NSEvent) {
        guard acceptsTyping else { return }
        delegate?.leafView(self, didPress: KeyTranslation.keyEvent(event, text: ""))
    }

    override func flagsChanged(with event: NSEvent) {
        guard acceptsTyping else { return }
        delegate?.leafView(self, didPress: KeyTranslation.modifierEvent(event))
    }

    // Control chords belong to the program, and AppKit would otherwise take some, such as Control-Tab.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard window?.firstResponder === self, flags.contains(.control), !flags.contains(.command) else {
            return super.performKeyEquivalent(with: event)
        }
        keyDown(with: event)
        return true
    }

    override func mouseDown(with event: NSEvent) { delegate?.leafView(self, mouse: event, phase: .down) }
    override func mouseDragged(with event: NSEvent) { delegate?.leafView(self, mouse: event, phase: .dragged) }
    override func mouseUp(with event: NSEvent) { delegate?.leafView(self, mouse: event, phase: .up) }
    override func rightMouseDown(with event: NSEvent) { delegate?.leafView(self, mouse: event, phase: .down) }
    override func rightMouseDragged(with event: NSEvent) { delegate?.leafView(self, mouse: event, phase: .dragged) }
    override func rightMouseUp(with event: NSEvent) { delegate?.leafView(self, mouse: event, phase: .up) }
    override func otherMouseDown(with event: NSEvent) { delegate?.leafView(self, mouse: event, phase: .down) }
    override func otherMouseDragged(with event: NSEvent) { delegate?.leafView(self, mouse: event, phase: .dragged) }
    override func otherMouseUp(with event: NSEvent) { delegate?.leafView(self, mouse: event, phase: .up) }
    override func mouseMoved(with event: NSEvent) { delegate?.leafView(self, mouse: event, phase: .moved) }
    override func scrollWheel(with event: NSEvent) { delegate?.leafView(self, mouse: event, phase: .scrolled) }

    @objc func copy(_ sender: Any?) { delegate?.leafViewCopy(self) }
    @objc func paste(_ sender: Any?) {
        if acceptsTyping { delegate?.leafViewPaste(self) }
    }

    func insertText(_ string: Any, replacementRange: NSRange) {
        let text = (string as? NSAttributedString)?.string ?? (string as? String) ?? ""
        marked = NSAttributedString()
        if interpreting {
            let control = text.unicodeScalars.contains { $0.value < 0x20 || $0.value == 0x7F }
            if !control { composed = (composed ?? "") + text }
            return
        }
        if !text.isEmpty, acceptsTyping { delegate?.leafView(self, didCommit: text) }
    }

    override func doCommand(by selector: Selector) {}

    func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        marked = (string as? NSAttributedString) ?? NSAttributedString(string: (string as? String) ?? "")
    }

    func unmarkText() { marked = NSAttributedString() }
    func hasMarkedText() -> Bool { marked.length > 0 }
    func selectedRange() -> NSRange { NSRange(location: NSNotFound, length: 0) }

    func markedRange() -> NSRange {
        hasMarkedText() ? NSRange(location: 0, length: marked.length) : NSRange(location: NSNotFound, length: 0)
    }

    func attributedSubstring(forProposedRange range: NSRange, actualRange: NSRangePointer?) -> NSAttributedString? { nil }
    func validAttributesForMarkedText() -> [NSAttributedString.Key] { [] }
    func characterIndex(for point: NSPoint) -> Int { NSNotFound }

    func firstRect(forCharacterRange range: NSRange, actualRange: NSRangePointer?) -> NSRect {
        let local = delegate?.leafViewCursorRect(self) ?? grid
        guard let window else { return .zero }
        return window.convertToScreen(convert(local, to: nil))
    }
}
