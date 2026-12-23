import AppKit
import os
import PliDesign
import PliLayout
import PliProtocol
import PliRender
import PliState
import PliTerminal

/// The window's one view: the dot grid, the sidebar and the leaves, laid out by the golden spiral from the session
/// manager's canvas order. It sends each leaf's grid to its session and routes keys and the mouse to the program
/// through ``LeafInput``.
///
/// A change to a leaf's place moves its card on the relayout spring, every layer of it on additive springs, so a move
/// in flight keeps its velocity (SPEC 12.1). While a transition runs, whether a live resize, the move into full
/// screen or one of those springs, leaves follow the layout but hold their last image, and each grid goes to its helper
/// once, when the transition ends (SPEC 12.4). A change that comes with the window's own size, and every change under
/// Reduce Motion, lands at once.
@MainActor
final class CanvasView: NSView, SessionObserver, LeafViewDelegate, LiftCoordinator {
    let manager: SessionManager
    let driver: FrameDriver?
    let appearanceModel: AppearanceModel
    var pointSize = Double(Typography.grid) {
        didSet {
            guard pointSize != oldValue else { return }
            metrics = nil
            relayout()
        }
    }
    var optionAsAlt: OptionAsAlt {
        get { input.optionAsAlt }
        set { input.optionAsAlt = newValue }
    }
    let input: LeafInput
    private(set) var leafViews: [SessionID: LeafView] = [:]
    private(set) var geometry: CanvasGeometry?
    let dotGrid = DotGridView(frame: .zero)
    let sidebar = SidebarView(frame: .zero)
    /// What shows in place of frames while a room that holds none is on screen: a view over the dot grid in the canvas's
    /// rect, under the sidebar, the leaves and every overlay. While it shows, every leaf is hidden.
    private(set) var roomContent: NSView?
    /// Where the leaves would lay out, which the room content takes.
    private var contentRect: CGRect?
    private var cancelContentFade: (@MainActor () -> Void)?
    private var metrics: CellMetrics?
    /// The grid each leaf's helper, mirror and renderer last took.
    private var applied: [SessionID: TerminalSize] = [:]
    private var transitions = 0
    /// The surface size each leaf last asked to prepare, until its one-shot turn runs.
    private var preparing: [SessionID: (width: Int, height: Int)] = [:]
    /// Whether a relayout spring is running, until its one-shot wake ends it.
    private(set) var isMoving = false
    private var cancelMotionEnd: (@MainActor () -> Void)?
    /// The size of the area the leaves last laid out in. A move that comes with a new size is the window's own.
    private var laidOutArea: CGSize?
    private var windowIsKey = false
    private var selectionAnchor: (session: SessionID, cell: GridPoint)?
    private var scroll = ScrollAccumulator()
    private var layingOut = false
    private var layoutAgain = false
    private var appearanceObservation: Observation?
    let lifts: LiftTracker
    /// Asks whether the person turned on Reduce Motion, under which every move and lift lands at once.
    private let reducesMotion: () -> Bool
    /// The one-shot wake that ends a relayout spring.
    private let timer: LiftTracker.Timer
    private let log = Logger(subsystem: "com.chasegobble.pli", category: "canvas")

    init(
        manager: SessionManager, driver: FrameDriver?, appearance: AppearanceModel,
        reducesMotion: @escaping () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion },
        timer: @escaping LiftTracker.Timer = LiftTracker.dispatchTimer
    ) {
        self.manager = manager
        self.driver = driver
        self.reducesMotion = reducesMotion
        self.timer = timer
        lifts = LiftTracker(timer: timer)
        appearanceModel = appearance
        input = LeafInput(
            terminal: { [weak manager] id in manager?.terminal(for: id) },
            send: { [weak manager] id, item in manager?.send(item, to: id) })
        super.init(frame: .zero)
        wantsLayer = true
        addSubview(dotGrid)
        addSubview(sidebar)
        driver?.terminal = { [weak manager] id in manager?.terminal(for: id) }
        manager.observer = self
        show(appearance.appearance)
        appearanceObservation = appearance.observe { [weak self] in self?.show($0) }
        lifts.onChange = { [weak self] lifted, previous in
            guard let self else { return }
            let animated = !self.reducesMotion()
            for id in lifted.symmetricDifference(previous) {
                self.leafViews[id]?.setLifted(lifted.contains(id), animated: animated)
            }
        }
    }

    var liftedSessions: Set<SessionID> { lifts.lifted }

    func lift(_ sessions: Set<SessionID>, from source: LiftSource) {
        lifts.lift(sessions, from: source)
    }

    func settle() {
        lifts.settle()
    }

    /// Recolors every part of the window at once. Nothing animates on an appearance change.
    private func show(_ appearance: Appearance) {
        let tokens = appearance.tokens
        layer?.backgroundColor = tokens[.bg]
        dotGrid.palette = appearance
        sidebar.palette = appearance
        for view in leafViews.values { view.palette = appearance }
        driver?.setTheme(RenderTheme(appearance))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    override func layout() {
        super.layout()
        dotGrid.frame = bounds
        relayout()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        dotGrid.backingScale = scale
        metrics = nil
        relayout()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil {
            dotGrid.backingScale = scale
            driver?.start(on: self)
        }
    }

    override func viewWillStartLiveResize() {
        super.viewWillStartLiveResize()
        beginTransition()
    }

    override func viewDidEndLiveResize() {
        super.viewDidEndLiveResize()
        endTransition()
    }

    var isInTransition: Bool { transitions > 0 || isMoving }

    /// Transitions nest. Grids wait until the last one ends.
    func beginTransition() {
        transitions += 1
    }

    func endTransition() {
        guard transitions > 0 else { return }
        transitions -= 1
        if transitions == 0 { relayout() }
    }

    /// The window became key or stopped being key, which moves the program's focus.
    func windowKeyChanged(_ isKey: Bool) {
        windowIsKey = isKey
        // A pointer outside the key window is never tracked, so a lift could miss its exit.
        if !isKey { settle() }
        updateFocus()
    }

    private var scale: CGFloat { window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2 }

    private func cellMetrics() -> CellMetrics? {
        if let metrics, metrics.scale == Double(scale), metrics.pointSize == pointSize { return metrics }
        do {
            metrics = try CellMetrics(pointSize: pointSize, scale: Double(scale))
        } catch {
            log.error("no cell metrics at \(self.pointSize) pt: \(String(describing: error), privacy: .public)")
            metrics = nil
        }
        return metrics
    }

    /// Lays the canvas out again. The cap goes to the manager first, since it decides which leaves are on canvas.
    func relayout() {
        guard !layingOut else {
            layoutAgain = true
            return
        }
        layingOut = true
        defer { layingOut = false }
        dotGrid.frame = bounds
        repeat {
            layoutAgain = false
            let area = Self.contentArea(
                bounds: bounds, safeArea: safeAreaInsets, fullScreen: window?.styleMask.contains(.fullScreen) == true)
            guard let metrics = cellMetrics() else { return }
            let cell = CellPixels(width: metrics.width, height: metrics.height, scale: scale)
            let showsSidebar = !manager.sidebarHidden
            manager.setCap(CanvasGeometry(window: area.size, cell: cell, sessions: [], showsSidebar: showsSidebar).cap)
            let next = CanvasGeometry(
                window: area.size, cell: cell, sessions: manager.canvas.onCanvas, showsSidebar: showsSidebar)
            apply(next, origin: area.origin, metrics: metrics, areaSize: area.size)
        } while layoutAgain
    }

    /// How many frames show their text on this display at the current text size. The canvas holds up to ten, and the
    /// frames past these are miniatures.
    var framesShowingText: Int {
        guard let metrics = cellMetrics() else { return 0 }
        let cell = CellPixels(width: metrics.width, height: metrics.height, scale: scale)
        let area = Self.contentArea(
            bounds: bounds, safeArea: safeAreaInsets, fullScreen: window?.styleMask.contains(.fullScreen) == true)
        return CanvasGeometry(window: area.size, cell: cell, sessions: [], showsSidebar: !manager.sidebarHidden).textCap
    }

    /// The part of the view the canvas may use. A window keeps clear of its titlebar. In full screen the
    /// titlebar is hidden and the system has already placed the content below the camera housing.
    static func contentArea(bounds: CGRect, safeArea: NSEdgeInsets, fullScreen: Bool) -> CGRect {
        let insets = fullScreen ? NSEdgeInsets() : safeArea
        return CGRect(
            x: bounds.minX + insets.left, y: bounds.minY + insets.top,
            width: max(0, bounds.width - insets.left - insets.right),
            height: max(0, bounds.height - insets.top - insets.bottom))
    }

    private func apply(_ next: CanvasGeometry, origin: CGPoint, metrics: CellMetrics, areaSize: CGSize) {
        let leaving = next.showsSidebar == false && geometry?.showsSidebar != false
        geometry = next
        let moves = movesOnSpring(next, origin: origin, areaSize: areaSize)
        placeSidebar(next.sidebar.offsetBy(dx: origin.x, dy: origin.y), shows: next.showsSidebar, onSpring: moves, leaving: leaving)
        laidOutArea = areaSize
        if moves { startMotion() }
        // The content takes its rect at once and lays itself out again on its own; no spring here carries it as well.
        contentRect = next.canvas.offsetBy(dx: origin.x, dy: origin.y)
        roomContent?.frame = contentRect ?? .zero
        // A card that is leaving stays in the tree until its slide ends, and one that has left is hidden outright.
        sidebar.isHidden = !next.showsSidebar && !isMoving
        let placed = Set(next.placements.map(\.session))
        for (id, view) in leafViews where !placed.contains(id) {
            view.removeFromSuperview()
            leafViews[id] = nil
            applied[id] = nil
            if manager.record(for: id) == nil { driver?.forget(id) } else { driver?.hide(id) }
        }
        driver?.dropImages(except: Set(manager.canvas.leaves))
        for placement in next.placements {
            let id = placement.session
            let existing = leafViews[id]
            let view = existing ?? makeLeafView(id)
            // Every layer of a leaf that was already here carries from where it was to where it now is.
            let snapshot = moves && existing != nil ? view.beginMove() : nil
            defer { if let snapshot { view.endMove(snapshot, spring: Motion.relayout) } }
            view.isHidden = roomContent != nil
            var leaf = placement.layout
            leaf.frame = leaf.frame.offsetBy(dx: origin.x, dy: origin.y)
            leaf.labelStrip = leaf.labelStrip.offsetBy(dx: origin.x, dy: origin.y)
            leaf.grid = leaf.grid.offsetBy(dx: origin.x, dy: origin.y)
            view.place(leaf)
            let active = placement.slot == 0
            view.isActiveLeaf = active
            view.strip.number = placement.slot + 1
            view.strip.isCompact = placement.isMiniature
            view.strip.form = placement.layout.label
            refreshStrip(id)
            if placement.isMiniature {
                lowerToMiniature(id, slot: placement.slot, view)
                continue
            }
            guard let size = placement.size, let pixels = placement.surfacePixels else { continue }
            driver?.fitPicture(id, in: view.surface, scale: scale)
            if driver?.hasRenderer(id) == true, isInTransition, let current = applied[id], current != size {
                driver?.place(id, in: view.surface, active: active)
                driver?.hold(id, anchor: anchor(id))
                if transitions == 0 { prepareSurface(id, width: pixels.width, height: pixels.height) }
                continue
            }
            do {
                try driver?.show(
                    id, in: view.surface, width: pixels.width, height: pixels.height, pointSize: metrics.pointSize,
                    scale: metrics.scale, active: active)
            } catch {
                log.error("a leaf has no renderer: \(String(describing: error), privacy: .public)")
            }
            // A leaf new to the canvas during a transition draws at its helper's size until the transition ends.
            guard !isInTransition else { continue }
            let resized = applied[id] != size
            let edge = anchor(id)
            applied[id] = size
            manager.setSize(size, for: id)
            if resized {
                driver?.resized(id, anchor: edge)
            } else {
                driver?.landed(id)
            }
        }
        driver?.keepNearestPictures(among: Set(next.placements.filter(\.isMiniature).map(\.session)))
        focusActiveLeaf()
    }

    /// A leaf that changes size on a move makes the surface for its new size one turn later, while the move runs, so the
    /// first frame at that size, once the move ends, finds it made and the GPU already holding it (SPEC 12.4). It runs
    /// in a turn of its own so the key that starts the move does not carry it, and a live resize never comes here,
    /// because it takes a new size on every frame.
    private func prepareSurface(_ id: SessionID, width: Int, height: Int) {
        let scheduled = preparing[id] != nil
        preparing[id] = (width, height)
        guard !scheduled else { return }
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                guard let self, let size = self.preparing.removeValue(forKey: id), self.isMoving else { return }
                self.driver?.prepare(id, width: size.width, height: size.height)
            }
        }
    }

    /// A miniature keeps its session running at its last text size, so nothing here resizes it, and draws nothing: its
    /// renderer is gone, and its last image stays in its card, scaled into the card's grid area by the compositor. A
    /// frame crossing the floor hands its image over as it is, and the image scales with the card on the relayout
    /// spring (SPEC 6.3 and 12.2).
    private func lowerToMiniature(_ id: SessionID, slot: Int, _ view: LeafView) {
        driver?.miniature(id, slot: slot, in: view.surface, scale: scale)
    }

    /// Hosts `content` in the canvas's rect at once, hiding every leaf, or with nil lets the content showing fade on the
    /// exit spring and then hides it, and the leaves show again.
    func showRoomContent(_ content: NSView?) {
        guard content !== roomContent else { return }
        if let old = roomContent { fadeAway(old) }
        roomContent = content
        if let content {
            cancelContentFade?()
            cancelContentFade = nil
            if content.superview !== self { addSubview(content, positioned: .above, relativeTo: dotGrid) }
            Self.setOpacity(of: content, to: 1, spring: nil)
            content.isHidden = false
            if let contentRect { content.frame = contentRect }
        }
        for view in leafViews.values { view.isHidden = content != nil }
        focusActiveLeaf()
    }

    private func fadeAway(_ view: NSView) {
        cancelContentFade?()
        cancelContentFade = nil
        guard window != nil, !reducesMotion() else {
            view.isHidden = true
            return
        }
        Self.setOpacity(of: view, to: 0, spring: Motion.exit)
        cancelContentFade = timer(Motion.exit.settlingDuration) { [weak self, weak view] in
            self?.cancelContentFade = nil
            guard let view else { return }
            view.isHidden = true
            Self.setOpacity(of: view, to: 1, spring: nil)
        }
    }

    /// The view's own alpha holds the model value, which AppKit keeps its layer at, and a spring on the layer carries it
    /// there from what showed; with no spring the change cuts.
    private static func setOpacity(of view: NSView, to value: CGFloat, spring: Spring?) {
        let old = view.alphaValue
        view.layer?.removeMoves("opacity")
        view.alphaValue = value
        guard let spring, old != value, let layer = view.layer else { return }
        let fade = spring.animation(keyPath: "opacity")
        fade.isAdditive = true
        fade.fromValue = NSNumber(value: Double(old - value))
        fade.toValue = NSNumber(value: 0)
        layer.add(fade, forKey: "pli.opacity.\(UUID().uuidString)")
    }

    /// Puts the sidebar's card where the layout rests it. A card that slides carries its own layer from where it was on
    /// the relayout spring with the frames, and one that is coming back is on screen from the first moment of its return.
    private func placeSidebar(_ frame: CGRect, shows: Bool, onSpring: Bool, leaving: Bool) {
        if leaving { sidebar.dismiss() }
        let carried = onSpring && sidebar.frame != frame ? sidebar.layer.map { GeometrySnapshot($0) } : nil
        if shows { sidebar.isHidden = false }
        sidebar.frame = frame
        sidebar.layoutSubtreeIfNeeded()
        carried?.animateChanges(spring: Motion.relayout)
    }

    /// Whether this layout moves leaves on the relayout spring: some leaf that was here changes its place, and nothing
    /// asks for it to land at once. A change that comes with a new window size is the window's own and follows the
    /// pointer or the system's transition, a live resize holds its leaves still, and Reduce Motion drops every move. The
    /// sidebar's card sliding in or out counts as a move, since the frames move with it.
    private func movesOnSpring(_ next: CanvasGeometry, origin: CGPoint, areaSize: CGSize) -> Bool {
        guard window != nil, transitions == 0, laidOutArea == areaSize, !reducesMotion() else { return false }
        if sidebar.frame != next.sidebar.offsetBy(dx: origin.x, dy: origin.y) { return true }
        return next.placements.contains { placement in
            guard let view = leafViews[placement.session] else { return false }
            return view.frame != placement.layout.frame.offsetBy(dx: origin.x, dy: origin.y)
        }
    }

    /// A move runs until its springs settle. Its one-shot wake ends the transition, which sends each moved leaf's grid
    /// to its helper once. A move that comes in flight puts the wake off until its own springs settle.
    private func startMotion() {
        cancelMotionEnd?()
        isMoving = true
        cancelMotionEnd = timer(Motion.relayout.settlingDuration) { [weak self] in
            guard let self else { return }
            self.cancelMotionEnd = nil
            self.isMoving = false
            self.relayout()
        }
    }

    /// The edge nearer the cursor, which a held image keeps while its leaf changes size.
    private func anchor(_ id: SessionID) -> FrameDriver.Anchor {
        guard let terminal = manager.terminal(for: id), terminal.rows > 0 else { return .top }
        return terminal.cursor.row * 2 >= terminal.rows ? .bottom : .top
    }

    private func makeLeafView(_ id: SessionID) -> LeafView {
        let view = LeafView(session: id)
        view.palette = appearanceModel.appearance
        view.setLifted(lifts.lifted.contains(id), animated: false)
        view.delegate = self
        addSubview(view)
        leafViews[id] = view
        return view
    }

    func focusActiveLeaf() {
        guard let window else { return }
        // A name being typed in the sidebar keeps its keys through a relayout (SPEC 11.1).
        guard !sidebar.list.isEditing else { return updateFocus() }
        if let active = manager.canvas.active, let view = leafViews[active] {
            if window.firstResponder !== view { window.makeFirstResponder(view) }
        } else if let content = roomContent, content.acceptsFirstResponder {
            // A room that holds no frames hands its keys to what it shows in their place. A field inside it that holds
            // them keeps them, so a relayout or the window coming back to the front leaves the caret where it was.
            let held = (window.firstResponder as? NSView)?.isDescendant(of: content) ?? false
            if !held { window.makeFirstResponder(content) }
        } else if window.firstResponder !== self {
            window.makeFirstResponder(self)
        }
        updateFocus()
    }

    /// The program in the leaf that takes keys hears that it has focus, and the one that loses them hears so.
    private func updateFocus() {
        manager.setFocus(windowIsKey ? (window?.firstResponder as? LeafView)?.session : nil)
    }

    /// The repository and the worktree, as "atlas / fix-ledger-totals", or the one name when both are the same folder. A
    /// frame the owner named reads the name alone (SPEC 8.5).
    private func label(_ id: SessionID) -> String {
        guard let record = manager.record(for: id) else { return "" }
        guard let summary = manager.sessionsModel[id] else { return record.name }
        return FrameLabel.text(
            repository: summary.repository, name: record.name, worktree: record.worktree, home: manager.environment.home)
    }

    private func refreshStrip(_ id: SessionID) {
        guard let view = leafViews[id] else { return }
        view.strip.name = label(id)
        view.strip.detail = manager.sessionsModel[id]?.detail
        view.strip.mark = manager.mark(for: id)
        let isMiniature = geometry?.placement(for: id)?.isMiniature == true
        view.miniatureLabel = isMiniature ? manager.sessionsModel[id]?.spokenName ?? view.strip.name : nil
        // A miniature shows its frame's last image, so the panel shows only on a frame drawn at full size.
        if !isMiniature, manager.record(for: id)?.extras[SessionManager.setupMark] == SessionManager.panelMark {
            view.showSetupPanel { NSWorkspace.shared.open($0) }
        } else {
            view.hideSetupPanel()
        }
    }

    func canvasDidChange() { relayout() }
    func sessionDidChange(_ id: SessionID) { refreshStrip(id) }
    func mirrorDidChange(_ id: SessionID) {
        driver?.mirrorChanged(id)
        driver?.output(id)
    }

    func mirrorDidUpdate(_ id: SessionID) { driver?.output(id) }

    func mirror(_ id: SessionID, didHoldRendering held: Bool) {
        driver?.renderHold(id, held: held)
    }

    func leafViewSendsAlt(_ view: LeafView, modifiers: KeyModifiers) -> Bool {
        input.sendsAlt(modifiers)
    }

    func leafView(_ view: LeafView, didPress key: KeyEvent) {
        let id = view.session
        if key.action == .press, key.key == .enter || key.key == .numpadEnter, needsRestart(id) {
            manager.restart(id)
            return
        }
        input.key(key, to: id)
        if key.action != .release, !key.key.isModifier { returnToLive(id) }
    }

    func leafView(_ view: LeafView, didCommit text: String) {
        if input.text(text, to: view.session) { returnToLive(view.session) }
    }

    func leafViewActivate(_ view: LeafView) {
        selectionAnchor = nil
        manager.activate(view.session)
    }

    func leafViewCursorRect(_ view: LeafView) -> NSRect {
        guard let terminal = manager.terminal(for: view.session), let mapper = mapper(for: view) else { return view.grid }
        let cursor = terminal.cursor
        return mapper.rect(column: cursor.column, row: cursor.row)
    }

    func leafViewCopy(_ view: LeafView) {
        guard let terminal = manager.terminal(for: view.session) else { return }
        if let text = try? terminal.selectionText(), !text.isEmpty {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
        } else if let event = NSApp.currentEvent, event.type == .keyDown {
            leafView(view, didPress: KeyTranslation.keyEvent(event, text: nil))
        }
    }

    func leafViewPaste(_ view: LeafView) {
        let id = view.session
        guard let text = NSPasteboard.general.string(forType: .string) else { return }
        switch input.paste(text, to: id) {
        case .sent: returnToLive(id)
        case .tooLarge: NSSound.beep()
        case .nothing: break
        }
    }

    func leafView(_ view: LeafView, mouse event: NSEvent, phase: MousePhase) {
        let id = view.session
        if phase == .down, manager.canvas.active != id {
            leafViewActivate(view)
            return
        }
        guard let terminal = manager.terminal(for: id), let mapper = mapper(for: view) else { return }
        let point = view.convert(event.locationInWindow, from: nil)
        if input.reportsMouse(for: id), !event.modifierFlags.contains(.shift) {
            report(event, phase: phase, at: point, mapper: mapper, id: id)
            return
        }
        switch (phase, event.type) {
        case (.down, .leftMouseDown):
            let cell = mapper.cell(point)
            selectionAnchor = cell.map { (id, $0) }
            if let cell, event.clickCount == 2 {
                _ = try? terminal.selectWord(at: cell)
            } else if let cell, event.clickCount >= 3 {
                _ = try? terminal.selectLine(at: cell)
            } else {
                terminal.clearSelection()
            }
            driver?.markDirty(id)
        case (.dragged, .leftMouseDragged):
            guard let anchor = selectionAnchor, anchor.session == id, let cell = mapper.cell(point) else { return }
            try? terminal.select(from: anchor.cell, to: cell)
            driver?.markDirty(id)
        case (.scrolled, _):
            let rowHeight = mapper.rect(column: 0, row: 0).height
            let rows = scroll.rows(delta: event.scrollingDeltaY, precise: event.hasPreciseScrollingDeltas, rowHeight: rowHeight)
            guard rows != 0 else { return }
            try? terminal.scrollViewport(.rows(-rows))
            driver?.markDirty(id)
        default:
            break
        }
    }

    private func report(_ event: NSEvent, phase: MousePhase, at point: CGPoint, mapper: GridMapper, id: SessionID) {
        guard let geometry = mapper.geometry else { return }
        let (x, y) = mapper.pixels(point)
        let modifiers = KeyTranslation.modifiers(event.modifierFlags)
        let reports: [MouseEvent]
        switch phase {
        case .scrolled:
            let rowHeight = mapper.rect(column: 0, row: 0).height
            let rows = scroll.rows(delta: event.scrollingDeltaY, precise: event.hasPreciseScrollingDeltas, rowHeight: rowHeight)
            let button: MouseButton = rows > 0 ? .wheelUp : .wheelDown
            reports = Array(repeating: MouseEvent(action: .press, button: button, modifiers: modifiers, x: x, y: y), count: min(abs(rows), 50))
        case .down, .up, .dragged, .moved:
            let button: MouseButton? = switch event.buttonNumber {
            case 0: .left
            case 1: .right
            case 2: .middle
            case 3: .back
            case 4: .forward
            default: nil
            }
            let action: MouseAction = phase == .down ? .press : (phase == .up ? .release : .motion)
            reports = [MouseEvent(
                action: action, button: phase == .moved ? nil : button, modifiers: modifiers, x: x, y: y,
                isAnyButtonPressed: NSEvent.pressedMouseButtons != 0)]
        }
        input.mouse(reports, geometry: geometry, to: id)
    }

    private func mapper(for view: LeafView) -> GridMapper? {
        guard let geometry, let placement = geometry.placement(for: view.session), let size = placement.size else { return nil }
        return GridMapper(grid: view.grid, cell: geometry.cell, columns: Int(size.columns), rows: Int(size.rows))
    }

    private func needsRestart(_ id: SessionID) -> Bool {
        switch manager.status(for: id) {
        case .exited?, .failed?: true
        default: false
        }
    }

    /// Typing returns a scrolled or selected leaf to the live screen, the way Ghostty does.
    private func returnToLive(_ id: SessionID) {
        guard let terminal = manager.terminal(for: id) else { return }
        var changed = false
        if terminal.hasSelection {
            terminal.clearSelection()
            changed = true
        }
        if !terminal.isViewportAtBottom {
            try? terminal.scrollViewport(.bottom)
            changed = true
        }
        if changed { driver?.markDirty(id) }
    }

    /// The helper refused a paste as unsafe for the program's live modes, and input to that leaf waits for this.
    /// With no window to ask in, the paste is dropped.
    func sessionAsksAboutUnsafePaste(_ id: SessionID) {
        guard let window else { return manager.answerUnsafePaste(id, allow: false) }
        let alert = NSAlert()
        alert.messageText = "This paste could run a command. Paste it anyway?"
        alert.addButton(withTitle: "Paste")
        alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: window) { [weak self] response in
            MainActor.assumeIsolated {
                let allow = response == .alertFirstButtonReturn
                self?.manager.answerUnsafePaste(id, allow: allow)
                if allow { self?.returnToLive(id) }
            }
        }
    }
}
