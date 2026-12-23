import AppKit
import PliDesign
import PliProtocol
import PliState
import QuartzCore

/// The Grok room's sidebar header (SPEC 11.16), where a room of frames lists its frames: a Bots label over
/// the bots as folder rows, each with its mark, its role and a count of its agents, then a Cloud label over the agents
/// no bot started. With no bots named, Cloud stands alone. A closed bot rolls its agents' marks up as a closed folder
/// does, and an open one lists them under it, indented as members are. An agent row is two lines, as a frame row is,
/// and the chosen one takes the band an active frame takes.
@MainActor
final class GrokSidebarHeader: RoomContentHeader {
    enum Item: Equatable {
        /// A count of 0 draws no pill.
        case label(String, count: Int)
        /// Why the last read failed, under the Cloud label.
        case failure(String)
        /// A closed bot with agents carries their most urgent mark, an open or empty one none.
        case bot(GrokBot, count: Int, mark: Mark?)
        case agent(GrokAgent, state: AgentState, indented: Bool)
    }

    enum Target: Equatable {
        case bot(String)
        case agent(String)
    }

    /// A bot's mark sits 16 pt square where a frame's mark starts, drawn from its 32 unit box.
    static let markSize: CGFloat = 16

    var list: GrokList? {
        didSet {
            guard list != oldValue else { return }
            // An agent archived elsewhere takes its page with it.
            if let chosen, list?.agents.contains(where: { $0.id == chosen }) != true {
                self.chosen = nil
                onChoose(nil)
            } else {
                changed()
            }
        }
    }
    var failure: GrokFailure? {
        didSet { if failure != oldValue { changed() } }
    }
    /// The agent whose page shows, by id.
    var chosen: String? {
        didSet { if chosen != oldValue { changed() } }
    }
    /// The bots in Grok Bot's order, as the build or the person names them.
    var bots: [GrokBot] = [] {
        didSet { if bots != oldValue { changed() } }
    }
    /// The open bots, by key. Every bot starts closed.
    var open: Set<String> = [] {
        didSet { if open != oldValue { changed() } }
    }
    var onChoose: (GrokAgent?) -> Void = { _ in }
    /// What it draws changed, so the sidebar lays it out again.
    var onChange: () -> Void = {}
    let accessibility = GrokHeaderAccessibilityView()
    var accessibilityView: NSView { accessibility }
    let seen: GrokSeen

    let rowHost = QuietLayer()
    /// The rows on screen, top to bottom.
    private(set) var rows: [GrokSidebarRow] = []
    /// Every row by what it shows, so a mark that changes state changes in place.
    private var pool: [String: GrokSidebarRow] = [:]
    private(set) var frame: CGRect = .zero
    private weak var host: CALayer?
    private let now: () -> Date
    /// The VoiceOver elements, kept until what they describe changes, and the view they were made for.
    private var elements: [Any] = []
    private weak var elementsView: NSView?

    init(seen: GrokSeen = GrokSeen(), now: @escaping () -> Date = Date.init, bots: [GrokBot] = []) {
        self.seen = seen
        self.now = now
        self.bots = bots
        accessibility.header = self
    }

    /// The seen runs changed under it, so the marks and words it drew may be stale.
    func seenChanged() { changed() }

    func state(of agent: GrokAgent) -> AgentState {
        agent.state(seen: agent.run.map { seen.isSeen($0.id) } ?? false)
    }

    /// The bots in Grok Bot's order, each followed by its agents when open, then Cloud and its agents. Agents run newest
    /// first.
    var items: [Item] {
        var members: [String: [GrokAgent]] = [:]
        var cloud: [GrokAgent] = []
        for agent in (list?.agents ?? []).sorted(by: { $0.createdAt > $1.createdAt }) {
            if let bot = agent.bot(in: bots) { members[bot.key, default: []].append(agent) } else { cloud.append(agent) }
        }
        var items: [Item] = bots.isEmpty ? [] : [.label("Bots", count: 0)]
        for bot in bots {
            let agents = members[bot.key] ?? []
            let isOpen = open.contains(bot.key)
            items.append(.bot(bot, count: agents.count, mark: isOpen ? nil : FramesList.rollUp(agents.map { Mark(state(of: $0)) })))
            if isOpen { items += agents.map { .agent($0, state: state(of: $0), indented: true) } }
        }
        items.append(.label("Cloud", count: cloud.count))
        if let failure { items.append(.failure(Self.word(failure))) }
        items += cloud.map { .agent($0, state: state(of: $0), indented: false) }
        return items
    }

    /// Each row reaches the card's row inset, past the header's padding, as a frame row does.
    func frames(in frame: CGRect) -> [CGRect] { Self.frames(of: items, in: frame) }

    func height(width: CGFloat) -> CGFloat {
        Self.frames(of: items, in: CGRect(x: 0, y: 0, width: width, height: 0)).last?.maxY ?? 0
    }

    func target(at point: CGPoint, in frame: CGRect) -> Target? {
        for (item, rect) in zip(items, frames(in: frame)) where rect.contains(point) {
            switch item {
            case .bot(let bot, _, _): return .bot(bot.key)
            case .agent(let agent, _, _): return .agent(agent.id)
            case .label, .failure: return nil
            }
        }
        return nil
    }

    /// Returns whether the click landed on a bot or an agent.
    func click(at point: CGPoint, in frame: CGRect) -> Bool {
        guard let target = target(at: point, in: frame) else { return false }
        choose(target)
        return true
    }

    /// A bot opens or closes. The agent already shown does nothing.
    func choose(_ target: Target) {
        switch target {
        case .bot(let key):
            if open.contains(key) { open.remove(key) } else { open.insert(key) }
        case .agent(let id):
            guard id != chosen, let agent = list?.agents.first(where: { $0.id == id }) else { return }
            chosen = id
            onChoose(agent)
        }
    }

    func layout(in frame: CGRect, palette: Appearance, scale: CGFloat, into layer: CALayer) {
        if host !== layer {
            detach()
            host = layer
            layer.addSublayer(rowHost)
        }
        if frame != self.frame { elementsView = nil }
        self.frame = frame
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let items = self.items, now = self.now()
        var shown: [GrokSidebarRow] = []
        for (item, rect) in zip(items, Self.frames(of: items, in: frame)) {
            let key = Self.key(of: item)
            let row = pool[key] ?? GrokSidebarRow()
            if pool[key] == nil {
                pool[key] = row
                rowHost.addSublayer(row)
            }
            row.frame = rect
            var chosen = false
            if case .agent(let agent, _, _) = item { chosen = agent.id == self.chosen }
            row.update(item, chosen: chosen, bots: bots, size: rect.size, palette: palette, scale: scale, now: now)
            shown.append(row)
        }
        let live = Set(items.map(Self.key))
        for (key, row) in pool where !live.contains(key) {
            row.removeFromSuperlayer()
            pool[key] = nil
        }
        rows = shown
    }

    /// Takes everything it drew off the sidebar, as when another room shows.
    func detach() {
        rowHost.removeFromSuperlayer()
        accessibility.removeFromSuperview()
        host = nil
    }

    /// The rows together, in the body's coordinates.
    func band(in frame: CGRect) -> CGRect {
        let frames = self.frames(in: frame)
        return frames.dropFirst().reduce(frames.first ?? .zero) { $0.union($1) }
    }

    private func changed() {
        elementsView = nil
        accessibility.update()
        onChange()
    }

    // MARK: Words

    /// A read that failed for any other reason is still a read, so it never says Not sent.
    static func word(_ failure: GrokFailure) -> String {
        if case .failed = failure { return "Not read" }
        return failure.word
    }

    static func word(_ state: AgentState) -> String {
        switch state {
        case .working: "working"
        case .done(seen: false): "needs you"
        case .done(seen: true): "done"
        case .error: "failed"
        default: "idle"
        }
    }

    /// An agent row's second line: its repository and its state.
    static func detail(_ agent: GrokAgent, state: AgentState) -> String {
        [agent.repositoryName ?? "no repo", word(state)].joined(separator: " \u{B7} ")
    }

    /// Since the agent or its run last changed.
    static func age(of agent: GrokAgent, now: Date) -> String {
        age(now.timeIntervalSince(max(agent.updatedAt, agent.run?.updatedAt ?? agent.updatedAt)))
    }

    /// Ages in minutes under an hour, hours under a day, then days. A run under a minute old reads 1m.
    static func age(_ seconds: TimeInterval) -> String {
        let minutes = max(1, Int(seconds / 60))
        if minutes < 60 { return "\(minutes)m" }
        if minutes < 24 * 60 { return "\(minutes / 60)h" }
        return "\(minutes / (24 * 60))d"
    }

    // MARK: Geometry

    /// Laid out as the sidebar lays out folders and frames (SidebarLayout): a bot is a folder row, an agent a frame
    /// row, a label the Frames label's line, and a failure a line as tall under its label.
    private static func frames(of items: [Item], in frame: CGRect) -> [CGRect] {
        let inset = Metrics.Sidebar.padding - Metrics.Sidebar.rowInset
        var y = frame.minY
        var previous: Item?
        var frames: [CGRect] = []
        for item in items {
            y += gap(before: item, after: previous)
            frames.append(CGRect(x: frame.minX - inset, y: y, width: frame.width + 2 * inset, height: height(of: item)))
            y += pitch(of: item)
            previous = item
        }
        return frames
    }

    private static func height(of item: Item) -> CGFloat {
        switch item {
        case .label, .failure: Metrics.Sidebar.labelRow
        case .bot: Metrics.Sidebar.folderRow
        case .agent: Metrics.Sidebar.leafRow
        }
    }

    private static func pitch(of item: Item) -> CGFloat {
        switch item {
        case .label, .failure: Metrics.Sidebar.labelRow
        case .bot: Metrics.Sidebar.folderRow + Metrics.Sidebar.folderTail
        case .agent: Metrics.Sidebar.leafRowPitch
        }
    }

    /// A bot sits a group gap below what came before, as a folder does; its members follow at once. Cloud starts a
    /// section below the bots, as the loose frames do below the folders.
    private static func gap(before item: Item, after previous: Item?) -> CGFloat {
        guard let previous else { return 0 }
        switch (item, previous) {
        case (.label, _): return Metrics.Sidebar.sectionGap
        case (.bot, .label), (.agent(_, _, false), .label), (.agent(_, _, false), .failure): return Metrics.Sidebar.labelGap
        case (.bot, _): return Metrics.Sidebar.groupGap
        default: return 0
        }
    }

    private static func key(of item: Item) -> String {
        switch item {
        case .label(let text, _): "label.\(text)"
        case .failure: "failure"
        case .bot(let bot, _, _): "bot.\(bot.key)"
        case .agent(let agent, _, _): "agent.\(agent.id)"
        }
    }

    /// Each mark parsed once and scaled from its 32 unit box. A layer that draws one sits in the sidebar's flipped
    /// body, so the y-down path reads upright.
    static let markPaths: [GrokMark: CGPath] = {
        let scale = markSize / 32
        var paths: [GrokMark: CGPath] = [:]
        for mark in GrokMark.allCases {
            guard let path = try? SVGPath.path(mark.pathData) else { continue }
            paths[mark] = path.copy(using: [CGAffineTransform(scaleX: scale, y: scale)]) ?? path
        }
        return paths
    }()

    // MARK: VoiceOver

    /// The labels and the failure as text, each bot as a button that discloses its agents, and each agent as a button
    /// whose value is its second line and age. They are made again only when what they describe or their place changes.
    func accessibilityElements(in view: NSView) -> [Any] {
        if elementsView === view { return elements }
        elements = makeElements(in: view)
        elementsView = view
        return elements
    }

    private func makeElements(in view: NSView) -> [Any] {
        let band = self.band(in: frame), now = self.now()
        return zip(items, frames(in: frame)).map { item, rect -> NSAccessibilityElement in
            let element: NSAccessibilityElement
            switch item {
            case .label(let text, let count):
                element = NSAccessibilityElement()
                element.setAccessibilityRole(.staticText)
                element.setAccessibilityValue(count > 0 ? "\(text), \(count)" : text)
            case .failure(let word):
                element = NSAccessibilityElement()
                element.setAccessibilityRole(.staticText)
                element.setAccessibilityValue(word)
            case .bot(let bot, let count, _):
                element = PageElement { [weak self] in
                    self?.choose(.bot(bot.key))
                    return self != nil
                }
                element.setAccessibilityRole(.button)
                element.setAccessibilityLabel("\(bot.name), \(bot.role)")
                element.setAccessibilityValue("\(count)")
                element.setAccessibilityExpanded(open.contains(bot.key))
            case .agent(let agent, let state, _):
                element = PageElement { [weak self] in
                    self?.choose(.agent(agent.id))
                    return self != nil
                }
                element.setAccessibilityRole(.button)
                element.setAccessibilityLabel(agent.task(in: bots))
                element.setAccessibilityValue("\(Self.detail(agent, state: state)), \(Self.age(of: agent, now: now))")
                element.setAccessibilitySelected(agent.id == chosen)
            }
            element.setAccessibilityParent(view)
            element.setAccessibilityFrameInParentSpace(rect.offsetBy(dx: -band.minX, dy: -band.minY))
            return element
        }
    }
}

/// One row of the Grok header: a label, a failure line, a bot or an agent, laid out by what it holds. Parts a row does
/// not use stay hidden.
final class GrokSidebarRow: QuietLayer {
    let fill = QuietLayer()
    let icon = QuietShapeLayer()
    let title = TextLayer()
    let role = TextLayer()
    let detail = TextLayer()
    let age = TextLayer()
    let pill = QuietLayer()
    let count = TextLayer()
    private(set) var mark: MarkLayer?

    override init() {
        super.init()
        fill.cornerRadius = Metrics.Sidebar.rowRadius
        fill.cornerCurve = .continuous
        pill.cornerRadius = Metrics.CountPill.radius
        pill.cornerCurve = .continuous
        icon.fillRule = .evenOdd
        for layer in [fill, icon, pill, title, role, detail, age, count] { addSublayer(layer) }
    }

    override init(layer: Any) {
        super.init(layer: layer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    /// The card's padding as a row sees it: the row sits `rowInset` in from the card's side.
    private var inset: CGFloat { Metrics.Sidebar.padding - Metrics.Sidebar.rowInset }

    @MainActor
    func update(
        _ item: GrokSidebarHeader.Item, chosen: Bool, bots: [GrokBot], size: CGSize, palette: Appearance, scale: CGFloat, now: Date
    ) {
        let tokens = palette.tokens
        for layer in [fill, icon, pill, count, role, detail, age] as [CALayer] { layer.isHidden = true }
        fill.frame = CGRect(origin: .zero, size: size)
        var markState: (Mark, CGPoint)?
        switch item {
        case .label(let text, let total):
            let width = SidebarText.width(text, font: Fonts.label, kern: Fonts.labelKern)
            title.set(text, font: Fonts.label, color: tokens[.textFaint], kern: Fonts.labelKern, scale: scale)
            title.place(x: inset, centerY: size.height / 2, width: width)
            if total > 0 { showPill("\(total)", x: inset + width + Metrics.Sidebar.pillGap, centerY: size.height / 2, tokens: tokens, scale: scale) }
        case .failure(let word):
            title.set(word, font: Fonts.data, color: tokens[.textFaint], scale: scale)
            title.place(x: inset, centerY: size.height / 2, width: size.width - 2 * inset)
        case .bot(let bot, let total, let rolled):
            drawBot(bot, total: total, rolled: rolled, size: size, tokens: tokens, scale: scale, markState: &markState)
        case .agent(let agent, let state, let indented):
            drawAgent(
                agent, task: agent.task(in: bots), state: state, indented: indented, chosen: chosen, size: size, tokens: tokens, scale: scale,
                now: now)
            let left = inset + (indented ? Metrics.Sidebar.memberIndent : 0)
            markState = (Mark(state), CGPoint(x: left + Metrics.Mark.diameter / 2, y: Metrics.Sidebar.firstLine))
        }
        if let (state, point) = markState {
            let layer = mark ?? MarkLayer(mark: state)
            if mark == nil {
                mark = layer
                addSublayer(layer)
            }
            layer.appearance = palette
            layer.setMark(state, animated: true)
            layer.isHidden = false
            layer.position = point
        } else {
            mark?.isHidden = true
        }
    }

    /// A folder row with the bot's mark before its name and its role after, in faint ink.
    @MainActor
    private func drawBot(
        _ bot: GrokBot, total: Int, rolled: Mark?, size: CGSize, tokens: AppearanceTokens, scale: CGFloat,
        markState: inout (Mark, CGPoint)?
    ) {
        let sidebar = Metrics.Sidebar.self
        let centerY = size.height / 2
        let box = GrokSidebarHeader.markSize
        icon.isHidden = false
        icon.frame = CGRect(x: inset, y: centerY - box / 2, width: box, height: box)
        icon.path = GrokSidebarHeader.markPaths[bot.mark]
        icon.fillColor = tokens[.textDim]
        icon.contentsScale = scale
        let nameX = inset + box + sidebar.nameGap
        let right = size.width - inset - (rolled == nil ? 0 : Metrics.Mark.diameter + sidebar.nameGap)
        let digits = "\(total)"
        let room = max(0, right - nameX - (total > 0 ? Self.pillWidth(digits) + sidebar.pillGap : 0))
        let nameWidth = min(SidebarText.width(bot.name, font: Fonts.name), room)
        let roleText = " \u{B7} \(bot.role)"
        let roleWidth = min(SidebarText.width(roleText, font: Fonts.name), room - nameWidth)
        title.set(bot.name, font: Fonts.name, color: tokens[.text], scale: scale)
        title.place(x: nameX, centerY: centerY, width: nameWidth)
        role.isHidden = roleWidth <= 0
        role.set(roleText, font: Fonts.name, color: tokens[.textFaint], scale: scale)
        role.place(x: nameX + nameWidth, centerY: centerY, width: roleWidth)
        if total > 0 {
            showPill(digits, x: nameX + nameWidth + max(0, roleWidth) + sidebar.pillGap, centerY: centerY, tokens: tokens, scale: scale)
        }
        if let rolled { markState = (rolled, CGPoint(x: size.width - inset - Metrics.Mark.diameter / 2, y: centerY)) }
    }

    /// A frame row's two lines: the task over its repository and state, the age where a frame's number sits. The chosen
    /// agent takes the active frame's fill and ink.
    @MainActor
    private func drawAgent(
        _ agent: GrokAgent, task: String, state: AgentState, indented: Bool, chosen: Bool, size: CGSize, tokens: AppearanceTokens,
        scale: CGFloat, now: Date
    ) {
        let sidebar = Metrics.Sidebar.self
        let textX = inset + (indented ? sidebar.memberIndent : 0) + Metrics.Mark.diameter + sidebar.markGap
        fill.isHidden = !chosen
        fill.backgroundColor = tokens[.surfaceRaised]
        let when = GrokSidebarHeader.age(of: agent, now: now)
        let ageWidth = SidebarText.width(when, font: Fonts.data)
        age.isHidden = false
        age.set(when, font: Fonts.data, color: tokens[chosen ? .accentText : .textFaint], alignment: .right, scale: scale)
        age.place(x: size.width - inset - ageWidth, centerY: sidebar.firstLine, width: ageWidth)
        title.set(task, font: Fonts.name, color: tokens[.text], scale: scale)
        title.place(x: textX, centerY: sidebar.firstLine, width: size.width - inset - ageWidth - sidebar.nameGap - textX)
        detail.isHidden = false
        detail.set(GrokSidebarHeader.detail(agent, state: state), font: Fonts.data, color: tokens[chosen ? .textDim : .textFaint], scale: scale)
        detail.place(x: textX, centerY: sidebar.secondLine, width: size.width - inset - textX)
    }

    @MainActor
    private static func pillWidth(_ digits: String) -> CGFloat {
        max(Metrics.CountPill.size.width, SidebarText.width(digits, font: Fonts.data) + Metrics.CountPill.padding)
    }

    /// A folder's count pill.
    @MainActor
    private func showPill(_ digits: String, x: CGFloat, centerY: CGFloat, tokens: AppearanceTokens, scale: CGFloat) {
        let size = CGSize(width: Self.pillWidth(digits), height: Metrics.CountPill.size.height)
        pill.isHidden = false
        pill.frame = CGRect(x: x, y: centerY - size.height / 2, width: size.width, height: size.height)
        pill.backgroundColor = tokens[.surfaceRaised]
        count.isHidden = false
        count.set(digits, font: Fonts.data, color: tokens[.textDim], alignment: .center, scale: scale)
        count.place(x: x, centerY: centerY, width: size.width)
    }
}

/// The header for VoiceOver. It draws nothing and lets every click through to the list, which routes it.
final class GrokHeaderAccessibilityView: NSView {
    weak var header: GrokSidebarHeader?

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func isAccessibilityElement() -> Bool { false }
    override func accessibilityRole() -> NSAccessibility.Role? { .group }

    override func accessibilityChildren() -> [Any]? { header?.accessibilityElements(in: self) }

    /// The header makes its elements again when they change, so a change only needs VoiceOver told.
    func update() {
        NSAccessibility.post(element: self, notification: .layoutChanged)
    }
}
