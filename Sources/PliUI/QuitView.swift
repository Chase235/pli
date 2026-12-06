import AppKit
import PliDesign

/// The quit card as a view: the pointer, the keys and the accessibility tree, over a card whose content is
/// ``QuitLayer``. The decision is ``QuitConfirmation``'s, and this only reports which button was chosen.
@MainActor
final class QuitPanelView: NSView, ScrimPanel {
    let cardView = CardView(frame: .zero)
    let layers = QuitLayer()
    private let geometry = QuitGeometry()
    private(set) var focused = QuitControl.quit
    private(set) var showsFocus = false
    private var pressed: QuitControl?
    private var elements: [PressElement] = []
    var onQuit: (() -> Void)?
    var onCancel: (() -> Void)?

    var palette: Appearance = .graphite {
        didSet {
            guard palette != oldValue else { return }
            cardView.card.appearance = palette
            refresh()
        }
    }

    override init(frame: NSRect) {
        super.init(frame: CGRect(origin: .zero, size: geometry.size))
        wantsLayer = true
        cardView.card.setLevel(.overlay)
        cardView.frame = bounds
        addSubview(cardView)
        cardView.card.content.addSublayer(layers)
        setAccessibilityRole(.group)
        setAccessibilityLabel(QuitConfirmText.title)
        setAccessibilityHelp(QuitConfirmText.line)
        setAccessibilityModal(true)
        refresh()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override var focusRingType: NSFocusRingType {
        get { .none }
        set {}
    }

    override func becomeFirstResponder() -> Bool {
        showsFocus = true
        refresh()
        return true
    }

    override func resignFirstResponder() -> Bool {
        showsFocus = false
        refresh()
        return true
    }

    var drawing: QuitDrawing {
        QuitDrawing(
            palette: palette, focused: focused, showsFocus: showsFocus,
            scale: window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2)
    }

    /// Draws what the card holds now.
    func refresh() {
        layers.update(drawing)
        syncAccessibility()
    }

    /// Choosing a button reports it and nothing else: whether pli quits is the decision's.
    func choose(_ control: QuitControl) {
        focused = control
        switch control {
        case .cancel: onCancel?()
        case .quit: onQuit?()
        }
    }

    // MARK: Pointer

    override func mouseDown(with event: NSEvent) {
        pressed = geometry.control(at: convert(event.locationInWindow, from: nil))
    }

    override func mouseUp(with event: NSEvent) {
        let target = pressed
        pressed = nil
        if let target, target == geometry.control(at: convert(event.locationInWindow, from: nil)) { choose(target) }
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .arrow)
    }

    // MARK: Keys

    /// Escape cancels, Return and Enter quit as the default button does, Space chooses the focused button, and Tab and
    /// the arrow keys move between the two.
    override func keyDown(with event: NSEvent) {
        let blocked: NSEvent.ModifierFlags = [.command, .control, .option]
        guard event.modifierFlags.isDisjoint(with: blocked) else { return super.keyDown(with: event) }
        switch event.keyCode {
        case 53: onCancel?()
        case 36, 76: onQuit?()
        case 49: choose(focused)
        case 48: move(to: focused == .quit ? .cancel : .quit)
        case 123, 126: move(to: .cancel)
        case 124, 125: move(to: .quit)
        default: super.keyDown(with: event)
        }
    }

    override func cancelOperation(_ sender: Any?) { onCancel?() }

    private func move(to control: QuitControl) {
        focused = control
        refresh()
    }

    // MARK: Accessibility

    private func syncAccessibility() {
        func button(_ title: String, _ control: QuitControl) -> PressElement {
            let item = PressElement()
            item.onPress = { [weak self] in self?.choose(control) }
            item.setAccessibilityParent(self)
            item.setAccessibilityRole(.button)
            item.setAccessibilityLabel(title)
            let rect = geometry.rect(of: control)
            item.setAccessibilityFrameInParentSpace(CGRect(x: rect.minX, y: bounds.height - rect.maxY, width: rect.width, height: rect.height))
            return item
        }
        elements = [button(QuitConfirmText.cancel, .cancel), button(QuitConfirmText.quit, .quit)]
    }

    override func accessibilityChildren() -> [Any]? { elements }
}

/// The scrim over the window with the quit card in it.
@MainActor
final class QuitOverlay: ScrimOverlay {
    let panel: QuitPanelView

    init(palette: Appearance) {
        panel = QuitPanelView(frame: .zero)
        super.init(content: panel, palette: palette, label: QuitConfirmText.title)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }
}

/// Opens and closes the quit card over the window (SPEC 11.10). Closed, no overlay, scrim or filter exists, and
/// nothing runs. Open, nothing runs either: every change is a turn of the run loop from a click or a key. Choosing is
/// reported through ``onQuit`` and ``onCancel``, and the decision lives in ``QuitConfirmation``.
@MainActor
final class QuitPresenter {
    private let host: WindowHost
    private let appearance: AppearanceModel
    private let restoreFocus: () -> Void
    private let closeOthers: () -> Void
    private let reveal: () -> Void
    private let keys = KeyHold()
    private var observations: [Observation] = []
    private(set) var overlay: QuitOverlay?
    var onQuit: (() -> Void)?
    var onCancel: (() -> Void)?

    /// `closeOthers` puts away settings and the palette, and `reveal` brings the window and the app forward, so the
    /// card is never out of sight.
    init(
        host: WindowHost, commands: CommandRegistry, appearance: AppearanceModel, restoreFocus: @escaping () -> Void,
        closeOthers: @escaping () -> Void, reveal: @escaping () -> Void
    ) {
        self.host = host
        self.appearance = appearance
        self.restoreFocus = restoreFocus
        self.closeOthers = closeOthers
        self.reveal = reveal
        observations = [
            appearance.observe { [weak self] palette in self?.overlay?.palette = palette },
            // The canvas takes no input while the card shows, so every command but Quit is held and does not run.
            commands.addIntercept { [weak self] id in
                guard let self, isOpen else { return false }
                return id != .quit
            },
        ]
    }

    var isOpen: Bool { overlay != nil }

    func open() {
        guard !isOpen else { return }
        closeOthers()
        reveal()
        let overlay = QuitOverlay(palette: appearance.appearance)
        overlay.onClose = { [weak self] in self?.onCancel?() }
        overlay.panel.onCancel = { [weak self] in self?.onCancel?() }
        overlay.panel.onQuit = { [weak self] in self?.onQuit?() }
        self.overlay = overlay
        host.addOverlay(overlay)
        overlay.place()
        guard let window = host.window else { return }
        keys.hold(overlay.panel, in: window)
    }

    func close() {
        guard let overlay else { return }
        self.overlay = nil
        keys.release()
        overlay.removeScrim()
        overlay.removeFromSuperview()
        restoreFocus()
    }
}
