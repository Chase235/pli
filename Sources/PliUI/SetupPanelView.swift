import AppKit
import PliDesign
import QuartzCore

/// Where the install panel's parts sit in its area, counted down from the top. The block centers `lift` points above
/// the area's middle, so in a frame it centers on the whole card rather than on the grid below the strip.
struct SetupPanelGeometry: Equatable {
    typealias Metric = Metrics.SetupPanel

    let title: CGRect
    let line: CGRect
    let button: CGRect

    init(size: CGSize, lift: CGFloat, buttonLabel: CGFloat) {
        let top = ((size.height - Metric.height) / 2 - lift).rounded()
        title = CGRect(x: 0, y: top, width: size.width, height: Metric.titleLine)
        line = CGRect(x: 0, y: title.maxY + Metric.lineGap, width: size.width, height: Metric.line)
        let width = buttonLabel + 2 * Metric.buttonPadding
        button = CGRect(
            x: ((size.width - width) / 2).rounded(), y: line.maxY + Metric.buttonGap, width: width, height: Metric.buttonHeight)
    }
}

/// The panel's drawing: a ground in the card's own fill over the terminal, the two lines and the one filled button.
final class SetupPanelLayer: QuietLayer {
    private let title = TextLayer()
    private let line = TextLayer()
    private let button = QuietLayer()
    private let label = TextLayer()

    override init() {
        super.init()
        button.cornerRadius = Metrics.SetupPanel.buttonRadius
        button.cornerCurve = .continuous
        button.addSublayer(label)
        for layer in [title, line, button] as [CALayer] { addSublayer(layer) }
    }

    override init(layer: Any) { super.init(layer: layer) }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    @MainActor
    func update(size: CGSize, lift: CGFloat, palette: Appearance, scale: CGFloat) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let tokens = palette.tokens
        let geometry = SetupPanelView.geometry(size: size, lift: lift)
        backgroundColor = tokens[.surface]
        title.set(SetupPanelView.title, font: Fonts.display, color: tokens[.text], alignment: .center, scale: scale)
        title.place(x: geometry.title.minX, centerY: geometry.title.midY, width: geometry.title.width)
        line.set(SetupPanelView.line, font: Fonts.name, color: tokens[.textDim], alignment: .center, scale: scale)
        line.place(x: geometry.line.minX, centerY: geometry.line.midY, width: geometry.line.width)
        button.frame = geometry.button
        button.backgroundColor = tokens[.text]
        label.set(SetupPanelView.button, font: Fonts.name, color: tokens[.surface], alignment: .center, scale: scale)
        label.place(x: 0, centerY: geometry.button.height / 2, width: geometry.button.width)
    }
}

/// What a Setup frame shows when no `claude` is installed: two lines and a button to Anthropic's install page, in
/// place of the shell behind it (Figma C). Only the button takes the pointer; a click anywhere else reaches the frame.
@MainActor
final class SetupPanelView: NSView {
    static let title = "Setup needs Claude Code."
    static let line = "Install it, then run Set Up pli from the command palette."
    static let button = "Claude Code"

    static func geometry(size: CGSize, lift: CGFloat) -> SetupPanelGeometry {
        SetupPanelGeometry(size: size, lift: lift, buttonLabel: SidebarText.width(button, font: Fonts.name))
    }

    let layers = SetupPanelLayer()
    private let open: (URL) -> Void
    private var pressed = false
    private var lift: CGFloat = 0
    private var scale: CGFloat = 2
    private var hosted = false
    private let buttonElement = PressElement()

    /// The palette it draws in. NSView's own `appearance` is AppKit's.
    var palette: Appearance {
        didSet { if palette != oldValue { refresh() } }
    }

    init(appearance: Appearance, open: @escaping (URL) -> Void) {
        palette = appearance
        self.open = open
        super.init(frame: .zero)
        wantsLayer = true
        layer?.addSublayer(layers)
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(Self.title)
        setAccessibilityHelp(Self.line)
        buttonElement.onPress = { [weak self] in self?.pressButton() }
        buttonElement.setAccessibilityParent(self)
        buttonElement.setAccessibilityRole(.button)
        buttonElement.setAccessibilityLabel(Self.button)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }

    /// Draws in a frame's card from here on, so the panel fades with the frame's content as the terminal does.
    func host(in content: CALayer) {
        hosted = true
        content.addSublayer(layers)
    }

    func place(_ rect: CGRect, lift: CGFloat, scale: CGFloat) {
        frame = rect
        self.lift = lift
        self.scale = scale
        refresh()
    }

    override func layout() {
        super.layout()
        refresh()
    }

    func refresh() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layers.frame = hosted ? frame : bounds
        CATransaction.commit()
        layers.update(size: bounds.size, lift: lift, palette: palette, scale: scale)
        let button = buttonRect
        buttonElement.setAccessibilityFrameInParentSpace(
            CGRect(x: button.minX, y: bounds.height - button.maxY, width: button.width, height: button.height))
    }

    private var buttonRect: CGRect { Self.geometry(size: bounds.size, lift: lift).button }

    func pressButton() { open(SetupLaunch.installPage) }

    /// Return and Enter open the page. Every other key stops here, so none reaches the shell the panel covers.
    override func keyDown(with event: NSEvent) {
        let blocked: NSEvent.ModifierFlags = [.command, .control, .option]
        guard event.modifierFlags.isDisjoint(with: blocked), event.keyCode == 36 || event.keyCode == 76 else { return }
        pressButton()
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = superview.map { convert(point, from: $0) } ?? point
        return buttonRect.contains(local) ? self : nil
    }

    override func mouseDown(with event: NSEvent) {
        pressed = buttonRect.contains(convert(event.locationInWindow, from: nil))
    }

    override func mouseUp(with event: NSEvent) {
        defer { pressed = false }
        if pressed, buttonRect.contains(convert(event.locationInWindow, from: nil)) { pressButton() }
    }

    override func accessibilityChildren() -> [Any]? { [buttonElement] }
}
