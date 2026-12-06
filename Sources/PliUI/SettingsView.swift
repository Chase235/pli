import AppKit
import CoreImage
import PliDesign

/// The settings card as a view: the pointer, the keys, the tracking and the accessibility tree, over a card whose
/// content is ``SettingsLayer``. The model decides, and the layers show.
@MainActor
final class SettingsPanelView: NSView {
    let cardView = CardView(frame: .zero)
    let layers = SettingsLayer()
    let model: SettingsModel
    private let geometry = SettingsGeometry()
    private(set) var focused: SettingsControl
    private(set) var showsFocus = false
    private(set) var hoveredIcon: AppIcon?
    private var pressed: SettingsControl?
    private var elements: [PressElement] = []
    var onClose: (() -> Void)?

    var palette: Appearance = .graphite {
        didSet {
            guard palette != oldValue else { return }
            cardView.card.appearance = palette
            refresh()
        }
    }

    init(model: SettingsModel) {
        self.model = model
        focused = .icon(model.icon)
        super.init(frame: CGRect(origin: .zero, size: geometry.size))
        wantsLayer = true
        cardView.card.setLevel(.overlay)
        cardView.frame = bounds
        addSubview(cardView)
        cardView.card.content.addSublayer(layers)
        setAccessibilityRole(.group)
        setAccessibilityLabel("Settings")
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

    var drawing: SettingsDrawing {
        SettingsDrawing(
            palette: palette, icon: model.icon, hoveredIcon: hoveredIcon, sizeText: model.sizeText, note: model.textNote,
            showsReset: !model.isDefaultSize, canShrink: model.canShrink, canGrow: model.canGrow, option: model.optionKey,
            sharesUsage: model.sharesUsage, version: model.version, focused: focused, showsFocus: showsFocus,
            scale: window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2)
    }

    /// Draws what the model holds now.
    func refresh() {
        if !groups.joined().contains(focused) { focused = .textBigger }
        layers.update(drawing)
        syncAccessibility()
    }

    func focusChosenIcon() {
        focused = .icon(model.icon)
        refresh()
    }

    // MARK: Choosing

    /// The five groups Tab walks through. Reset joins the text size's group while it shows.
    var groups: [[SettingsControl]] {
        [
            AppIcon.allCases.map(SettingsControl.icon),
            [.textSmaller, .textBigger] + (model.isDefaultSize ? [] : [.textReset]), OptionKey.allCases.map(SettingsControl.option),
            [.usage(true), .usage(false)], [.done],
        ]
    }

    func activate(_ control: SettingsControl) {
        focused = control
        switch control {
        case .icon(let icon): model.choose(icon)
        case .textSmaller: model.smaller()
        case .textBigger: model.bigger()
        case .textReset: model.reset()
        case .option(let key): model.choose(key)
        case .usage(let on): model.choose(sharing: on)
        case .done:
            onClose?()
            return
        }
        refresh()
    }

    // MARK: Pointer

    override func mouseDown(with event: NSEvent) {
        pressed = control(at: event)
    }

    override func mouseUp(with event: NSEvent) {
        let target = pressed
        pressed = nil
        if let target, target == control(at: event) { activate(target) }
    }

    private func control(at event: NSEvent) -> SettingsControl? {
        geometry.control(at: convert(event.locationInWindow, from: nil), showsReset: !model.isDefaultSize)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas { removeTrackingArea(area) }
        for icon in AppIcon.allCases {
            let area = NSTrackingArea(
                rect: geometry.rect(of: .icon(icon)), options: [.mouseEnteredAndExited, .activeInKeyWindow],
                owner: self, userInfo: ["icon": icon.rawValue])
            addTrackingArea(area)
        }
    }

    override func mouseEntered(with event: NSEvent) {
        guard let name = event.trackingArea?.userInfo?["icon"] as? String else { return }
        setHovered(AppIcon(rawValue: name))
    }

    override func mouseExited(with event: NSEvent) {
        guard let name = event.trackingArea?.userInfo?["icon"] as? String, hoveredIcon?.rawValue == name else { return }
        setHovered(nil)
    }

    func setHovered(_ icon: AppIcon?) {
        guard icon != hoveredIcon else { return }
        hoveredIcon = icon
        refresh()
    }

    override func resetCursorRects() {
        addCursorRect(geometry.rect(of: .done), cursor: .arrow)
    }

    // MARK: Keys

    override func keyDown(with event: NSEvent) {
        let blocked: NSEvent.ModifierFlags = [.command, .control, .option]
        guard event.modifierFlags.isDisjoint(with: blocked) else { return super.keyDown(with: event) }
        switch event.keyCode {
        case 53: onClose?()
        case 48: moveGroup(event.modifierFlags.contains(.shift) ? -1 : 1)
        case 123, 126: moveWithinGroup(-1)
        case 124, 125: moveWithinGroup(1)
        case 49, 36, 76: activate(focused)
        default: super.keyDown(with: event)
        }
    }

    override func cancelOperation(_ sender: Any?) { onClose?() }

    private func moveWithinGroup(_ delta: Int) {
        guard let group = groups.first(where: { $0.contains(focused) }), let index = group.firstIndex(of: focused) else { return }
        focused = group[min(max(0, index + delta), group.count - 1)]
        refresh()
    }

    private func moveGroup(_ delta: Int) {
        let all = groups
        guard let current = all.firstIndex(where: { $0.contains(focused) }) else { return }
        let next = all[(current + delta + all.count) % all.count]
        focused = chosen(in: next) ?? next[0]
        refresh()
    }

    private func chosen(in group: [SettingsControl]) -> SettingsControl? {
        group.first { control in
            switch control {
            case .icon(let icon): icon == model.icon
            case .option(let key): key == model.optionKey
            case .usage(let on): on == model.sharesUsage
            default: false
            }
        }
    }

    // MARK: Accessibility

    private func syncAccessibility() {
        elements = []
        func element(
            _ role: NSAccessibility.Role, _ label: String, _ rect: CGRect, value: Bool? = nil, control: SettingsControl? = nil
        ) -> PressElement {
            let item = PressElement()
            if let control { item.onPress = { [weak self] in self?.activate(control) } }
            item.setAccessibilityParent(self)
            item.setAccessibilityRole(role)
            item.setAccessibilityLabel(label)
            item.setAccessibilityFrameInParentSpace(unflipped(rect))
            if let value { item.setAccessibilityValue(value ? 1 : 0) }
            return item
        }
        func radios(_ label: String, _ items: [(SettingsControl, String, Bool)]) -> PressElement {
            let rects = items.map { geometry.rect(of: $0.0) }
            let group = element(.radioGroup, label, rects.dropFirst().reduce(rects[0]) { $0.union($1) })
            group.setAccessibilityChildren(items.map { control, title, chosen in
                element(.radioButton, title, geometry.rect(of: control), value: chosen, control: control)
            })
            return group
        }
        elements = [
            radios("App icon", AppIcon.allCases.map { (.icon($0), $0.title, $0 == model.icon) }),
            element(.button, "Smaller text", geometry.rect(of: .textSmaller), control: .textSmaller),
            element(.button, "Bigger text, now \(model.sizeText)", geometry.rect(of: .textBigger), control: .textBigger),
        ]
        if !model.isDefaultSize { elements.append(element(.button, "Reset text size", geometry.rect(of: .textReset), control: .textReset)) }
        elements.append(radios("Option key", OptionKey.allCases.map { (.option($0), $0.title, $0 == model.optionKey) }))
        elements.append(radios("Usage counts", zip([true, false], SettingsLayer.usageTitles).map { (.usage($0), $1, $0 == model.sharesUsage) }))
        elements.append(element(.button, "Done", geometry.rect(of: .done), control: .done))
    }

    /// The geometry counts down from the card's top, and an accessibility frame in parent space counts up from the bottom.
    private func unflipped(_ rect: CGRect) -> CGRect {
        CGRect(x: rect.minX, y: bounds.height - rect.maxY, width: rect.width, height: rect.height)
    }

    override func accessibilityChildren() -> [Any]? { elements }
}

/// An accessibility element that answers a press by doing what a click on its control does, for the cards.
final class PressElement: NSAccessibilityElement {
    var onPress: (@MainActor () -> Void)?

    override func accessibilityPerformPress() -> Bool {
        guard let onPress else { return false }
        MainActor.assumeIsolated(onPress)
        return true
    }
}

/// The card an overlay centers over its scrim, which follows the window's palette.
@MainActor
protocol ScrimPanel: NSView {
    var palette: Appearance { get set }
}

extension SettingsPanelView: ScrimPanel {}

/// Covers the host while a card is open, which is settings and the quit confirmation. Its layer is the scrim: a blur of
/// what lies behind it under a tint of `bg`. The presenter adds it when the card opens and removes it when it closes,
/// so nothing filters at rest. A click outside the card closes, and nothing under it hears the pointer.
@MainActor
class ScrimOverlay: NSView {
    let content: any ScrimPanel
    var onClose: (() -> Void)?

    var palette: Appearance = .graphite {
        didSet {
            content.palette = palette
            tint()
        }
    }

    init(content: any ScrimPanel, palette: Appearance, label: String) {
        self.content = content
        super.init(frame: .zero)
        autoresizingMask = [.width, .height]
        wantsLayer = true
        layerUsesCoreImageFilters = true
        addSubview(content)
        self.palette = palette
        content.palette = palette
        tint()
        setAccessibilityRole(.group)
        setAccessibilityLabel(label)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { false }

    private func tint() {
        let scrim = palette.scrim
        let blur = CIFilter(name: "CIGaussianBlur")
        blur?.setValue(scrim.blur, forKey: kCIInputRadiusKey)
        layer?.backgroundFilters = blur.map { [$0] }
        layer?.backgroundColor = palette.tokens[.bg].copy(alpha: scrim.tint)
    }

    /// Takes the filter out of the layer, for the presenter to call as the overlay leaves the tree.
    func removeScrim() {
        layer?.backgroundFilters = nil
        layer?.backgroundColor = nil
    }

    override func layout() {
        super.layout()
        place()
    }

    func place() {
        let size = content.frame.size
        content.frame = CGRect(
            x: ((bounds.width - size.width) / 2).rounded(), y: max(0, ((bounds.height - size.height) / 2).rounded()), width: size.width,
            height: size.height)
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if !content.frame.contains(point) { onClose?() }
    }

    override func rightMouseDown(with event: NSEvent) { mouseDown(with: event) }
    override func otherMouseDown(with event: NSEvent) { mouseDown(with: event) }
    override func scrollWheel(with event: NSEvent) {}
}

/// The scrim over the window with the settings card in it.
@MainActor
final class SettingsOverlay: ScrimOverlay {
    let panel: SettingsPanelView

    init(model: SettingsModel, palette: Appearance) {
        panel = SettingsPanelView(model: model)
        super.init(content: panel, palette: palette, label: "Settings")
        panel.onClose = { [weak self] in self?.onClose?() }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }
}

/// Opens and closes settings over the window (SPEC 11.5). Closed, no overlay, scrim or filter exists, and nothing
/// runs. Open, nothing runs either: every change is a turn of the run loop from a click or a key.
@MainActor
final class SettingsPresenter {
    private let host: WindowHost
    private let commands: CommandRegistry
    private let appearance: AppearanceModel
    private let model: SettingsModel
    private let restoreFocus: () -> Void
    private(set) var overlay: SettingsOverlay?
    private let keys = KeyHold()
    private var observations: [Observation] = []
    private var refreshPending = false

    /// What runs while the card is open. Any other command closes the card and does not run, so the canvas behind the
    /// scrim takes no input; quitting is the one exception.
    private static let staysOpen: Set<CommandID> = [
        .settings, .biggerFont, .smallerFont, .actualFontSize,
    ]

    init(
        host: WindowHost, commands: CommandRegistry, appearance: AppearanceModel, model: SettingsModel,
        restoreFocus: @escaping () -> Void
    ) {
        self.host = host
        self.commands = commands
        self.appearance = appearance
        self.model = model
        self.restoreFocus = restoreFocus
        observations = [
            appearance.observe { [weak self] palette in self?.overlay?.palette = palette },
            commands.observePerforms { [weak self] id in
                guard let self, isOpen, Self.staysOpen.contains(id) else { return }
                refreshSoon()
            },
        ]
        observations.append(commands.addIntercept { [weak self] id in
            guard let self, isOpen, !Self.staysOpen.contains(id), id != .quit else { return false }
            close()
            return true
        })
        // The first open would make the first use of New York and of ImageIO for the tile artwork, 7 of its 10 to 14 ms.
        // One turn after launch the main thread is waiting on the helper, so they are made then and not on the keystroke.
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated { self?.warm() }
        }
    }

    /// Whether what opening settings would make for the first time has been made, and how many tiles it holds.
    private(set) var isWarm = false
    private(set) var warmTiles = 0

    /// Makes it. The card and its scrim are not built, so a closed settings still holds no layer and no filter.
    private func warm() {
        warmTiles = AppIconImages.warm()
        _ = [Fonts.display, Fonts.label, Fonts.name, Fonts.data, Fonts.stepperValue]
        isWarm = true
    }

    var isOpen: Bool { overlay != nil }

    func toggle() {
        if isOpen { close() } else { open() }
    }

    func open() {
        guard !isOpen else { return }
        let overlay = SettingsOverlay(model: model, palette: appearance.appearance)
        overlay.onClose = { [weak self] in self?.close() }
        self.overlay = overlay
        host.addOverlay(overlay)
        overlay.place()
        guard let window = host.window else { return }
        overlay.panel.focusChosenIcon()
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

    /// A command run from the keyboard changes what the card shows, one turn later, once the command has run.
    private func refreshSoon() {
        guard !refreshPending else { return }
        refreshPending = true
        DispatchQueue.main.async {
            MainActor.assumeIsolated { [weak self] in
                self?.refreshPending = false
                self?.overlay?.panel.refresh()
            }
        }
    }
}
