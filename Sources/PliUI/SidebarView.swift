import AppKit
import PliDesign
import PliState

/// The sidebar's place in the window (SPEC 11): a card in the layout's sidebar rect holding the room switch and the
/// shown room's frames, with the owner's logo on a plate at its foot where SPEC 11.4 sets it. The
/// plate is the card's own foot, in the opposite palette, and the logo sits at its optical center at a fixed size.
/// The list scrolls above the plate and stops short of it. The whole plate is a button that opens settings (SPEC 11.5).
///
/// Everything it shows is layers in the card, so a capture draws it with the card. A view over the list takes the
/// pointer and the keys. It stays empty until the app connects it to its sessions with ``connect(host:lifts:commands:)``.
@MainActor
public final class SidebarView: NSView {
    public let cardView = CardView(frame: .zero)
    let plate = WordmarkPlate()
    public var wordmark: WordmarkLayer { plate.wordmark }
    let wordmarkButton = WordmarkButton()
    let list = SidebarListView()
    let listLayer = SidebarLayer()
    /// The usage gauges above the plate (SPEC 11.12). They stay out of the card until the app hands in a state.
    let gauges = UsageGauges()
    /// A click on the gauges opens the usage card (SPEC 11.14); hovering steps the container's fill.
    let usageButton = UsageButton()
    private(set) var usage: UsageMonitor.State?
    var now: () -> Date = Date.init
    private(set) var controller: SidebarController?
    /// The registry the sidebar's commands live in, for a navigator that runs one.
    private(set) weak var commands: CommandRegistry?
    /// How rooms show (SPEC 11.13). The switch unless the app gives another.
    var navigator: RoomNavigator = SwitchNavigator() {
        didSet {
            if oldValue !== navigator { oldValue.detach() }
            navigator.attach(to: self)
            controller?.navigator = navigator
            render()
        }
    }
    private var performObservation: Observation?
    /// What the drawer behind the plate shows, once a build installs one.
    private(set) var drawer: SidebarDrawerContent?
    let drawerPull = SidebarDrawerPull()
    /// The drawer's one mark at rest: a short bar on the plate's top edge. Nil without a drawer.
    private(set) var drawerLip: CALayer?
    /// Holds the panel and cuts it off a little below the plate's top, so its foot never shows past the card.
    let drawerClip = QuietLayer()
    let drawerPanel = QuietLayer()
    let drawerView = SidebarDrawerView()
    var reducesMotion: () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    private var drawerRoom: SidebarChoice?
    /// The room names the room keys were last titled with.
    private var roomTitles: [String] = []

    /// The palette it draws in. NSView's own `appearance` is AppKit's.
    public var palette: Appearance = .graphite {
        didSet {
            guard palette != oldValue else { return }
            cardView.card.appearance = palette
            plate.palette = palette
            layoutDrawer()
            wordmarkButton.palette = palette
            controller?.palette = palette
            renderGauges()
        }
    }

    public override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        addSubview(cardView)
        addSubview(list)
        addSubview(wordmarkButton)
        addSubview(usageButton)
        usageButton.onHighlight = { [weak self] _ in self?.renderGauges() }
        wordmarkButton.onHighlight = { [weak self] on in self?.plate.isHighlighted = on }
        wordmarkButton.returnFocus = { [weak self] in self?.returnFocusToFrame() }
        wordmarkButton.onActivate = { [weak self] in
            self?.wordmark.stopRun()
            self?.navigator.plateActivated()
        }
        wordmark.reducesMotion = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
        list.onTab = { [weak self] in self?.focusWordmark() }
        cardView.card.content.addSublayer(listLayer)
        cardView.card.content.addSublayer(gauges)
        cardView.card.content.addSublayer(drawerClip)
        drawerClip.masksToBounds = true
        drawerClip.addSublayer(drawerPanel)
        drawerPanel.anchorPoint = CGPoint(x: 0.5, y: 0)
        drawerPanel.isHidden = true
        drawerView.isHidden = true
        drawerView.pull = drawerPull
        addSubview(drawerView)
        drawerPull.moved = { [weak self] rise, spring in
            guard let self else { return }
            self.placeDrawer(rise: rise, spring: self.reducesMotion() ? nil : spring)
        }
        drawerPull.willOpen = { [weak self] in self?.drawer?.willOpen() }
        list.drawerPull = drawerPull
        list.drawerCovers = { [weak self] point in
            guard let self, !drawerView.isHidden else { return false }
            return drawerView.frame.contains(convert(point, from: nil))
        }
        drawerView.onEnter = { [weak self] in self?.controller?.clearHover() }
        gauges.isHidden = true
        usageButton.isHidden = true
        cardView.card.steadyContent.addSublayer(plate)
        needsLayout = true
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { nil }

    public override var isFlipped: Bool { true }

    /// Inside the card's padding, from the top down to the clearance above the gauges, or above the plate without them,
    /// so the list never runs under either.
    public var listArea: CGRect {
        let padding = Metrics.Sidebar.padding
        let bottom = footTop - Metrics.Wordmark.clearance
        return CGRect(x: padding, y: padding, width: max(0, bounds.width - 2 * padding), height: max(0, bottom - padding))
    }

    /// Where the list shows: the card's whole width, so a row's fill reaches its inset, and the list area's height.
    var listClip: CGRect {
        CGRect(x: 0, y: listArea.minY, width: bounds.width, height: listArea.height)
    }

    /// The plate, counted down from the sidebar's top.
    var plateRect: CGRect { WordmarkPlate.rect(in: bounds.size, scale: backingScale) }

    /// The dials' band across the card, the plate's clearance above it, or nil while they are out of the card.
    var gaugesRect: CGRect? {
        guard usage != nil, let height = UsageGauges.height(cardWidth: bounds.width) else { return nil }
        return CGRect(x: 0, y: plateRect.minY - Metrics.Wordmark.clearance - height, width: bounds.width, height: height)
    }

    private var footTop: CGFloat { gaugesRect?.minY ?? plateRect.minY }

    /// The app's usage reading. The first one brings the gauges into the card and moves the list's foot up.
    func showUsage(_ state: UsageMonitor.State) {
        let before = gaugesRect
        usage = state
        if gaugesRect != before { needsLayout = true }
        renderGauges()
    }

    /// The dials' needles swing up from the scale's start on `spring`, as a room arrives. It only arms the sweep: the
    /// gauges still hold the room just left, so the arriving room's own reading, drawn next, plays it.
    func sweepGauges(on spring: Spring) {
        gauges.sweep(on: spring)
    }

    private func renderGauges() {
        guard let rect = gaugesRect, let usage else {
            gauges.isHidden = true
            usageButton.isHidden = true
            return
        }
        gauges.isHidden = false
        gauges.frame = rect
        usageButton.isHidden = false
        usageButton.frame = rect
        gauges.draw(
            usage, now: now(), width: rect.width, tokens: palette.opposite.tokens, dark: palette.opposite.isDark, hovered: usageButton.isHovered,
            type: .standard, scale: backingScale)
    }

    /// A capture draws at its own scale, not the screen's.
    var scaleOverride: CGFloat? {
        didSet { if scaleOverride != oldValue { needsLayout = true } }
    }

    /// Connects the sidebar to the sessions it lists. `lifts` is the canvas, which a folder row lifts the frames of, and
    /// `commands` takes the sidebar's commands.
    func connect(host: any SidebarHost, lifts: (any LiftCoordinator)?, commands: CommandRegistry?) {
        self.commands = commands
        navigator.attach(to: self)
        let controller = SidebarController(host: host, lifts: lifts)
        controller.navigator = navigator
        controller.palette = palette
        controller.scale = backingScale
        controller.onChange = { [weak self] in self?.render() }
        controller.returnFocus = { [weak self] in self?.returnFocusToFrame() }
        controller.editedText = { [weak list] in list?.editedText }
        controller.chooseFolder = { [weak self] choices, done in self?.pickFolder(choices, done) ?? done(nil) }
        list.controller = controller
        self.controller = controller
        controller.resize(width: bounds.width, clip: listClip)
        if let commands {
            SidebarCommands.register(in: commands, sidebar: self)
            roomTitles = RoomCatalog.rooms.map { controller.host.roomName($0.room) }
            // Whatever comes over the sidebar, or takes it away, puts a rename away without writing it and closes what
            // the navigator has open. A command that changes the active frame writes a rename first, as a click on
            // another row does.
            performObservation = commands.observePerforms { [weak self, weak controller] id in
                if Self.commitsRename.contains(id) {
                    controller?.commitOpenRename()
                } else if Self.endsRename.contains(id) {
                    controller?.cancelRename()
                    self?.navigator.dismiss()
                    self?.drawerPull.close()
                }
            }
        }
    }

    private static let commitsRename: Set<CommandID> =
        Set((1...9).map(CommandID.selectFrame)).union([.nextWaitingFrame, .previousFrame])

    private static let endsRename: Set<CommandID> = Set([
        .toggleSidebar, .switchSidebarView, .settings, .commandPalette, .quit, .quitAndEndSessions,
    ]).union((1...9).map(CommandID.selectRoom))

    public override func layout() {
        super.layout()
        cardView.frame = bounds
        list.frame = listClip
        plate.place(in: bounds.size, scale: backingScale)
        wordmarkButton.frame = plate.frame
        wordmarkButton.shape = plate.foot.path
        renderGauges()
        controller?.resize(width: bounds.width, clip: listClip)
        layoutDrawer()
    }

    private var backingScale: CGFloat { scaleOverride ?? window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2 }

    public override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        controller?.scale = backingScale
        needsLayout = true
    }

    private func render() {
        guard let controller else { return }
        listLayer.update(
            layout: controller.layout, list: controller.listRows, drawing: controller.drawing,
            clip: controller.clip, scroll: controller.scroll, navigator: navigator)
        list.sync(controller)
        if controller.choice != drawerRoom {
            drawerRoom = controller.choice
            drawerPull.close()
        }
        let titles = RoomCatalog.rooms.map { controller.host.roomName($0.room) }
        if let commands, titles != roomTitles {
            roomTitles = titles
            SidebarCommands.registerRooms(in: commands, sidebar: self)
        }
    }

    // MARK: Focus

    /// Cmd-L: the list takes keys, and Esc gives them back to the active frame.
    func focusList() {
        guard let controller, let window, !controller.host.sidebarHidden else { return }
        controller.prepareToFocus()
        list.allowsFocus = true
        window.makeFirstResponder(list)
    }

    /// Tab in the list moves to the wordmark, which Return or Space then presses.
    func focusWordmark() {
        guard let window else { return }
        controller?.hasKeyboardFocus = false
        wordmarkButton.allowsFocus = true
        window.makeFirstResponder(wordmarkButton)
    }

    /// The sidebar is leaving the window (Cmd-S): nothing stays hovered or lifted, and the list gives up the keys.
    func dismiss() {
        drawerPull.close()
        controller?.cancelRename()
        controller?.clearHover()
        list.allowsFocus = false
        wordmarkButton.allowsFocus = false
    }

    func returnFocusToFrame() {
        list.allowsFocus = false
        if let canvas = superview as? CanvasView {
            canvas.focusActiveLeaf()
        } else {
            window?.makeFirstResponder(window?.contentView)
        }
    }

    // MARK: Drawer

    /// Puts a drawer behind the plate, which the fingers raise by scrolling on past the list's end.
    func install(drawer content: SidebarDrawerContent) {
        drawer = content
        drawerView.content = content
        drawerPanel.addSublayer(content.layer)
        content.changed = { [weak self] in self?.layoutDrawer() }
        let lip = QuietLayer()
        cardView.card.content.insertSublayer(lip, below: drawerClip)
        drawerLip = lip
        layoutDrawer()
    }

    private static let drawerInset: CGFloat = 8
    /// How far the panel runs on behind the plate, so its foot never shows as it rises.
    private static let drawerFoot: CGFloat = 10
    private static let lipSize = CGSize(width: 28, height: 2)
    /// Where the drawer was last placed, so a layout that moves nothing leaves a spring in flight alone.
    private var drawerPlacedIn: CGRect?
    /// Counts the drawer's moves, so a move that ends after a later one began leaves the panel to the later one.
    private(set) var drawerMoves = 0

    private func layoutDrawer() {
        guard let drawer else { return }
        let tokens = palette.tokens
        let width = bounds.width - 2 * Self.drawerInset
        let plateTop = plateRect.minY
        drawerPull.height = min(drawer.openHeight(width: width), max(0, plateTop - bounds.minY - Self.drawerInset))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        drawer.layer.frame = CGRect(x: 0, y: 0, width: width, height: drawerPull.height)
        CATransaction.commit()
        drawer.layout(width: width, palette: palette, scale: backingScale)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        drawerLip?.frame = CGRect(
            x: (bounds.width - Self.lipSize.width) / 2, y: plateTop - Self.lipSize.height, width: Self.lipSize.width,
            height: Self.lipSize.height)
        drawerLip?.backgroundColor = tokens[.surfaceRaised]
        drawerLip?.cornerRadius = Self.lipSize.height / 2
        drawerLip?.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
        drawerClip.frame = CGRect(x: 0, y: 0, width: bounds.width, height: max(0, plateTop + Self.drawerFoot))
        drawerPanel.backgroundColor = tokens[.surfaceLifted]
        drawerPanel.borderColor = tokens[.hairline]
        drawerPanel.borderWidth = Metrics.hairline
        drawerPanel.cornerRadius = 10
        drawerPanel.cornerCurve = .continuous
        drawerPanel.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
        drawerPanel.shadowColor = NSColor.black.cgColor
        drawerPanel.shadowOpacity = 0.38
        drawerPanel.shadowRadius = 7
        drawerPanel.shadowOffset = CGSize(width: 0, height: -4)
        CATransaction.commit()
        let placedIn = CGRect(x: Self.drawerInset, y: plateTop, width: width, height: 0)
        if placedIn != drawerPlacedIn { placeDrawer(rise: drawerPull.rise, spring: nil) }
    }

    /// The panel's top rises `rise` above the plate's top, and its foot stays behind the plate.
    private func placeDrawer(rise: CGFloat, spring: Spring?) {
        let width = bounds.width - 2 * Self.drawerInset
        let top = plateRect.minY - rise
        drawerPlacedIn = CGRect(x: Self.drawerInset, y: plateRect.minY, width: width, height: 0)
        drawerMoves += 1
        let ticket = drawerMoves
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        drawerPanel.bounds.size.width = width
        drawerPanel.position.x = Self.drawerInset + width / 2
        if rise > 0 { drawerPanel.isHidden = false }
        CATransaction.setCompletionBlock { [weak self] in self?.drawerMoveEnded(ticket) }
        drawerPanel.move("position.y", to: top, spring: spring)
        drawerPanel.move("bounds.size.height", to: rise + Self.drawerFoot, spring: spring)
        CATransaction.commit()
        if rise == 0, spring == nil { drawerPanel.isHidden = true }
        drawerView.contentOrigin = CGPoint(x: Self.drawerInset, y: top)
        drawerView.frame = CGRect(x: Self.drawerInset, y: top, width: width, height: rise)
        drawerView.isHidden = rise == 0
        if rise == 0 { drawer?.hover(at: nil) } else { controller?.clearHover() }
    }

    /// VoiceOver reads the open drawer after the frames and before the plate, and skips the dials it covers.
    public override func accessibilityChildren() -> [Any]? {
        var children = super.accessibilityChildren() ?? []
        guard drawerPull.isOpen else { return children }
        let drawn = (drawerView.accessibilityChildren() ?? []).map { $0 as AnyObject }
        let covered = drawerView.frame.contains(NSPoint(x: usageButton.frame.midX, y: usageButton.frame.midY))
        children.removeAll { child in
            let child = child as AnyObject
            return drawn.contains { $0 === child } || (covered && child === usageButton)
        }
        let plate = children.firstIndex { ($0 as AnyObject) === wordmarkButton } ?? children.endIndex
        children.insert(contentsOf: drawn as [Any], at: plate)
        return children
    }

    func drawerMoveEnded(_ ticket: Int) {
        guard ticket == drawerMoves, drawerPull.rise == 0 else { return }
        drawerPanel.isHidden = true
    }

    // MARK: Move to Folder

    /// The folders as a menu at the focused row, in the system's own menu.
    private func pickFolder(_ choices: [Folder], _ done: @escaping (FolderID?) -> Void) {
        let menu = NSMenu()
        for folder in choices {
            let item = NSMenuItem(title: folder.name, action: #selector(FolderChoice.choose(_:)), keyEquivalent: "")
            let choice = FolderChoice(folder.id, done)
            item.representedObject = choice
            item.target = choice
            menu.addItem(item)
        }
        var point = NSPoint(x: bounds.midX, y: listClip.minY)
        if let focused = controller?.focused, let rect = controller?.rect(of: focused), let controller {
            point = NSPoint(x: rect.minX + 24, y: rect.maxY - controller.scroll)
        }
        menu.popUp(positioning: nil, at: point, in: self)
        withExtendedLifetime(menu) {}
    }
}

/// Carries one folder choice from a menu item back to its caller.
@MainActor
private final class FolderChoice: NSObject {
    let id: FolderID
    let done: (FolderID?) -> Void

    init(_ id: FolderID, _ done: @escaping (FolderID?) -> Void) {
        self.id = id
        self.done = done
    }

    @objc func choose(_ sender: NSMenuItem) { done(id) }
}
