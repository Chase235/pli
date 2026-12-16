import AppKit
import Metal
import PliDesign
import PliLayout
import PliProtocol
import PliRender
import PliState
import PliTerminal
import QuartzCore

public enum CaptureError: Error, Equatable, Sendable {
    case invalidWindow(width: Double, height: Double)
    case noLayout
    case noContext
    case render(RenderError)
    case terminal(TerminalError)
}

/// One synthetic session for a review capture. `content` is written to a fresh terminal at the leaf's grid size.
public struct CaptureLeaf: Sendable {
    public var name: String
    public var mark: Mark
    public var content: String
    /// Whether the leaf shows lifted by a hovered folder, settled: its tone, edge, scrim and shadow at the lifted depth
    /// and its 2 pt rise.
    public var isLifted: Bool
    /// Whether the install panel covers the frame in place of its terminal, as on a Setup frame with no `claude`.
    public var setupPanel: Bool

    public init(name: String, mark: Mark, content: String, isLifted: Bool = false, setupPanel: Bool = false) {
        self.name = name
        self.mark = mark
        self.content = content
        self.isLifted = isLifted
        self.setupPanel = setupPanel
    }

    /// A frame as the app labels it (SPEC 8.5): "repository / worktree" while it has its worktree's name, and a name it
    /// was given on its own.
    public static func frame(
        repository: String, worktree: String, name: String? = nil, mark: Mark, content: String, isLifted: Bool = false
    ) -> CaptureLeaf {
        let shown = name ?? worktree
        let label = FrameLabel.text(repository: repository, name: shown, isGiven: shown != worktree)
        return CaptureLeaf(name: label, mark: mark, content: content, isLifted: isLifted)
    }
}

public struct CaptureScene {
    public var image: CGImage
    public var geometry: CanvasGeometry
    /// Leaves past the cap, which stay off canvas as they would in the app.
    public var offCanvas: Int
    /// The sidebar's plate, counted from the sidebar's top left, as the card draws it. Empty while the sidebar is hidden.
    public var plate: CGRect
}

/// Draws the window offscreen the way pli shows it, for the review captures of SPEC 16.2: the real layers of the
/// canvas, the dot grid, the sidebar's card and each leaf's card with its label strip, scrim and shadows, drawn by
/// Core Animation's own renderer, which draws the shadows that `render(in:)` skips. Each leaf's terminal is the
/// renderer's own layer. It runs in one appearance, on synthetic sessions only.
@MainActor
public final class CanvasCapture {
    let renderer: Renderer
    let metrics: CellMetrics
    let scale: CGFloat
    let appearance: Appearance

    public init(pointSize: Double, scale: CGFloat, appearance: Appearance = .graphite) throws(CaptureError) {
        do {
            renderer = try Renderer()
            metrics = try CellMetrics(pointSize: pointSize, scale: Double(scale))
        } catch {
            throw .render(error)
        }
        self.scale = scale
        self.appearance = appearance
    }

    /// Leaves take slots in spiral order, the first one active, up to the canvas's cap. With a `sidebar` scene the
    /// sidebar's card holds that scene's rows and toggle, and without one it is the empty card with the plate.
    public func render(
        window: CGSize, leaves: [CaptureLeaf], sidebar: SidebarScene? = nil, wordmarkHovered: Bool = false,
        sidebarFrames: Int? = nil, sidebarHidden: Bool = false
    ) throws(CaptureError) -> CaptureScene {
        let width = Int((window.width * scale).rounded()), height = Int((window.height * scale).rounded())
        guard window.width.isFinite, window.height.isFinite, width > 0, height > 0, width <= 1 << 14, height <= 1 << 14
        else { throw .invalidWindow(width: Double(window.width), height: Double(window.height)) }
        let cell = CellPixels(width: metrics.width, height: metrics.height, scale: scale)
        let cap = CanvasGeometry(window: window, cell: cell, sessions: [], showsSidebar: !sidebarHidden).cap
        let shown = leaves.prefix(max(cap, 1)).map { _ in SessionID() }
        let geometry = CanvasGeometry(window: window, cell: cell, sessions: shown, showsSidebar: !sidebarHidden)
        guard geometry.placements.count == shown.count else { throw .noLayout }

        let scene = CALayer()
        scene.frame = CGRect(origin: .zero, size: window)
        let grid = DotGridLayer()
        grid.scale = scale
        grid.appearance = appearance
        grid.frame = scene.bounds
        scene.addSublayer(grid)
        // A hidden sidebar has left the window, so no card is drawn for it.
        let sidebarView = sidebarHidden
            ? nil : addSidebar(geometry.sidebar, scene: sidebar, hovered: wordmarkHovered, frames: sidebarFrames, to: scene)
        // Drawn last so that lifted frames stack above the rest, as they do in the app.
        var held: [LeafRenderer] = []
        let last = Self.lastTextGrid(geometry)
        for (placement, leaf) in zip(geometry.placements, leaves).sorted(by: { !$0.1.isLifted && $1.1.isLifted }) {
            let picture = placement.isMiniature ? last : nil
            if let renderer = try addLeaf(
                placement.layout, slot: placement.slot, size: placement.surfacePixels, leaf, picture: picture, to: scene)
            {
                held.append(renderer)
            }
        }
        let image = try CaptureRenderer.image(of: scene, size: window, scale: scale, ground: appearance.tokens[.bg])
        withExtendedLifetime((held, sidebarView)) {}
        let plate = sidebarHidden ? .zero : WordmarkPlate.rect(in: geometry.sidebar.size, scale: scale)
        return CaptureScene(image: image, geometry: geometry, offCanvas: leaves.count - shown.count, plate: plate)
    }

    /// The sidebar's card with the wordmark on its plate, as SPEC 11.4 sets it, and with a scene the sidebar's own rows.
    private func addSidebar(
        _ rect: CGRect, scene sidebar: SidebarScene?, hovered: Bool, frames: Int?, to scene: CALayer
    ) -> SidebarView? {
        if let sidebar {
            let view = SidebarCapture.view(sidebar, appearance: appearance, scale: scale, size: rect.size, frames: frames)
            // A still shows the hover run's held frame.
            view.wordmark.reducesMotion = { true }
            view.plate.isHighlighted = hovered || view.plate.isHighlighted
            let card = view.cardView.card
            scene.addSublayer(card)
            card.frame = rect
            view.layoutSubtreeIfNeeded()
            card.layoutIfNeeded()
            return view
        }
        let card = CardLayer()
        card.appearance = appearance
        scene.addSublayer(card)
        card.frame = rect
        let plate = WordmarkPlate()
        plate.palette = appearance
        plate.wordmark.reducesMotion = { true }
        plate.isHighlighted = hovered
        card.steadyContent.addSublayer(plate)
        plate.place(in: rect.size, scale: scale)
        card.layoutIfNeeded()
        return nil
    }

    /// The size a miniature's frame last showed its text at, for a synthetic image: the second text frame's grid, or the
    /// first's when only one frame shows text, since a frame that falls past the text slots usually comes from there.
    static func lastTextGrid(_ geometry: CanvasGeometry) -> (columns: Int, rows: Int)? {
        let text = geometry.placements.filter { !$0.isMiniature }
        guard let from = text.count > 1 ? text[1] : text.first else { return nil }
        return (from.layout.columns, from.layout.rows)
    }

    /// One frame's card. A frame with a `picture` size shows its leaf's image drawn at that grid, scaled into its grid
    /// area as a miniature's last image is; one without draws its terminal live at `size`.
    private func addLeaf(
        _ layout: LeafLayout, slot: Int, size: (width: Int, height: Int)?, _ leaf: CaptureLeaf,
        picture: (columns: Int, rows: Int)?, to scene: CALayer
    ) throws(CaptureError) -> LeafRenderer? {
        let root = CALayer()
        let card = CardLayer()
        let frame = LeafCard(root: root, card: card)
        root.addSublayer(card)
        scene.addSublayer(root)
        root.frame = layout.frame
        card.frame = CGRect(origin: .zero, size: layout.frame.size)
        frame.scale = scale
        frame.appearance = appearance
        frame.isActive = slot == 0
        frame.strip.number = slot + 1
        frame.strip.name = leaf.name
        frame.strip.setMark(leaf.mark, animated: false)
        frame.strip.isCompact = layout.isMiniature
        frame.strip.form = layout.label
        let origin = layout.frame.origin
        frame.place(strip: layout.labelStrip.offsetBy(dx: -origin.x, dy: -origin.y), grid: layout.grid.offsetBy(dx: -origin.x, dy: -origin.y))
        if leaf.isLifted {
            frame.setLifted(true, animated: true)
            frame.finishMotion()
        }
        card.layoutIfNeeded()
        if leaf.setupPanel, !layout.isMiniature {
            let panel = SetupPanelLayer()
            let grid = layout.grid.offsetBy(dx: -origin.x, dy: -origin.y)
            panel.frame = grid
            panel.update(size: grid.size, lift: (grid.minY - (layout.frame.height - grid.maxY)) / 2, palette: appearance, scale: scale)
            card.content.addSublayer(panel)
            return nil
        }
        let drawn: (columns: Int, rows: Int, pixels: (width: Int, height: Int))? = if let picture {
            (picture.columns, picture.rows, (picture.columns * metrics.width, picture.rows * metrics.height))
        } else {
            size.map { (layout.columns, layout.rows, $0) }
        }
        guard let drawn, drawn.columns > 0, drawn.rows > 0 else { return nil }
        let surface = try renderLeaf(leaf, columns: drawn.columns, rows: drawn.rows, size: drawn.pixels, active: slot == 0)
        if let surface {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            if picture != nil {
                surface.layer.contentsGravity = .resize
                surface.layer.frame = MiniaturePicture.frame(in: frame.surface.bounds.size, pixels: drawn.pixels, scale: scale)
            } else {
                surface.layer.frame = frame.surface.bounds
            }
            frame.surface.addSublayer(surface.layer)
            CATransaction.commit()
        }
        return surface
    }

    /// The window at stages of a swap, as a strip of stills: the frame in `slot` trades places with slot 0, and each still
    /// is the cards partway along the relayout spring, `progress` of the way from where they were to where they land,
    /// 0 at the start and 1 at rest. The two frames in flight show their last image scaled with the card, as the app does
    /// until the frame that grows has drawn at its new size; every other frame holds. The sidebar holds its rows.
    public func renderSwap(
        window: CGSize, leaves: [CaptureLeaf], slot: Int, progress: [Double], sidebar: SidebarScene? = nil,
        sidebarFrames: Int? = nil, sidebarHidden: Bool = false
    ) throws(CaptureError) -> [CGImage] {
        let cell = CellPixels(width: metrics.width, height: metrics.height, scale: scale)
        let cap = CanvasGeometry(window: window, cell: cell, sessions: [], showsSidebar: !sidebarHidden).cap
        let shown = Array(leaves.prefix(max(cap, 1)))
        guard slot > 0, slot < shown.count else { throw .noLayout }
        let ids = shown.map { _ in SessionID() }
        var swapped = shown
        swapped.swapAt(0, slot)
        var after = ids
        after.swapAt(0, slot)
        let from = CanvasGeometry(window: window, cell: cell, sessions: ids, showsSidebar: !sidebarHidden)
        let to = CanvasGeometry(window: window, cell: cell, sessions: after, showsSidebar: !sidebarHidden)
        guard from.placements.count == ids.count, to.placements.count == ids.count else { throw .noLayout }
        let last = Self.lastTextGrid(from)
        var stills: [CGImage] = []
        for p in progress {
            if p <= 0 {
                stills.append(try render(window: window, leaves: shown, sidebar: sidebar, sidebarFrames: sidebarFrames, sidebarHidden: sidebarHidden).image)
                continue
            }
            if p >= 1 {
                stills.append(try render(window: window, leaves: swapped, sidebar: sidebar, sidebarFrames: sidebarFrames, sidebarHidden: sidebarHidden).image)
                continue
            }
            let scene = CALayer()
            scene.frame = CGRect(origin: .zero, size: window)
            let grid = DotGridLayer()
            grid.scale = scale
            grid.appearance = appearance
            grid.frame = scene.bounds
            scene.addSublayer(grid)
            let card = sidebarHidden ? nil : addSidebar(from.sidebar, scene: sidebar, hovered: false, frames: sidebarFrames, to: scene)
            var held: [LeafRenderer] = []
            for (index, id) in ids.enumerated() {
                guard let start = from.placement(for: id), let end = to.placement(for: id) else { throw .noLayout }
                var layout = start.layout
                var picture: (columns: Int, rows: Int)? = start.isMiniature ? last : nil
                var current = start.slot
                if start.layout != end.layout {
                    let late = p > 0.5
                    layout = late ? end.layout : start.layout
                    layout.frame = Self.blend(start.layout.frame, end.layout.frame, p)
                    layout.labelStrip = Self.blend(start.layout.labelStrip, end.layout.labelStrip, p)
                    layout.grid = Self.blend(start.layout.grid, end.layout.grid, p)
                    picture = start.isMiniature ? last : (start.layout.columns, start.layout.rows)
                    current = late ? end.slot : start.slot
                }
                if let renderer = try addLeaf(
                    layout, slot: current, size: start.layout == end.layout ? start.surfacePixels : nil, shown[index],
                    picture: start.layout == end.layout ? (start.isMiniature ? last : nil) : picture, to: scene)
                {
                    held.append(renderer)
                }
            }
            stills.append(try CaptureRenderer.image(of: scene, size: window, scale: scale, ground: appearance.tokens[.bg]))
            withExtendedLifetime((held, card)) {}
        }
        return stills
    }

    private static func blend(_ a: CGRect, _ b: CGRect, _ p: Double) -> CGRect {
        func mix(_ x: CGFloat, _ y: CGFloat) -> CGFloat { x + (y - x) * CGFloat(p) }
        return CGRect(x: mix(a.minX, b.minX), y: mix(a.minY, b.minY), width: mix(a.width, b.width), height: mix(a.height, b.height))
    }

    /// How far a critically damped spring of the relayout's stiffness has carried a move `seconds` after it began,
    /// from 0 to 1, for sampling the stills of a swap (SPEC 12.1).
    public static func relayoutProgress(at seconds: Double) -> Double {
        let omega = (Motion.relayout.animation(keyPath: "position").stiffness / Motion.relayout.animation(keyPath: "position").mass).squareRoot()
        return 1 - (1 + omega * seconds) * exp(-omega * seconds)
    }

    private func renderLeaf(
        _ leaf: CaptureLeaf, columns: Int, rows: Int, size pixels: (width: Int, height: Int)?, active: Bool
    ) throws(CaptureError) -> LeafRenderer? {
        guard let pixels else { return nil }
        do {
            let terminal = try Terminal(columns: columns, rows: rows, scrollbackLimitBytes: 0)
            try terminal.resize(columns: columns, rows: rows, cellWidthPixels: metrics.width, cellHeightPixels: metrics.height)
            let surface = try LeafRenderer(
                renderer: renderer, pointSize: metrics.pointSize, scale: metrics.scale, width: pixels.width,
                height: pixels.height, theme: RenderTheme(appearance))
            surface.isActive = active
            try surface.attach(terminal)
            terminal.write(leaf.content)
            _ = try surface.render()
            return surface
        } catch let error as TerminalError {
            throw .terminal(error)
        } catch let error as RenderError {
            throw .render(error)
        } catch {
            throw .noContext
        }
    }
}

/// Draws a layer tree offscreen with Core Animation's own renderer into a Metal texture, no window involved.
enum CaptureRenderer {
    /// `scene`'s points count from the top left, as in pli's flipped views. `time`, in media time, is the moment the
    /// renderer plays the scene's animations to; now when nil.
    @MainActor
    static func image(of scene: CALayer, size: CGSize, scale: CGFloat, ground: CGColor,
                      at time: CFTimeInterval? = nil) throws(CaptureError) -> CGImage {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else {
            throw .render(.noMetalDevice)
        }
        let width = Int((size.width * scale).rounded()), height = Int((size.height * scale).rounded())
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: descriptor), let space = CGColorSpace(name: CGColorSpace.sRGB)
        else { throw .render(.textureCreationFailed) }
        let drawing = CARenderer(mtlTexture: texture, options: [kCARendererMetalCommandQueue: queue, kCARendererColorSpace: space])
        let root = CALayer()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        root.anchorPoint = .zero
        root.position = .zero
        root.bounds = CGRect(x: 0, y: 0, width: width, height: height)
        root.backgroundColor = ground
        root.isGeometryFlipped = true
        root.sublayerTransform = CATransform3DMakeScale(scale, scale, 1)
        root.addSublayer(scene)
        CATransaction.commit()
        root.layoutIfNeeded()
        scene.layoutIfNeeded()
        drawing.layer = root
        drawing.bounds = root.bounds
        CATransaction.flush()
        drawing.beginFrame(atTime: time ?? CACurrentMediaTime(), timeStamp: nil)
        drawing.addUpdate(drawing.bounds)
        drawing.render()
        drawing.endFrame()
        guard let wait = queue.makeCommandBuffer() else { throw .render(.commandBufferFailed("no buffer")) }
        wait.commit()
        wait.waitUntilCompleted()
        scene.removeFromSuperlayer()
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        texture.getBytes(&bytes, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        // The renderer writes its first row at the bottom of the tree.
        var rows = [UInt8](repeating: 0, count: bytes.count)
        for row in 0..<height {
            let from = (height - 1 - row) * width * 4
            rows.replaceSubrange((row * width * 4)..<((row + 1) * width * 4), with: bytes[from..<(from + width * 4)])
        }
        let info = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        guard let context = CGContext(
            data: &rows, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space, bitmapInfo: info),
            let image = context.makeImage()
        else { throw .noContext }
        return image
    }
}
