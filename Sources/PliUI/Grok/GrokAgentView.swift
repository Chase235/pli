import AppKit
import PliDesign
import PliProtocol
import QuartzCore

/// A Grok agent's page on the canvas, as SPEC 11.16 draws it. The task is the title. Under it sit the bot's
/// mark and name, or Cloud, with the status word and the age, then Open on the web and, once the run pushed one, Open
/// PR. The latest run's reply follows, to select and scroll, then the branch and PR, and one field at the foot. The
/// field follows up on the agent shown, or with none starts a cloud task. Cmd-Return sends and Return starts a new
/// line. The field takes no text while the agent works or a send is out, and a send that fails says why beside the
/// field, which keeps what was typed.
@MainActor
final class GrokAgentView: NSView, NSTextViewDelegate {
    enum Action: Hashable {
        case web
        case pr
    }

    static let noAgent = "No agent chosen"
    static let followUp = "Follow up"
    static let newTask = "New cloud task"
    static let openWeb = "Open on the web"
    static let openPR = "Open PR"

    /// The page's margin and title line, where every room's page begins, and a measure that keeps the reply's lines to a
    /// reading length.
    enum Page {
        static let margin: CGFloat = 40
        static let top: CGFloat = 30
        static let foot: CGFloat = 30
        static let measure: CGFloat = 680
        static let metaGap: CGFloat = 6
        static let markGap: CGFloat = 8
        static let actionsGap: CGFloat = 16
        static let actionHeight: CGFloat = 28
        static let actionPadding: CGFloat = 12
        static let actionGap: CGFloat = 8
        static let replyGap: CGFloat = 24
        static let footGap: CGFloat = 16
        static let fieldInset = CGSize(width: 12, height: 10)
        /// The field grows to this many lines, then scrolls.
        static let fieldLines = 6
        static let wordGap: CGFloat = 12
        static let replyLineSpacing: CGFloat = 4
    }

    var agent: GrokAgent? {
        didSet { if agent != oldValue { agentChanged(from: oldValue) } }
    }
    /// The bot the agent belongs to, nil for one no bot started.
    var bot: GrokBot? {
        didSet { if bot != oldValue { redraw() } }
    }
    var state: AgentState = .idle {
        didSet { if state != oldValue { redraw() } }
    }
    var palette: Appearance = .carbon {
        didSet { if palette != oldValue { restyle() } }
    }
    /// The backing scale text renders at; the window's once the view is in one.
    var contentsScale: CGFloat = 2 {
        didSet { if contentsScale != oldValue { redraw() } }
    }
    var now: () -> Date = Date.init
    var onSend: (String) -> Void = { _ in }
    var onOpen: (URL) -> Void = { NSWorkspace.shared.open($0) }
    /// The window came to the front, so the page is before the owner's eyes again.
    var onBecameKey: () -> Void = {}
    /// The app came forward or went back, or the window came into sight or left it.
    var onWatchChanged: () -> Void = {}
    /// A send is out, and the field holds what it sent until the answer comes.
    var sending = false {
        didSet { if sending != oldValue { redraw() } }
    }
    /// Why the last send failed, said beside the field until the next send.
    var sendWord: String? {
        didSet { if sendWord != oldValue { redraw() } }
    }

    var sendEnabled: Bool { agent?.isWorking != true && !sending }

    /// The actions the agent shown offers, in their order.
    var shownActions: [Action] {
        guard let agent else { return [] }
        return (GrokLink.web(agent.url) == nil ? [] : [.web]) + (GrokLink.pr(agent.run?.prURL) == nil ? [] : [.pr])
    }

    let content = PageLayer()
    let title = TextLayer()
    let markLayer = QuietShapeLayer()
    let meta = TextLayer()
    let empty = TextLayer()
    let webButton = HairlineButtonLayer()
    let prButton = HairlineButtonLayer()
    let branch = TextLayer()
    let fieldBox = QuietLayer()
    let placeholder = TextLayer()
    let word = TextLayer()
    let reply = NSTextView(usingTextLayoutManager: false)
    let replyScroll = NSScrollView()
    let field = GrokField(usingTextLayoutManager: false)
    let fieldScroll = NSScrollView()
    private(set) var actionRects: [Action: CGRect] = [:]
    /// How many lines the field shows now.
    private(set) var fieldLines = 1
    private var shownReply: String?
    /// A new agent's reply opens at its top once its text is in.
    private var scrollsToTop = false
    private var holding = false
    private var pressed: Action?
    private var observers: [NSObjectProtocol] = []
    private var elements: [Any] = []
    private var described: [String] = []

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.addSublayer(content)
        for part in [title, markLayer, meta, empty, webButton, prButton, branch, fieldBox, placeholder, word] { content.addSublayer(part) }
        markLayer.fillRule = .evenOdd
        fieldBox.cornerRadius = Metrics.ViewSwitch.radius
        fieldBox.cornerCurve = .continuous
        fieldBox.borderWidth = Metrics.hairline
        Self.configure(reply, in: replyScroll)
        Self.configure(field, in: fieldScroll)
        reply.isEditable = false
        reply.isSelectable = true
        field.isRichText = false
        field.allowsUndo = true
        // What the owner types is the prompt as written: no quote, dash or text replacement stands in for it.
        field.isAutomaticQuoteSubstitutionEnabled = false
        field.isAutomaticDashSubstitutionEnabled = false
        field.isAutomaticTextReplacementEnabled = false
        field.isAutomaticSpellingCorrectionEnabled = false
        field.delegate = self
        field.onCommit = { [weak self] in _ = self?.send() }
        addSubview(replyScroll)
        addSubview(fieldScroll)
        restyle()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }

    /// The canvas hands the room's keys here, and a field inside keeps them once it has them.
    override var acceptsFirstResponder: Bool { true }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// Puts an agent on the page with its bot and state, and draws once, which also keeps the age current.
    func show(_ agent: GrokAgent?, bot: GrokBot?, state: AgentState) {
        holding = true
        self.bot = bot
        self.state = state
        self.agent = agent
        holding = false
        redraw()
    }

    /// Cmd-Return. Returns whether the text went out: blank text, a working agent or a send already out sends nothing.
    @discardableResult
    func send() -> Bool {
        let text = field.string
        guard sendEnabled, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        onSend(text)
        return true
    }

    /// The field's text, which the presenter swaps as the owner moves between agents.
    var draft: String {
        get { field.string }
        set {
            guard newValue != field.string else { return }
            field.string = newValue
            redraw()
        }
    }

    func focusField() {
        window?.makeFirstResponder(field)
    }

    func open(_ action: Action) {
        let url = switch action {
        case .web: GrokLink.web(agent?.url)
        case .pr: GrokLink.pr(agent?.run?.prURL)
        }
        if let url { onOpen(url) }
    }

    func action(at point: CGPoint) -> Action? {
        actionRects.first { $0.value.contains(point) }?.key
    }

    // MARK: Drawing

    private static func configure(_ text: NSTextView, in scroll: NSScrollView) {
        text.drawsBackground = false
        text.textContainerInset = .zero
        text.textContainer?.lineFragmentPadding = 0
        text.textContainer?.widthTracksTextView = true
        text.isVerticallyResizable = true
        text.isHorizontallyResizable = false
        text.autoresizingMask = [.width]
        text.minSize = .zero
        text.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        text.focusRingType = .none
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.focusRingType = .none
        scroll.documentView = text
    }

    /// The text views take the palette's colors, so no system color shows on the page.
    private func restyle() {
        let tokens = palette.tokens
        reply.takePliColors(tokens)
        field.takePliColors(tokens)
        for scroll in [replyScroll, fieldScroll] { scroll.scrollerKnobStyle = palette.isDark ? .light : .dark }
        field.font = Fonts.name
        field.typingAttributes = [.font: Fonts.name, .foregroundColor: tokens.nsColor(.text)]
        shownReply = nil
        redraw()
    }

    private func agentChanged(from old: GrokAgent?) {
        if old?.id != agent?.id { scrollsToTop = true }
        redraw()
    }

    override func layout() {
        super.layout()
        redraw()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        if let scale = window?.backingScaleFactor { contentsScale = scale }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        observers = []
        if let window {
            observe(NSWindow.didBecomeKeyNotification, of: window) { $0.onBecameKey() }
            observe(NSWindow.didChangeOcclusionStateNotification, of: window) { $0.onWatchChanged() }
            observe(NSApplication.didBecomeActiveNotification) { $0.onWatchChanged() }
            observe(NSApplication.didResignActiveNotification) { $0.onWatchChanged() }
        }
        onWatchChanged()
        if let scale = window?.backingScaleFactor { contentsScale = scale }
    }

    private func observe(
        _ name: Notification.Name, of object: AnyObject? = nil, _ heard: @escaping @MainActor @Sendable (GrokAgentView) -> Void
    ) {
        observers.append(NotificationCenter.default.addObserver(forName: name, object: object, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if let self { heard(self) } }
        })
    }

    func textDidChange(_ notification: Notification) {
        redraw()
    }

    /// Lays the page out from its top and its foot: the title, the line under it and the actions from the top, the field
    /// and the branch line from the foot, and the reply between them. The field grows upward as lines are typed.
    private func redraw() {
        guard !holding else { return }
        let tokens = palette.tokens, scale = contentsScale
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let column = CGRect(
            x: Page.margin, y: Page.top, width: max(0, min(bounds.width - 2 * Page.margin, Page.measure)),
            height: max(0, bounds.height - Page.top - Page.foot))
        content.frame = bounds
        let shows = agent != nil
        let typed = !field.string.isEmpty

        title.set(agent?.task(in: bot.map { [$0] } ?? []) ?? "", font: Fonts.display, color: tokens[.text], scale: scale)
        title.place(x: column.minX, centerY: column.minY + title.lineHeight / 2, width: column.width)
        title.isHidden = !shows
        empty.set(Self.noAgent, font: Fonts.display, color: tokens[.textDim], scale: scale)
        empty.place(x: column.minX, centerY: column.minY + empty.lineHeight / 2, width: column.width)
        empty.isHidden = shows || typed

        let metaTop = column.minY + title.lineHeight + Page.metaGap
        let box = GrokSidebarHeader.markSize
        var metaX = column.minX
        markLayer.isHidden = !shows || bot == nil
        if let bot, shows {
            markLayer.frame = CGRect(x: column.minX, y: metaTop, width: box, height: box)
            markLayer.path = GrokSidebarHeader.markPaths[bot.mark]
            markLayer.fillColor = tokens[.textDim]
            markLayer.contentsScale = scale
            metaX += box + Page.markGap
        }
        meta.set(metaText, font: Fonts.data, color: tokens[.textDim], scale: scale)
        meta.place(x: metaX, centerY: metaTop + box / 2, width: max(0, column.maxX - metaX))
        meta.isHidden = !shows

        let actionsTop = metaTop + max(box, meta.lineHeight) + Page.actionsGap
        var x = column.minX
        actionRects = [:]
        for (action, button, label) in [(Action.web, webButton, Self.openWeb), (.pr, prButton, Self.openPR)] {
            let shown = shownActions.contains(action)
            let rect = CGRect(
                x: x, y: actionsTop, width: SidebarText.width(label, font: Fonts.name) + 2 * Page.actionPadding, height: Page.actionHeight)
            button.update(label, in: rect, shown: shown, tokens: tokens, scale: scale)
            guard shown else { continue }
            actionRects[action] = rect
            x = rect.maxX + Page.actionGap
        }

        let foot = placeField(in: column, typed: typed, tokens: tokens, scale: scale)

        let line = agent?.run.map(Self.branchLine) ?? ""
        branch.set(line, font: Fonts.data, color: tokens[.textDim], scale: scale)
        let branchTop = foot.minY - Page.footGap - branch.lineHeight
        branch.place(x: column.minX, centerY: branchTop + branch.lineHeight / 2, width: column.width)
        branch.isHidden = !shows || line.isEmpty

        let replyTop = actionsTop + Page.actionHeight + Page.replyGap
        let replyBottom = (branch.isHidden ? foot.minY : branchTop) - Page.footGap
        replyScroll.isHidden = !shows
        replyScroll.frame = CGRect(x: column.minX, y: replyTop, width: column.width, height: max(0, replyBottom - replyTop))
        let text = agent?.run?.result ?? ""
        if text != shownReply {
            shownReply = text
            reply.textStorage?.setAttributedString(NSAttributedString(string: text, attributes: replyAttributes))
        }
        size(reply, in: replyScroll)
        if scrollsToTop {
            scrollsToTop = false
            reply.scroll(.zero)
        }

        window?.invalidateCursorRects(for: self)
        describe()
    }

    /// The field's box at the foot, as tall as its lines, with the failure word at its right. Returns the box.
    private func placeField(in column: CGRect, typed: Bool, tokens: AppearanceTokens, scale: CGFloat) -> CGRect {
        let inset = Page.fieldInset
        let line = field.layoutManager?.defaultLineHeight(for: Fonts.name) ?? Fonts.name.pointSize
        let failure = sendWord ?? ""
        let wordWidth = failure.isEmpty ? 0 : SidebarText.width(failure, font: Fonts.data)
        let inner = max(0, column.width - 2 * inset.width - (failure.isEmpty ? 0 : wordWidth + Page.wordGap))
        let height = fieldHeight(width: inner, line: line)
        fieldLines = max(1, Int((height / line).rounded()))
        let box = CGRect(x: column.minX, y: column.maxY - height - 2 * inset.height, width: column.width, height: height + 2 * inset.height)
        fieldBox.frame = box
        fieldBox.backgroundColor = tokens[.surface]
        fieldBox.borderColor = tokens[.hairline]
        let rect = CGRect(x: box.minX + inset.width, y: box.minY + inset.height, width: inner, height: height)
        fieldScroll.frame = rect
        size(field, in: fieldScroll)
        field.isEditable = sendEnabled
        field.textColor = tokens.nsColor(sendEnabled ? .text : .textDim)
        field.setAccessibilityPlaceholderValue(agent == nil ? Self.newTask : Self.followUp)
        placeholder.set(agent == nil ? Self.newTask : Self.followUp, font: Fonts.name, color: tokens[.textFaint], scale: scale)
        placeholder.place(x: rect.minX, centerY: rect.minY + line / 2, width: rect.width)
        placeholder.isHidden = typed
        word.set(failure, font: Fonts.data, color: tokens[.textDim], alignment: .right, scale: scale)
        word.place(x: box.maxX - inset.width - wordWidth, centerY: rect.maxY - line / 2, width: wordWidth)
        word.isHidden = failure.isEmpty
        return box
    }

    /// The typed text's height at `width`, from one line to `Page.fieldLines`.
    private func fieldHeight(width: CGFloat, line: CGFloat) -> CGFloat {
        guard width > 0, let manager = field.layoutManager, let container = field.textContainer else { return line }
        container.containerSize = NSSize(width: width, height: .greatestFiniteMagnitude)
        manager.ensureLayout(for: container)
        let used = manager.usedRect(for: container).height.rounded(.up)
        return min(max(used, line), CGFloat(Page.fieldLines) * line)
    }

    /// The text view fills its scroll view's width and grows with its text, at least as tall as the scroll view, so a
    /// click anywhere in it places the caret.
    private func size(_ text: NSTextView, in scroll: NSScrollView) {
        let visible = scroll.contentSize
        text.minSize = NSSize(width: 0, height: visible.height)
        text.frame = CGRect(x: 0, y: 0, width: visible.width, height: max(text.frame.height, visible.height))
        text.textContainer?.containerSize = NSSize(width: visible.width, height: .greatestFiniteMagnitude)
        text.sizeToFit()
    }

    private var metaText: String {
        guard let agent else { return "" }
        let age = GrokSidebarHeader.age(of: agent, now: now())
        return [bot?.name ?? "Cloud", GrokSidebarHeader.word(state), age].joined(separator: " \u{B7} ")
    }

    private var replyAttributes: [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = Page.replyLineSpacing
        return [.font: Fonts.name, .foregroundColor: palette.tokens.nsColor(.text), .paragraphStyle: paragraph]
    }

    /// The branch the run pushed and its PR, without the scheme.
    static func branchLine(_ run: GrokRun) -> String {
        let pull = run.prURL.map { url in
            var text = url.absoluteString
            for scheme in ["https://", "http://"] where text.hasPrefix(scheme) { text.removeFirst(scheme.count) }
            return text
        }
        return [run.branch, pull].compactMap(\.self).filter { !$0.isEmpty }.joined(separator: " \u{B7} ")
    }

    // MARK: Pointer

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if let action = action(at: point) {
            pressed = action
        } else if fieldBox.frame.contains(point), field.isEditable {
            // The box's padding is the field's too.
            window?.makeFirstResponder(field)
        } else {
            super.mouseDown(with: event)
        }
    }

    override func mouseUp(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        defer { pressed = nil }
        if let pressed, action(at: point) == pressed { open(pressed) } else { super.mouseUp(with: event) }
    }

    override func resetCursorRects() {
        for rect in actionRects.values { addCursorRect(rect, cursor: .pointingHand) }
    }

    // MARK: VoiceOver

    override func isAccessibilityElement() -> Bool { false }

    override func accessibilityRole() -> NSAccessibility.Role? { .group }

    /// The page in reading order: its lines as text, its actions as buttons, the reply, the branch line, the field and
    /// why a send failed.
    override func accessibilityChildren() -> [Any]? { elements }

    private func describe() {
        var made: [Any] = []
        var words: [String] = []
        func line(_ layer: TextLayer) {
            guard !layer.isHidden, let text = layer.string as? String, !text.isEmpty else { return }
            let element = PageElement(in: self, rect: layer.frame)
            element.setAccessibilityRole(.staticText)
            element.setAccessibilityValue(text)
            element.setAccessibilityParent(self)
            made.append(element)
            words.append(text)
        }
        line(empty)
        line(title)
        line(meta)
        for action in shownActions {
            guard let rect = actionRects[action] else { continue }
            let label = action == .web ? Self.openWeb : Self.openPR
            let element = PageElement(in: self, rect: rect) { [weak self] in
                self?.open(action)
                return self != nil
            }
            element.setAccessibilityRole(.button)
            element.setAccessibilityLabel(label)
            element.setAccessibilityParent(self)
            made.append(element)
            words.append(label)
        }
        if !replyScroll.isHidden { made.append(replyScroll) }
        line(branch)
        made.append(fieldScroll)
        line(word)
        elements = made
        if words != described {
            described = words
            NSAccessibility.post(element: self, notification: .layoutChanged)
        }
    }
}

/// The page's one field: Cmd-Return sends, and Return starts a new line, as in a message.
final class GrokField: NSTextView {
    var onCommit: () -> Void = {}

    static func isCommit(_ event: NSEvent) -> Bool {
        event.type == .keyDown && (event.keyCode == 36 || event.keyCode == 76)
            && event.modifierFlags.intersection([.command, .control, .option, .shift]) == .command
    }

    /// The menu bar hears Cmd-Return before the field does, so the field takes it here while it holds the keys.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard Self.isCommit(event), window?.firstResponder === self else { return super.performKeyEquivalent(with: event) }
        commit(event)
        return true
    }

    override func keyDown(with event: NSEvent) {
        if Self.isCommit(event) { commit(event) } else { super.keyDown(with: event) }
    }

    /// A held Cmd-Return repeats, and a repeat that sent would bill a run the owner never asked for.
    private func commit(_ event: NSEvent) {
        if !event.isARepeat { onCommit() }
    }
}
