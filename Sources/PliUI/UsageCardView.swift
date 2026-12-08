import AppKit
import PliDesign
import PliState

/// The usage card as a view: the pointer, the keys and the accessibility tree over a card whose content is
/// ``UsageCardLayer`` (SPEC 11.14). It opens on Usage every time.
@MainActor
final class UsagePanelView: NSView, ScrimPanel {
    let cardView = CardView(frame: .zero)
    let layers = UsageCardLayer()
    private let geometry = UsageCardGeometry()
    private(set) var drawing = UsageCardDrawing()
    private var pressed: UsageCardControl?
    private var elements: [PressElement] = []
    var onClose: (() -> Void)?

    var palette: Appearance {
        get { drawing.palette }
        set {
            guard newValue != drawing.palette else { return }
            drawing.palette = newValue
            cardView.card.appearance = newValue
            refresh()
        }
    }

    init(room: Room, stats: UsageStats?, roomName: String? = nil) {
        drawing.room = room
        drawing.roomName = roomName
        drawing.stats = stats
        drawing.focused = UsageCardSpec.of(room).tabs.count > 1 ? .tab(.usage) : .done
        super.init(frame: CGRect(origin: .zero, size: geometry.size))
        wantsLayer = true
        cardView.card.setLevel(.overlay)
        cardView.frame = bounds
        addSubview(cardView)
        cardView.card.content.addSublayer(layers)
        setAccessibilityRole(.group)
        setAccessibilityLabel("\(roomName ?? RoomCatalog.name(of: room)) usage")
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
        drawing.showsFocus = true
        refresh()
        return true
    }

    override func resignFirstResponder() -> Bool {
        drawing.showsFocus = false
        refresh()
        return true
    }

    func show(_ state: UsageMonitor.State, readAt: Date?) {
        drawing.state = state
        drawing.readAt = readAt
        refresh()
    }

    func refresh() {
        drawing.now = Date()
        drawing.scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        layers.update(drawing)
        syncAccessibility()
    }

    func choose(_ tab: UsageTab) {
        drawing.tab = tab
        drawing.focused = .tab(tab)
        refresh()
    }

    private var tabs: [UsageTab] { UsageCardSpec.of(drawing.room).tabs }

    func activate(_ control: UsageCardControl) {
        switch control {
        case .tab(let tab):
            guard tabs.count > 1, tabs.contains(tab) else { return }
            choose(tab)
        case .done: onClose?()
        }
    }

    // MARK: Pointer

    override func mouseDown(with event: NSEvent) {
        pressed = geometry.control(at: convert(event.locationInWindow, from: nil))
    }

    override func mouseUp(with event: NSEvent) {
        let target = pressed
        pressed = nil
        if let target, target == geometry.control(at: convert(event.locationInWindow, from: nil)) { activate(target) }
    }

    // MARK: Keys

    override func keyDown(with event: NSEvent) {
        let blocked: NSEvent.ModifierFlags = [.command, .control, .option]
        guard event.modifierFlags.isDisjoint(with: blocked) else { return super.keyDown(with: event) }
        switch event.keyCode {
        case 53: onClose?()
        case 48: moveBetweenGroups()
        case 123, 126: step(-1)
        case 124, 125: step(1)
        case 49, 36, 76: drawing.focused.map(activate)
        default: super.keyDown(with: event)
        }
    }

    override func cancelOperation(_ sender: Any?) { onClose?() }

    /// Two groups, the tabs and Done, so Tab and Shift-Tab both move to the other one.
    private func moveBetweenGroups() {
        drawing.focused = drawing.focused == .done && tabs.count > 1 ? .tab(drawing.tab) : .done
        refresh()
    }

    /// The arrows move along the tabs and choose as they go, as a segmented control does.
    private func step(_ delta: Int) {
        guard case .tab = drawing.focused, let index = tabs.firstIndex(of: drawing.tab) else { return }
        choose(tabs[min(max(0, index + delta), tabs.count - 1)])
    }

    // MARK: Accessibility

    private func syncAccessibility() {
        func element(_ role: NSAccessibility.Role, _ label: String, _ rect: CGRect, control: UsageCardControl? = nil) -> PressElement {
            let item = PressElement()
            if let control { item.onPress = { [weak self] in self?.activate(control) } }
            item.setAccessibilityParent(self)
            item.setAccessibilityRole(role)
            item.setAccessibilityLabel(label)
            item.setAccessibilityFrameInParentSpace(CGRect(x: rect.minX, y: bounds.height - rect.maxY, width: rect.width, height: rect.height))
            return item
        }
        let card = UsageCardSpec.of(drawing.room)
        elements = []
        if card.tabs.count > 1 {
            let group = element(.radioGroup, "Usage views", geometry.tabs)
            group.setAccessibilityChildren(card.tabs.map { tab in
                let item = element(.radioButton, tab.title, geometry.tab(tab), control: .tab(tab))
                item.setAccessibilityValue(tab == drawing.tab ? 1 : 0)
                return item
            })
            elements.append(group)
        }
        if drawing.tab == .usage {
            for (index, limit) in UsageCardText.limits(drawing.state, now: drawing.now, rows: card.rows).enumerated() {
                let words = [limit.name, limit.value, limit.detail].filter { !$0.isEmpty }.joined(separator: ", ")
                elements.append(element(.staticText, words, geometry.limit(index)))
            }
        }
        elements.append(element(.button, "Done", geometry.done, control: .done))
    }

    override func accessibilityChildren() -> [Any]? { elements }
}

/// The scrim over the window with the usage card in it.
@MainActor
final class UsageOverlay: ScrimOverlay {
    let panel: UsagePanelView

    init(room: Room, roomName: String? = nil, stats: UsageStats?, palette: Appearance) {
        panel = UsagePanelView(room: room, stats: stats, roomName: roomName)
        super.init(content: panel, palette: palette, label: "Usage")
        panel.onClose = { [weak self] in self?.onClose?() }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }
}

/// Opens and closes the usage card over the window (SPEC 11.14): a click on the gauges or Show Usage in the palette
/// opens it on the room on screen. Opening asks the room's login for a fresh reading, which the card shows when it
/// comes, and reads Claude Code's stats from the login's config folder once.
@MainActor
final class UsagePresenter {
    struct Source {
        var room: Room
        var roomName: String
        var monitor: UsageMonitor
        var configFolder: String
    }

    private let host: WindowHost
    private let appearance: AppearanceModel
    private let source: () -> Source?
    private let restoreFocus: () -> Void
    private(set) var overlay: UsageOverlay?
    private let keys = KeyHold()
    private var observations: [Observation] = []
    private var reading: Observation?

    init(
        host: WindowHost, commands: CommandRegistry, appearance: AppearanceModel, source: @escaping () -> Source?,
        restoreFocus: @escaping () -> Void
    ) {
        self.host = host
        self.appearance = appearance
        self.source = source
        self.restoreFocus = restoreFocus
        observations = [appearance.observe { [weak self] palette in self?.overlay?.palette = palette }]
        // Any command but its own and quitting closes the card and does not run, so the canvas behind takes no input.
        observations.append(commands.addIntercept { [weak self] id in
            guard let self, isOpen, id != .usage, id != .quit else { return false }
            close()
            return true
        })
    }

    var isOpen: Bool { overlay != nil }

    func toggle() {
        if isOpen { close() } else { open() }
    }

    func open() {
        guard !isOpen, let source = source() else { return }
        let overlay = UsageOverlay(
            room: source.room, roomName: source.roomName, stats: UsageStats.load(configFolder: source.configFolder),
            palette: appearance.appearance)
        overlay.onClose = { [weak self] in self?.close() }
        self.overlay = overlay
        let monitor = source.monitor
        overlay.panel.show(monitor.state, readAt: monitor.readAt)
        reading = monitor.observe { [weak overlay, weak monitor] state in overlay?.panel.show(state, readAt: monitor?.readAt) }
        monitor.refresh()
        host.addOverlay(overlay)
        overlay.place()
        guard let window = host.window else { return }
        overlay.panel.refresh()
        keys.hold(overlay.panel, in: window)
    }

    func close() {
        guard let overlay else { return }
        self.overlay = nil
        reading = nil
        keys.release()
        overlay.removeScrim()
        overlay.removeFromSuperview()
        restoreFocus()
    }
}
