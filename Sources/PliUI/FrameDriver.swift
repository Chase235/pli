import AppKit
import os
import PliProtocol
import PliRender
import PliTerminal

/// Draws leaves on damage only, as SPEC 8.3 asks. One display link from the canvas view runs while some leaf is
/// dirty and pauses on the refresh after the last change. The active leaf may draw on every refresh, the others
/// on every other one, and nothing draws while pli cannot draw.
///
/// A leaf that moves holds its last image, and once its new size has gone to its helper it keeps holding until
/// the redraw lands (SPEC 12.3 and 12.4). A leaf that leaves the canvas keeps its last surface, volatile, for the few
/// that left most recently, and shows it on its return until its screen draws, or shows its card's ground when the
/// system took it or it was not kept (SPEC 6.3). A leaf under the text floor, a miniature, keeps no renderer and draws
/// nothing: its last image stays as the contents of one layer in its card, scaled down into the card's grid area, and
/// the compositor does the scaling (SPEC 8.5). Every wake here is one-shot and exists only while it is pending.
@MainActor
final class FrameDriver: NSObject {
    /// The edge a held image keeps while its leaf changes size, so the line with the cursor stays put.
    enum Anchor: Sendable {
        case top
        case bottom
    }

    private struct Picture {
        let layer: CALayer
        let pixels: (width: Int, height: Int)
        /// The slot of the frame that owns it, as of the last layout that placed it as a miniature.
        var slot: Int
    }

    /// Frames presented on each path since launch (SPEC 8.2).
    struct Frames: Hashable, Sendable {
        var cpu = 0
        var gpu = 0
    }

    /// How many off-canvas leaves keep their last surface. The canvas holds three, so these are the ones a swap or a
    /// jump is most likely to bring back, and the rest show their card's ground until they draw.
    static let heldLimit = 4


    /// How many miniatures keep their last image on screen, the same four surfaces as the leaves that left the canvas.
    /// The images kept are those of the miniatures in the lowest slots, which are the largest, and every miniature past
    /// them shows its card's ground. Each is a surface at the frame's last text size, and a displayed surface cannot be
    /// purged: at ten sessions each cost about 6.7 MB, and the footprint measurement set the limit (SPEC 6.3, 16.3).
    var pictureLimit = FrameDriver.heldLimit

    let renderer: Renderer
    var terminal: (SessionID) -> Terminal? = { _ in nil }
    var onPresent: ((SessionID) -> Void)?
    /// How long a program may hold a leaf's screen, for leaves made from now on.
    var renderHoldLimit: Duration = .seconds(1)
    /// The colors every leaf draws with. A new appearance reaches each leaf on its next refresh.
    private(set) var theme = RenderTheme(.graphite)
    private(set) var frames = Frames()
    private var pacer = FramePacer<SessionID>()
    private var leaves: [SessionID: LeafRenderer] = [:]
    /// The last surface of each leaf that left the canvas, with the order they left in, oldest first.
    private var held: [SessionID: HeldImage] = [:]
    private var heldOrder: [SessionID] = []
    private var link: CADisplayLink?
    /// The last image of each miniature: the layer that shows it, the surface's size in pixels and its frame's slot.
    private var pictures: [SessionID: Picture] = [:]
    /// Leaves that grew out of a miniature and wait for their grid to reach their helper before they draw, so the
    /// picture they grew from shows until their first draw at the new size.
    private var waiting: Set<SessionID> = []
    private var holdExpiry: [SessionID: DispatchWorkItem] = [:]
    private var gates: [SessionID: RevealGate] = [:]
    private var revealWakes: [SessionID: (wake: DispatchWorkItem, at: ContinuousClock.Instant)] = [:]
    private let log = Logger(subsystem: "com.chasegobble.pli", category: "render")

    /// How many glyphs a refresh may shape and rasterize for the first time, over every leaf it draws. Core Text takes
    /// about 55 microseconds for each, so this holds a refresh's share to under 2 ms, and a main thread turn that also
    /// draws a scrolled screen on the GPU stays under one 120 Hz refresh (SPEC 8.2, 16.3).
    static let newGlyphsPerRefresh = 32

    init(renderer: Renderer) {
        self.renderer = renderer
        renderer.newGlyphLimit = Self.newGlyphsPerRefresh
    }

    /// The link fires only while its view is on screen. It retains this driver until stopped.
    func start(on view: NSView) {
        guard link == nil else { return }
        let link = view.displayLink(target: self, selector: #selector(step(_:)))
        link.isPaused = true
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    func stop() {
        link?.invalidate()
        link = nil
    }

    var isRunning: Bool { link.map { !$0.isPaused } ?? false }
    var wantsRefresh: Bool { pacer.isRunning }

    /// Creates or updates the renderer for an on-canvas leaf. Its layer fills `host`, a layer inside the leaf's card,
    /// and it draws the session's current mirror.
    func show(
        _ id: SessionID, in host: CALayer, width: Int, height: Int, pointSize: Double, scale: Double, active: Bool
    ) throws(RenderError) {
        let leaf: LeafRenderer
        if let existing = leaves[id] {
            leaf = existing
            if leaf.metrics.pointSize != pointSize || leaf.metrics.scale != scale {
                try leaf.setFont(pointSize: pointSize, scale: scale)
            }
            if leaf.width != width || leaf.height != height {
                try leaf.setSize(width: width, height: height, padding: 0)
            }
        } else {
            leaf = try LeafRenderer(
                renderer: renderer, pointSize: pointSize, scale: scale, width: width, height: height, theme: theme)
            leaf.renderHoldLimit = renderHoldLimit
            leaves[id] = leaf
            if pictures[id] != nil {
                waiting.insert(id)
            } else if let surface = takeHeld(id)?.claim() {
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                leaf.layer.contents = surface
                CATransaction.commit()
            }
        }
        if leaf.layer.contentsScale != scale {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            leaf.layer.contentsScale = scale
            CATransaction.commit()
        }
        try attachMirror(id, leaf)
        place(id, in: host, active: active)
    }

    /// Moves a shown leaf's layer to fill `host` and sets its tier, leaving its size alone.
    func place(_ id: SessionID, in host: CALayer, active: Bool) {
        guard let leaf = leaves[id] else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if leaf.layer.superlayer !== host { host.addSublayer(leaf.layer) }
        if leaf.layer.frame != host.bounds { leaf.layer.frame = host.bounds }
        CATransaction.commit()
        leaf.isActive = active
        pacer.setTier(active ? .active : .secondary, for: id)
        markDirty(id)
    }

    func setTheme(_ theme: RenderTheme) {
        guard theme != self.theme else { return }
        self.theme = theme
        for (id, leaf) in leaves {
            do {
                try leaf.setTheme(theme)
            } catch {
                log.error("a leaf kept its colors: \(String(describing: error), privacy: .public)")
            }
            markDirty(id)
        }
    }

    func isHolding(_ id: SessionID) -> Bool { leaves[id]?.isFrozen ?? false }

    /// Whether the leaf has a renderer. A miniature has none, and nothing about it draws (SPEC 6.3).
    func hasRenderer(_ id: SessionID) -> Bool { leaves[id] != nil }

    func revealDeadline(_ id: SessionID) -> ContinuousClock.Instant? { revealWakes[id]?.at }

    func preparedSurface(_ id: SessionID) -> IOSurfaceRef? { leaves[id]?.preparedSurface }

    /// A leaf that is about to take a new size on a move makes its surface during the move (SPEC 12.4).
    func prepare(_ id: SessionID, width: Int, height: Int) {
        guard let leaf = leaves[id], leaf.presentedSurface != nil else { return }
        do {
            try leaf.prepare(width: width, height: height)
        } catch {
            log.error("a leaf could not prepare its surface: \(String(describing: error), privacy: .public)")
        }
    }

    /// Holds the leaf's last image at 1:1 while it moves. A leaf that has shown nothing has nothing to hold.
    func hold(_ id: SessionID, anchor: Anchor) {
        guard let leaf = leaves[id], leaf.presentedSurface != nil else { return }
        leaf.freeze()
        setGravity(leaf, anchor == .bottom ? .bottomLeft : .topLeft)
    }

    /// The leaf's new size has gone to its helper. It keeps its last image until the redraw at that size lands.
    func resized(_ id: SessionID, anchor: Anchor = .top) {
        guard let leaf = leaves[id] else { return }
        waiting.remove(id)
        guard leaf.presentedSurface != nil else { return reveal(id) }
        if !leaf.isFrozen { hold(id, anchor: anchor) }
        gates[id] = RevealGate(resized: .now)
        armReveal(id)
    }

    /// The motion ended with the leaf at the size it had, so no redraw is coming.
    func landed(_ id: SessionID) {
        if waiting.remove(id) != nil { markDirty(id) }
        guard gates[id] == nil, isHolding(id) else { return }
        reveal(id)
    }

    /// New output reached the leaf's mirror. The first output after a resize starts its quiet window, which
    /// brings the reveal forward from the cap.
    func output(_ id: SessionID) {
        if var gate = gates[id] {
            gate.output(at: .now)
            gates[id] = gate
            if revealWakes[id].map({ gate.deadline < $0.at }) ?? true { armReveal(id) }
        }
        markDirty(id)
    }

    /// The session's mirror was replaced or dropped, so the renderer follows it.
    func mirrorChanged(_ id: SessionID) {
        guard let leaf = leaves[id] else { return }
        do {
            try attachMirror(id, leaf)
        } catch {
            log.error("a leaf could not attach its mirror: \(String(describing: error), privacy: .public)")
        }
        markDirty(id)
    }

    /// A mirror restored from a snapshot taken inside a program's update starts a hold at attach, and only a wake
    /// at its deadline draws it if the program never ends it.
    private func attachMirror(_ id: SessionID, _ leaf: LeafRenderer) throws(RenderError) {
        let current = terminal(id)
        guard current !== leaf.terminal else { return }
        holdExpiry.removeValue(forKey: id)?.cancel()
        if let current {
            try leaf.attach(current)
            if let deadline = leaf.holdDeadline { armHoldExpiry(id, at: deadline) }
        } else {
            leaf.detach()
        }
    }

    /// The leaf leaves the canvas. Its renderer goes, and its last surface stays for its return (SPEC 6.3), unless
    /// more than ``heldLimit`` leaves have left since.
    func hide(_ id: SessionID) {
        dropPicture(id)
        if let image = release(id, keepingImage: true) { keep(image, for: id) }
    }

    /// The session is gone, so nothing of it stays.
    func forget(_ id: SessionID) {
        dropPicture(id)
        release(id, keepingImage: false)
        takeHeld(id)
    }

    func dropImages(except kept: Set<SessionID>) {
        heldOrder.removeAll { !kept.contains($0) }
        held = held.filter { kept.contains($0.key) }
        for id in pictures.keys where !kept.contains(id) { dropPicture(id) }
    }

    /// The off-canvas leaves that hold a surface, oldest first.
    var heldImages: [SessionID] { heldOrder }

    func heldImage(_ id: SessionID) -> HeldImage? { held[id] }

    @discardableResult
    private func release(_ id: SessionID, keepingImage: Bool, keepingLayer: Bool = false) -> HeldImage? {
        var image: HeldImage?
        if let leaf = leaves.removeValue(forKey: id) {
            if keepingImage { image = leaf.retire() }
            if !keepingLayer { leaf.layer.removeFromSuperlayer() }
        }
        waiting.remove(id)
        pacer.remove(id)
        holdExpiry.removeValue(forKey: id)?.cancel()
        gates[id] = nil
        revealWakes.removeValue(forKey: id)?.wake.cancel()
        return image
    }

    private func keep(_ image: HeldImage, for id: SessionID) {
        takeHeld(id)
        held[id] = image
        heldOrder.append(id)
        while heldOrder.count > Self.heldLimit { held[heldOrder.removeFirst()] = nil }
    }

    @discardableResult
    private func takeHeld(_ id: SessionID) -> HeldImage? {
        heldOrder.removeAll { $0 == id }
        return held.removeValue(forKey: id)
    }

    /// The leaf is a miniature: it draws nothing, and its last image fills its card's grid area from the top left,
    /// scaled down, as the contents of one layer in `host`. A leaf that had a renderer hands over the layer that
    /// showed its last frame, so the image scales with the card on the move's spring. A miniature with no renderer
    /// shows the surface it left the canvas with, if the system kept it, and otherwise the card's ground.
    func miniature(_ id: SessionID, slot: Int, in host: CALayer, scale: CGFloat) {
        if leaves[id] != nil {
            adopt(id, slot: slot)
        } else if pictures[id] == nil, let surface = takeHeld(id)?.claim() {
            let layer = QuietLayer()
            layer.contents = surface
            pictures[id] = Picture(
                layer: layer, pixels: (IOSurfaceGetWidth(surface), IOSurfaceGetHeight(surface)), slot: slot)
        }
        pictures[id]?.slot = slot
        fitPicture(id, in: host, scale: scale)
    }

    /// A layout has placed these frames as miniatures. The images kept are those of the ones in the lowest slots, up to
    /// ``pictureLimit``, and each image past them is released. A miniature that rises into the set with no image left
    /// shows its ground, since no draw is made to give it one. A picture of a frame growing back into text is not a
    /// miniature's and stays until its first draw.
    func keepNearestPictures(among miniatures: Set<SessionID>) {
        let ranked = pictures.filter { miniatures.contains($0.key) }.sorted { $0.value.slot < $1.value.slot }
        for (id, _) in ranked.dropFirst(pictureLimit) { dropPicture(id) }
    }

    /// Scales the leaf's picture to fill `host` from the top left, never past 1:1. A leaf that is growing out of its
    /// card calls it too, so the picture grows with the card until the leaf draws.
    func fitPicture(_ id: SessionID, in host: CALayer, scale: CGFloat) {
        guard let picture = pictures[id] else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if picture.layer.superlayer !== host { host.addSublayer(picture.layer) }
        picture.layer.contentsScale = scale
        picture.layer.contentsGravity = .resize
        picture.layer.minificationFilter = .trilinear
        picture.layer.frame = MiniaturePicture.frame(in: host.bounds.size, pixels: picture.pixels, scale: scale)
        CATransaction.commit()
    }

    private func adopt(_ id: SessionID, slot: Int) {
        guard let leaf = leaves[id] else { return }
        // A leaf that grew out of its picture and shrinks back before it drew keeps the picture.
        if leaf.presentedSurface == nil, pictures[id] != nil {
            release(id, keepingImage: false)
            return
        }
        let layer = leaf.layer
        let image = release(id, keepingImage: true, keepingLayer: true)
        takeHeld(id)
        dropPicture(id)
        guard let surface = image?.claim() else { return layer.removeFromSuperlayer() }
        pictures[id] = Picture(layer: layer, pixels: (IOSurfaceGetWidth(surface), IOSurfaceGetHeight(surface)), slot: slot)
    }

    /// The miniature's image goes: the layer leaves its card and lets the surface go.
    func dropPicture(_ id: SessionID) {
        guard let picture = pictures.removeValue(forKey: id) else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        picture.layer.removeFromSuperlayer()
        picture.layer.contents = nil
        CATransaction.commit()
    }

    func hasPicture(_ id: SessionID) -> Bool { pictures[id] != nil }

    /// The miniatures that hold an image, nearest slot 0 first.
    var pictureSessions: [SessionID] { pictures.sorted { $0.value.slot < $1.value.slot }.map(\.key) }

    func pictureLayer(_ id: SessionID) -> CALayer? { pictures[id]?.layer }

    func markDirty(_ id: SessionID) {
        pacer.markDirty(id)
        if pacer.isRunning { link?.isPaused = false }
    }

    func setCanDraw(_ canDraw: Bool) {
        pacer.setCanDraw(canDraw)
        link?.isPaused = !pacer.isRunning
    }

    /// Runs inside the write that starts or ends a hold. A hold the program never ends lapses at its deadline,
    /// and a one-shot wake that exists only while the hold is open draws the leaf then.
    func renderHold(_ id: SessionID, held: Bool) {
        guard let leaf = leaves[id] else { return }
        let deadline: ContinuousClock.Instant?
        do {
            deadline = try leaf.setRenderHold(held)
        } catch {
            log.error("a render hold failed: \(String(describing: error), privacy: .public)")
            return
        }
        holdExpiry.removeValue(forKey: id)?.cancel()
        if gates[id]?.hold(held) == true { reveal(id) }
        guard held else { return markDirty(id) }
        guard let deadline else { return }
        armHoldExpiry(id, at: deadline)
    }

    private func armHoldExpiry(_ id: SessionID, at deadline: ContinuousClock.Instant) {
        holdExpiry.removeValue(forKey: id)?.cancel()
        let wake = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                self?.holdExpiry[id] = nil
                self?.markDirty(id)
            }
        }
        holdExpiry[id] = wake
        // The slack lets the renderer see the hold as lapsed when the wake runs.
        DispatchQueue.main.asyncAfter(deadline: Self.dispatchTime(deadline + .milliseconds(1)), execute: wake)
    }

    private func armReveal(_ id: SessionID) {
        revealWakes.removeValue(forKey: id)?.wake.cancel()
        guard let deadline = gates[id]?.deadline else { return }
        let wake = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.revealIfDue(id) }
        }
        revealWakes[id] = (wake, deadline)
        DispatchQueue.main.asyncAfter(deadline: Self.dispatchTime(deadline), execute: wake)
    }

    // Later output only pushes the deadline back, so a wake that comes early arms the next one.
    private func revealIfDue(_ id: SessionID) {
        revealWakes[id] = nil
        guard let gate = gates[id] else { return }
        if gate.isDue(at: .now) {
            reveal(id)
        } else {
            armReveal(id)
        }
    }

    private func reveal(_ id: SessionID) {
        waiting.remove(id)
        gates[id] = nil
        revealWakes.removeValue(forKey: id)?.wake.cancel()
        guard let leaf = leaves[id] else { return }
        leaf.thaw()
        setGravity(leaf, .topLeft)
        markDirty(id)
    }

    private func setGravity(_ leaf: LeafRenderer, _ gravity: CALayerContentsGravity) {
        guard leaf.layer.contentsGravity != gravity else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        leaf.layer.contentsGravity = gravity
        CATransaction.commit()
    }

    private static func dispatchTime(_ deadline: ContinuousClock.Instant) -> DispatchTime {
        let wait = max(.zero, deadline - .now).components
        return .now() + .nanoseconds(Int(wait.seconds) * 1_000_000_000 + Int(wait.attoseconds / 1_000_000_000))
    }

    func capture(_ id: SessionID) throws(RenderError) -> CGImage? {
        try leaves[id]?.capture()
    }

    func lastFrame(_ id: SessionID) -> FrameStats? { leaves[id]?.lastFrame }

    func isAwaitingScheduling(_ id: SessionID) -> Bool { leaves[id]?.pendingScheduling != nil }

    @objc private func step(_ link: CADisplayLink) {
        refresh()
    }

    /// One display refresh: draws the leaves due now and pauses the link once nothing is left to draw.
    @discardableResult
    func refresh() -> [SessionID] {
        let due = pacer.tick()
        for id in pacer.settled { leaves[id]?.settle() }
        if !due.isEmpty {
            renderer.beginRefresh()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            for id in due { draw(id) }
            // Every leaf's work is committed by now. Core Animation may read a presented surface once its work is
            // scheduled, so this waits for each before the layer changes commit, the one wait they share.
            for id in due { awaitScheduling(id) }
            CATransaction.commit()
        }
        if !pacer.isRunning { link?.isPaused = true }
        return due
    }

    private func awaitScheduling(_ id: SessionID) {
        do {
            try leaves[id]?.awaitScheduling()
        } catch {
            log.error("a leaf's work failed after it was presented: \(String(describing: error), privacy: .public)")
            markDirty(id)
        }
    }

    private func draw(_ id: SessionID) {
        guard let leaf = leaves[id], !waiting.contains(id) else { return }
        do {
            switch try leaf.render(awaitingScheduling: false) {
            case .presented:
                dropPicture(id)
                if leaf.lastFrame.drewOnCPU { frames.cpu += 1 } else { frames.gpu += 1 }
                onPresent?(id)
                if leaf.hasPendingGlyphs { markDirty(id) }
            case .deferred: pacer.deferred(id)
            case .unchanged, .frozen: break
            }
        } catch {
            log.error("a leaf did not draw: \(String(describing: error), privacy: .public)")
        }
    }
}
