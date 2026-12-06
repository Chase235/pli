import CoreGraphics
import Foundation
import IOSurface
import Metal
import PliTerminal
import QuartzCore

public enum RenderOutcome: Sendable, Equatable {
    /// A new frame is on the layer.
    case presented
    case unchanged
    /// The free surface is still on screen. The terminal stays dirty for the next refresh.
    case deferred
    case frozen
}

public struct FrameStats: Sendable, Equatable {
    public var drew = false
    public var fullRebuild = false
    public var rowsRebuilt = 0
    /// Rows drawn into the surface, every row for a GPU frame.
    public var rowsDrawn = 0
    public var drewOnCPU = false
    public var backgrounds = 0
    public var glyphs = 0

    public init() {}
}

/// Draws one leaf's terminal into a pair of IOSurfaces it owns and shows the finished one on
/// its layer, rebuilding only dirty rows. Damage of `cpuRowLimit` rows or fewer draws on the
/// CPU straight into the surface, so a one-row spinner never wakes the GPU or holds the Metal
/// driver's memory charge, 77 to 81 MB while the GPU works. Larger damage draws on the GPU, as
/// do rows whose pixels and colors would take the CPU too long.
/// Each surface tracks what it missed since it was last drawn, because the two alternate.
/// Use it and its terminal from one thread.
public final class LeafRenderer: LeafSurface {
    public let renderer: Renderer
    public let layer = CALayer()
    public private(set) var metrics: CellMetrics
    public private(set) var width: Int
    public private(set) var height: Int
    public private(set) var padding: Int
    public private(set) var theme: RenderTheme
    public private(set) var lastFrame = FrameStats()
    public private(set) var isFrozen = false
    public private(set) var presentedSurface: IOSurfaceRef?

    /// An inactive leaf draws its cursor as a hollow block.
    public var isActive = true {
        didSet { if isActive != oldValue { needsRedraw = true } }
    }

    /// Frames that must draw this many rows or fewer draw on the CPU; 0 sends every frame to
    /// the GPU. Both paths draw the same pixels within 1 in 255 per channel for each partly
    /// covered instance that lands on a pixel.
    public var cpuRowLimit = 8

    /// Frames whose rows hold more work than this, in RowStore's units, draw on the GPU, which
    /// keeps a CPU frame under about 190 us on an M5 Pro (SPEC 8.2).
    var cpuWorkLimit = 480_000

    /// How long a program may hold the screen before frames go live again.
    public var renderHoldLimit: Duration = .seconds(1)

    /// When the open render hold lapses, or nil without one.
    public var holdDeadline: ContinuousClock.Instant? {
        holdStarted.map { $0 + renderHoldLimit }
    }

    /// Whether some row still holds a glyph the renderer's allowance of new glyphs left blank (SPEC 8.2). The leaf
    /// has a frame to draw before it is complete, and the caller draws it again on the next refresh.
    public var hasPendingGlyphs: Bool { !pendingRows.isEmpty }

    public var terminal: Terminal? { source?.terminal }
    var state: RenderState? { source?.state }

    private struct Source {
        let terminal: Terminal
        let state: RenderState
    }

    var fontSet: FontSet
    let store = RowStore()
    private var source: Source?
    /// A slot's surface is made when a frame first draws into it, and released with its pair on a resize.
    private var targets: [Target?] = [nil, nil]
    private var lastSlot = 1
    private var inFlight: [(any MTLCommandBuffer)?] = [nil, nil]
    private var instanceBuffers: [(any MTLBuffer)?] = [nil, nil]
    private var presentedWork: (any MTLCommandBuffer)?
    private var needsFullRebuild = true
    private var needsRedraw = true
    private var lastColors: FrameColors?
    private var lastCursor: CursorDraw?
    /// The ground the layer shows behind its contents: nil for clear.
    private var layerGround: RGB??
    private var builtGeneration: UInt64 = .max
    private var holdStarted: ContinuousClock.Instant?
    private var holdBeganAtAttach = false
    /// Frames count up from 1. A row's entry is the frame that last changed it, and a slot's
    /// entry the frame last drawn into it, or 0 when it holds nothing to keep.
    var serial: UInt64 = 0
    var rowChanged: [UInt64] = []
    private var wholeChange: UInt64 = 0
    private var drawn: [UInt64] = [0, 0]
    private var isVolatile = [false, false]
    private var cursorSolids: [GlyphInstance] = []
    var graphemes: [UInt32] = []
    /// The rows that hold a glyph the allowance of new glyphs left blank. They build again whether or not the
    /// terminal marks them dirty, and a full rebuild starts the set over.
    var pendingRows = Set<Int>()
    static let graphemeLimit = 32
    var atlasOverflowed = false
    private(set) var frameSignpost = FrameSignpost()

    public init(
        renderer: Renderer, pointSize: Double, scale: Double,
        width: Int, height: Int, padding: Int = 0, theme: RenderTheme = .pli
    ) throws(RenderError) {
        try Self.validate(width: width, height: height, padding: padding)
        self.renderer = renderer
        fontSet = try renderer.fontSet(pointSize: pointSize, scale: scale)
        metrics = fontSet.metrics
        self.width = width
        self.height = height
        self.padding = padding
        self.theme = theme
        layer.contentsGravity = .topLeft
        layer.magnificationFilter = .nearest
        layer.minificationFilter = .nearest
        layer.masksToBounds = true
        layer.contentsScale = scale
        setLayerGround(theme.clearsBackground ? nil : theme.background)
        cursorSolids.reserveCapacity(4)
    }

    private static func validate(width: Int, height: Int, padding: Int) throws(RenderError) {
        guard width > 0, height > 0, width <= Target.maxSide, height <= Target.maxSide else {
            throw .invalidSurfaceSize(width: width, height: height)
        }
        guard padding >= 0, 2 * padding < min(width, height) else { throw .invalidPadding(padding) }
    }

    /// Sets the terminal's default colors to the theme, so the render state reports the colors
    /// this leaf draws, reverse video included. Each attach starts a render state of its own:
    /// one updated from two terminals keeps the first one's rows wherever the second has no
    /// damage. That state must be the only one updated from the terminal, because an update
    /// consumes the terminal's dirty bits. The leaf keeps the terminal until `detach` or the
    /// next `attach`.
    ///
    /// A terminal that already has synchronized output on, as a mirror restored from a snapshot
    /// taken inside a program's update, starts a render hold here, because its hold began where
    /// no callback could see it. Its screen may already show part of the update, so no frame
    /// presents until the hold ends or lapses, and the layer keeps its last image. Arm the wake
    /// for `holdDeadline` after attaching.
    public func attach(_ terminal: Terminal) throws(RenderError) {
        let state: RenderState
        do {
            state = try RenderState()
        } catch {
            throw .terminal(error)
        }
        try Self.applyDefaults(theme, to: terminal)
        source = Source(terminal: terminal, state: state)
        holdStarted = terminal.isEnabled(.synchronizedOutput) ? .now : nil
        holdBeganAtAttach = holdStarted != nil
        needsFullRebuild = true
    }

    /// Stops drawing and releases the terminal and its render state. The layer keeps the last frame.
    public func detach() {
        source = nil
        holdStarted = nil
        holdBeganAtAttach = false
    }

    /// Draws with new colors from the next frame on. The attached terminal takes the theme's defaults and palette,
    /// and the layer the ground the theme asks for until a frame says otherwise.
    public func setTheme(_ theme: RenderTheme) throws(RenderError) {
        let previous = self.theme
        if let terminal { try Self.applyDefaults(theme, to: terminal) }
        self.theme = theme
        needsFullRebuild = true
        // A background the program set outlives the theme. Any other ground is the new theme's.
        if let colors = lastColors, colors.background != previous.background {
            setLayerGround(colors.background)
        } else {
            setLayerGround(theme.clearsBackground ? nil : theme.background)
        }
    }

    private static func applyDefaults(_ theme: RenderTheme, to terminal: Terminal) throws(RenderError) {
        do {
            try terminal.setDefaultColors(foreground: theme.foreground, background: theme.background, cursor: theme.cursor)
            if let palette = theme.palette { try terminal.setPalette(palette) }
        } catch {
            throw .terminal(error)
        }
    }

    /// A clear ground lets the card behind the layer show through, so the layer is no longer opaque.
    private func setLayerGround(_ ground: RGB?) {
        guard layerGround != .some(ground) else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.backgroundColor = ground?.layerColor
        layer.isOpaque = ground != nil
        CATransaction.commit()
        layerGround = .some(ground)
    }

    /// Resizes to the leaf's size in points at a backing scale. A new scale changes the font's
    /// pixel size, and the padding keeps its size in points.
    public func setSize(points: CGSize, scale: CGFloat) throws(RenderError) {
        let s = Double(scale)
        let w = (Double(points.width) * s).rounded(), h = (Double(points.height) * s).rounded()
        let limit = Double(Target.maxSide)
        guard s.isFinite, s > 0, w.isFinite, h.isFinite, w >= 1, h >= 1, w <= limit, h <= limit else {
            throw .invalidPointSize(width: Double(points.width), height: Double(points.height), scale: s)
        }
        let paddingPoints = Double(padding) / metrics.scale
        if s != metrics.scale { try setFont(pointSize: metrics.pointSize, scale: s) }
        try setSize(width: Int(w), height: Int(h), padding: Int((paddingPoints * s).rounded()))
        layer.contentsScale = scale
    }

    /// Resizes in pixels. A new size releases both surfaces before any new one exists, and the next render makes the
    /// one it draws into and draws a whole frame at the new size. The image on screen stays on the layer, and the
    /// presented surface stays in hand for `capture`, until that frame lands.
    /// Frames already queued keep their instance buffers and surfaces until the GPU has read them.
    public func setSize(width: Int, height: Int, padding: Int) throws(RenderError) {
        try Self.validate(width: width, height: height, padding: padding)
        if width != self.width || height != self.height {
            targets = [nil, nil]
            drawn = [0, 0]
            isVolatile = [false, false]
        }
        self.width = width
        self.height = height
        self.padding = padding
        needsFullRebuild = true
    }

    /// Sets the size the leaf is about to take and makes the surface its next frame draws into, with a clear of it queued
    /// that nothing waits for, so the first frame at that size does not wait for the GPU to take up a surface it has
    /// never seen (5.7 ms for 14.7 MB in the first swap of a run). The image on screen is untouched, and nothing
    /// presents until a frame draws. Call it while the leaf is frozen, as a move holds it.
    public func prepare(width: Int, height: Int) throws(RenderError) {
        try setSize(width: width, height: height, padding: padding)
        let slot = 1 - lastSlot
        guard targets[slot] == nil else { return }
        let target = try target(slot)
        guard let work = renderer.queue.makeCommandBuffer(),
              let encoder = work.makeRenderCommandEncoder(descriptor: target.pass)
        else { throw .commandBufferFailed("no command buffer") }
        encoder.endEncoding()
        work.commit()
        inFlight[slot] = work
    }

    /// The surface `prepare` made for the next frame, until a frame draws into it.
    public var preparedSurface: IOSurfaceRef? {
        let slot = 1 - lastSlot
        return drawn[slot] == 0 ? targets[slot]?.surface : nil
    }

    public func setFont(pointSize: Double, scale: Double) throws(RenderError) {
        fontSet = try renderer.fontSet(pointSize: pointSize, scale: scale)
        metrics = fontSet.metrics
        needsFullRebuild = true
    }

    public func freeze() {
        isFrozen = true
    }

    public func thaw() {
        isFrozen = false
    }

    /// Marks the surface not on screen volatile, so the system may take its memory while the
    /// leaf is idle. Call it on the refresh after the leaf's last change, which
    /// `FramePacer.settled` reports; a render that finds nothing to draw calls it too. The next
    /// draw makes the surface nonvolatile first and draws it whole if it was purged. The
    /// surface on screen stays nonvolatile, because pli would not learn that it was purged.
    public func settle() {
        let back = 1 - lastSlot
        guard let target = targets[back], !isVolatile[back], drawn[back] != 0 else { return }
        if let work = inFlight[back], work.status != .completed, work.status != .error { return }
        IOSurfaceSetPurgeable(target.surface, Purgeable.volatile, nil)
        isVolatile[back] = true
    }

    /// Whether the system purged the surface while it was volatile.
    private func makeNonVolatile(_ slot: Int) -> Bool {
        guard isVolatile[slot], let target = targets[slot] else { return false }
        var previous: UInt32 = 0
        IOSurfaceSetPurgeable(target.surface, Purgeable.nonVolatile, &previous)
        isVolatile[slot] = false
        return previous == Purgeable.empty
    }

    /// The GPU work the last `render(awaitingScheduling: false)` committed and has not yet waited on, until
    /// `awaitScheduling()` makes the wait.
    public private(set) var pendingScheduling: (any MTLCommandBuffer)?

    /// Waits for the work a `render(awaitingScheduling: false)` committed to be scheduled, which Core Animation needs
    /// before it may read the surface. Throws when the work failed, and the leaf then draws again on its next render.
    public func awaitScheduling() throws(RenderError) {
        guard let work = pendingScheduling else { return }
        pendingScheduling = nil
        work.waitUntilScheduled()
        try recordScheduling(status: work.status, error: work.error)
    }

    /// What the wait found. A frame whose work failed is already on the layer, so the surface it drew holds nothing
    /// to keep, and the next render draws what the other one missed, and this one whole.
    func recordScheduling(status: MTLCommandBufferStatus, error: (any Error)?) throws(RenderError) {
        guard status == .error else { return }
        drawn[lastSlot] = 0
        needsRedraw = true
        throw .commandBufferFailed(error.map { String(describing: $0) } ?? "unknown")
    }

    /// Updates from the attached terminal and presents a frame if anything visible changed. A frame drawn on the GPU
    /// waits for its work to be scheduled before it returns, because Core Animation may read its surface once it is.
    /// A caller that draws several leaves in one transaction passes `awaitingScheduling: false`, commits them all, then
    /// calls `awaitScheduling()` on each before the transaction commits, so the waits overlap and the thread blocks once.
    public func render(awaitingScheduling: Bool = true) throws(RenderError) -> RenderOutcome {
        guard !isFrozen else { return .frozen }
        guard let source else {
            lastFrame = FrameStats()
            return .unchanged
        }
        // A wait left from the render before this one, whose failure the draw below makes up for.
        do { try awaitScheduling() } catch {}
        let result: Result<RenderOutcome, RenderError> = autoreleasepool {
            do throws(RenderError) {
                return .success(try renderFrame(source.terminal, source.state, awaitingScheduling: awaitingScheduling))
            } catch {
                return .failure(error)
            }
        }
        return try result.get()
    }

    /// Call from the attached terminal's render-hold handler, before the held bytes are parsed.
    /// While held, frames draw the screen captured here, so a half-drawn redraw never shows.
    /// Returns the hold's deadline. Frames draw only on damage, so a program that never ends
    /// its hold leaves nothing to redraw the leaf: arm one one-shot wake for the deadline and
    /// render the leaf then. A second start during a hold keeps the first deadline.
    @discardableResult
    public func setRenderHold(_ held: Bool) throws(RenderError) -> ContinuousClock.Instant? {
        guard held else {
            holdStarted = nil
            holdBeganAtAttach = false
            return nil
        }
        guard let source else { return nil }
        if holdStarted == nil {
            try update(source.state, from: source.terminal)
            holdStarted = .now
        }
        return holdDeadline
    }

    var presentedCommandBuffer: (any MTLCommandBuffer)? { presentedWork }
    var surfaces: [IOSurfaceRef] { targets.compactMap { $0?.surface } }
    var presentedSlot: Int { lastSlot }

    /// Hands over the presented surface for a leaf that leaves the canvas, to show again when it returns. The leaf
    /// is finished with after this. Nothing is copied and nothing waits for the GPU.
    public func retire() -> HeldImage? {
        guard let surface = presentedSurface else { return nil }
        return HeldImage(surface: surface, after: presentedWork)
    }

    public func capture() throws(RenderError) -> CGImage? {
        guard let surface = presentedSurface else { return nil }
        presentedWork?.waitUntilCompleted()
        return try Target.image(of: surface)
    }

    private func update(_ state: RenderState, from terminal: Terminal) throws(RenderError) {
        do {
            try state.update(from: terminal)
        } catch {
            throw .terminal(error)
        }
    }

    private func renderFrame(
        _ terminal: Terminal, _ state: RenderState, awaitingScheduling: Bool
    ) throws(RenderError) -> RenderOutcome {
        let holding = holdStarted.map { ContinuousClock.now - $0 < renderHoldLimit } ?? false
        if holding, holdBeganAtAttach {
            lastFrame = FrameStats()
            return .unchanged
        }
        if !holding {
            try update(state, from: terminal)
        }
        let dirty = state.dirty
        let colors = FrameColors(state.colors)
        fontSet.synchronize()
        let cell = (w: metrics.width, h: metrics.height)
        let visibleColumns = min(state.columns, max(0, (width - padding + cell.w - 1) / cell.w))
        let visibleRows = min(state.rows, max(0, (height - padding + cell.h - 1) / cell.h))
        if visibleColumns != store.columns || visibleRows != store.rows {
            store.resize(columns: visibleColumns, rows: visibleRows)
            rowChanged = [UInt64](repeating: 0, count: visibleRows)
            needsFullRebuild = true
        }
        if lastColors != colors || builtGeneration != renderer.atlas.generation {
            needsFullRebuild = true
        }
        let full = needsFullRebuild || dirty == .full
        guard full || dirty != .clean || needsRedraw || !pendingRows.isEmpty
                || CursorDraw(state.cursor, active: isActive, store: store, color: colors.cursor) != lastCursor
        else {
            lastFrame = FrameStats()
            settle()
            return .unchanged
        }

        let slot = 1 - lastSlot
        // A slot's instance buffer, and its surface, stay in use until that slot's last
        // command buffer completes, whatever size the surfaces have had since.
        if let previous = inFlight[slot], previous.status != .completed, previous.status != .error {
            previous.waitUntilCompleted()
        }
        let target = try target(slot)
        guard !IOSurfaceIsInUse(target.surface) else {
            lastFrame = FrameStats()
            return .deferred
        }

        serial &+= 1
        let frame = FrameContext(colors: colors, theme: theme)
        var rebuilt = try rebuildRows(state, full: full, frame: frame)
        var whole = full
        if atlasOverflowed {
            try renderer.atlas.reset()
            fontSet.synchronize()
            rebuilt = try rebuildRows(state, full: true, frame: frame)
            whole = true
        }
        if whole { wholeChange = serial }
        // Rebuilt rows give the cursor's span on a wide cell.
        let cursorDraw = CursorDraw(state.cursor, active: isActive, store: store, color: colors.cursor)
        if cursorDraw != lastCursor {
            markChanged(row: lastCursor?.row)
            markChanged(row: cursorDraw?.row)
        }

        let purged = makeNonVolatile(slot)
        let since = drawn[slot]
        let drawsWhole = purged || since == 0 || wholeChange > since
        var rowsToDraw = 0, work = 0
        for row in 0..<store.rows where drawsWhole || rowChanged[row] > since {
            rowsToDraw += 1
            work += store.work[row]
        }
        work += rowsToDraw * width * metrics.height / 5
        let cursorRect = cursorDraw.flatMap { cursorInstances($0) }
        let onCPU = cpuRowLimit > 0 && rowsToDraw <= cpuRowLimit && work <= cpuWorkLimit
        let counts: (rects: Int, glyphs: Int)
        if onCPU {
            counts = try paint(
                target, whole: drawsWhole, since: since, frame: frame, cursor: cursorDraw, cursorRect: cursorRect)
            inFlight[slot] = nil
        } else {
            counts = try encode(
                target, slot: slot, frame: frame, cursor: cursorDraw, cursorRect: cursorRect, awaitingScheduling: awaitingScheduling)
        }
        drawn[slot] = serial

        state.markClean()
        lastColors = colors
        lastCursor = cursorDraw
        builtGeneration = renderer.atlas.generation
        needsFullRebuild = false
        needsRedraw = false
        lastSlot = slot
        present(slot, target, ground: frame.clearsGround ? nil : colors.background)
        var stats = FrameStats()
        stats.drew = true
        stats.fullRebuild = whole
        stats.rowsRebuilt = rebuilt
        stats.rowsDrawn = onCPU ? rowsToDraw : store.rows
        stats.drewOnCPU = onCPU
        stats.backgrounds = counts.rects
        stats.glyphs = counts.glyphs
        lastFrame = stats
        atlasOverflowed = false
        frameSignpost.presented()
        return .presented
    }

    func markChanged(row: Int?) {
        guard let row, row >= 0, row < rowChanged.count else { return }
        rowChanged[row] = serial
    }

    /// Draws the rows this slot's surface missed, or all of it, on the CPU.
    private func paint(
        _ target: Target, whole: Bool, since: UInt64, frame: FrameContext, cursor: CursorDraw?, cursorRect: RectInstance?
    ) throws(RenderError) -> (rects: Int, glyphs: Int) {
        let surface = target.surface
        guard IOSurfaceLock(surface, [], nil) == KERN_SUCCESS else { throw .surfaceLockFailed }
        defer { IOSurfaceUnlock(surface, [], nil) }
        let painter = CPUPainter(
            surface: surface, padding: padding, metrics: metrics, atlas: renderer.atlas, tables: renderer.blendTables)
        let ground = frame.clearsGround ? 0 : CPUPainter.word(frame.background)
        if whole { painter.fill(x: 0, y: 0, width: width, height: height, word: ground) }
        let block = cursor?.shape == .block ? cursor : nil
        var rectTotal = 0, glyphTotal = 0
        for row in 0..<store.rows where whole || rowChanged[row] > since {
            guard let band = painter.band(row: row) else { continue }
            if !whole { painter.fill(x: 0, y: band.top, width: width, height: band.bottom - band.top, word: ground) }
            let rects = store.rects + row * store.columns
            for index in 0..<store.rectCounts[row] { painter.draw(rects[index]) }
            let glyphs = store.glyphs + row * store.columns * RowStore.glyphsPerCell
            rectTotal += store.rectCounts[row]
            glyphTotal += store.glyphCounts[row]
            let onCursorRow = cursor?.row == row
            if onCursorRow, let cursorRect {
                painter.draw(cursorRect)
                rectTotal += 1
            }
            for index in 0..<store.glyphCounts[row] {
                let glyph = glyphs[index]
                var recolor: RGB?
                if onCursorRow, let block, Int(glyph.column) >= block.column, Int(glyph.column) < block.column + block.span {
                    recolor = frame.background
                }
                painter.draw(glyph, recolor: recolor)
            }
            if onCursorRow {
                for solid in cursorSolids { painter.draw(solid, recolor: nil) }
                glyphTotal += cursorSolids.count
            }
        }
        return (rectTotal, glyphTotal)
    }

    private func present(_ slot: Int, _ target: Target, ground: RGB?) {
        let surface = target.surface
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.contents = surface
        setLayerGround(ground)
        CATransaction.commit()
        presentedSurface = surface
        presentedWork = inFlight[slot]
    }

    private func encode(
        _ target: Target, slot: Int, frame: FrameContext, cursor: CursorDraw?, cursorRect: RectInstance?,
        awaitingScheduling: Bool
    ) throws(RenderError) -> (rects: Int, glyphs: Int) {
        var rectTotal = 0, glyphTotal = 0
        for row in 0..<store.rows {
            rectTotal += store.rectCounts[row]
            glyphTotal += store.glyphCounts[row]
        }
        let cursorGlyphs = cursor == nil ? 0 : cursorSolids.count
        rectTotal += cursorRect == nil ? 0 : 1
        glyphTotal += cursorGlyphs
        let glyphOffset = (rectTotal * MemoryLayout<RectInstance>.stride + 255) & ~255
        let bytes = glyphOffset + glyphTotal * MemoryLayout<GlyphInstance>.stride
        let buffer = try instanceBuffer(slot: slot, bytes: max(bytes, 256))
        let base = buffer.contents()
        var rectCursor = base.assumingMemoryBound(to: RectInstance.self)
        var glyphCursor = (base + glyphOffset).assumingMemoryBound(to: GlyphInstance.self)
        for row in 0..<store.rows {
            let rects = store.rectCounts[row], glyphs = store.glyphCounts[row]
            rectCursor.update(from: store.rects + row * store.columns, count: rects)
            rectCursor += rects
            glyphCursor.update(from: store.glyphs + row * store.columns * RowStore.glyphsPerCell, count: glyphs)
            glyphCursor += glyphs
        }
        var uniforms = Uniforms()
        uniforms.viewport = SIMD2(Float(width), Float(height))
        uniforms.origin = SIMD2(Float(padding), Float(padding))
        uniforms.cell = SIMD2(Float(metrics.width), Float(metrics.height))
        if let cursor {
            if let cursorRect {
                rectCursor.pointee = cursorRect
                rectCursor += 1
            }
            for index in 0..<cursorGlyphs {
                glyphCursor.pointee = cursorSolids[index]
                glyphCursor += 1
            }
            if cursor.shape == .block {
                uniforms.cursorColumn = UInt16(cursor.column)
                uniforms.cursorRow = UInt16(cursor.row)
                uniforms.cursorSpan = UInt16(cursor.span)
                let text = frame.background
                uniforms.cursorText = SIMD4(Float(text.red) / 255, Float(text.green) / 255, Float(text.blue) / 255, 1)
            }
        }

        guard let commandBuffer = renderer.queue.makeCommandBuffer() else {
            throw .commandBufferFailed("no command buffer")
        }
        let pass = target.pass
        let clear = frame.background
        pass.colorAttachments[0].clearColor = frame.clearsGround
            ? MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
            : MTLClearColor(red: Double(clear.red) / 255, green: Double(clear.green) / 255, blue: Double(clear.blue) / 255, alpha: 1)
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else {
            throw .commandBufferFailed("no render encoder")
        }
        encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.size, index: 1)
        if rectTotal > 0 {
            encoder.setRenderPipelineState(renderer.rectPipeline)
            encoder.setVertexBuffer(buffer, offset: 0, index: 0)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: rectTotal)
        }
        if glyphTotal > 0 {
            encoder.setRenderPipelineState(renderer.glyphPipeline)
            encoder.setVertexBuffer(buffer, offset: glyphOffset, index: 0)
            encoder.setFragmentTexture(renderer.atlas.grayscaleTexture, index: 0)
            encoder.setFragmentTexture(renderer.atlas.colorTexture, index: 1)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: glyphTotal)
        }
        encoder.endEncoding()
        commandBuffer.commit()
        // Core Animation may read the surface once the work is scheduled, as with presentsWithTransaction.
        if awaitingScheduling {
            commandBuffer.waitUntilScheduled()
            if commandBuffer.status == .error {
                throw .commandBufferFailed(commandBuffer.error.map { String(describing: $0) } ?? "unknown")
            }
        } else {
            pendingScheduling = commandBuffer
        }
        inFlight[slot] = commandBuffer
        return (rectTotal, glyphTotal)
    }

    /// The slot's surface, made at the leaf's size the first time a frame draws into it.
    private func target(_ slot: Int) throws(RenderError) -> Target {
        if let existing = targets[slot] { return existing }
        let made = try Target(device: renderer.device, width: width, height: height)
        targets[slot] = made
        return made
    }

    private func instanceBuffer(slot: Int, bytes: Int) throws(RenderError) -> any MTLBuffer {
        if let existing = instanceBuffers[slot], existing.length >= bytes, existing.length <= max(bytes * 4, 1 << 16) {
            return existing
        }
        var capacity = 64 * 1024
        while capacity < bytes { capacity *= 2 }
        guard let buffer = renderer.device.makeBuffer(
            length: capacity, options: [.storageModeShared, .cpuCacheModeWriteCombined])
        else { throw .bufferCreationFailed }
        instanceBuffers[slot] = buffer
        return buffer
    }

    /// Fills `cursorSolids` with the cursor's glyph-pass pieces and returns its background
    /// rectangle, for a block.
    private func cursorInstances(_ cursor: CursorDraw) -> RectInstance? {
        cursorSolids.removeAll(keepingCapacity: true)
        let x = cursor.column * metrics.width, y = cursor.row * metrics.height
        let w = cursor.span * metrics.width, h = metrics.height
        let t = min(metrics.cursorThickness, max(1, h / 2), max(1, w / 2))
        let color = cursor.color.packed()
        func solid(_ rx: Int, _ ry: Int, _ rw: Int, _ rh: Int) {
            cursorSolids.append(GlyphInstance(
                x: Int16(clamping: rx), y: Int16(clamping: ry), width: UInt16(clamping: rw), height: UInt16(clamping: rh),
                atlasX: 0, atlasY: 0, column: UInt16(clamping: cursor.column), row: UInt16(clamping: cursor.row),
                color: color, flags: GlyphFlag.solid, span: UInt16(clamping: cursor.span)))
        }
        switch cursor.shape {
        case .block:
            return RectInstance(
                x: Int16(clamping: x), y: Int16(clamping: y), width: UInt16(clamping: w), height: UInt16(clamping: h),
                color: color)
        case .hollow:
            solid(x, y, w, t)
            solid(x, y + h - t, w, t)
            solid(x, y + t, t, h - 2 * t)
            solid(x + w - t, y + t, t, h - 2 * t)
        case .bar:
            solid(x, y, t, h)
        case .underline:
            let thick = max(t, metrics.underlineThickness)
            solid(x, y + min(metrics.underlinePosition, h - thick), w, thick)
        }
        return nil
    }
}

/// The default colors of one frame, read from the render state, so a hold freezes them with the rows.
struct FrameColors: Equatable {
    var foreground: RGB
    var background: RGB
    var cursor: RGB

    init(_ colors: RenderColors) {
        foreground = colors.foreground
        background = colors.background
        cursor = colors.cursor ?? colors.foreground
    }
}

struct FrameContext {
    let foreground: RGB
    let background: RGB
    let selection: RGB
    let faint: UInt8
    /// Cells on the default background stay clear. A program that sets its own default background keeps it opaque.
    let clearsGround: Bool

    init(colors: FrameColors, theme: RenderTheme) {
        foreground = colors.foreground
        background = colors.background
        selection = theme.selection
        faint = theme.faintOpacity
        clearsGround = Self.clears(colors, theme)
    }

    static func clears(_ colors: FrameColors, _ theme: RenderTheme) -> Bool {
        theme.clearsBackground && colors.background == theme.background
    }
}

struct CursorDraw: Equatable {
    enum Shape: Equatable {
        case block, hollow, bar, underline
    }

    var column: Int
    var row: Int
    var span: Int
    var shape: Shape
    var color: RGB

    init?(_ cursor: RenderCursor, active: Bool, store: RowStore, color: RGB) {
        guard cursor.isVisible, var column = cursor.column, let row = cursor.row else { return nil }
        var span = 1
        if cursor.isOnWideTail, column > 0 {
            column -= 1
            span = 2
        }
        guard row >= 0, column >= 0, row < store.rows, column < store.columns else { return nil }
        if store.widths[row * store.columns + column] == StoredWidth.wide { span = 2 }
        span = min(span, store.columns - column)
        self.column = column
        self.row = row
        self.span = span
        self.color = color
        if !active {
            shape = .hollow
            return
        }
        switch cursor.style {
        case .bar: shape = .bar
        case .underline: shape = .underline
        case .blockHollow: shape = .hollow
        case .block: shape = .block
        }
    }
}

/// IOSurfaceTypes.h's purgeability states. Swift imports their names unstably across SDKs.
enum Purgeable {
    static let nonVolatile: UInt32 = 0
    static let volatile: UInt32 = 1
    static let empty: UInt32 = 2
}

/// What a cell's slot in RowStore.widths holds, for the cursor's span.
enum StoredWidth {
    static let narrow: UInt8 = 0
    static let wide: UInt8 = 1
    static let tail: UInt8 = 2
}
