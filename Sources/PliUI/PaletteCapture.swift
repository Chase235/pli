import AppKit
import ImageIO
import Metal
import PliDesign
import PliRender
import QuartzCore

/// The open palette over a canvas scene, for the review captures of SPEC 16.2. Core Animation's own renderer draws the
/// card with its three shadow layers over the scene, which a bitmap draw of a layer skips, and the header, field and
/// rows draw over it through AppKit at the scene's scale. It runs on synthetic sessions only.
extension CanvasCapture {
    /// The entries a capture lists: every command of the catalog that has a key or a menu line, then these frames.
    public static func sampleEntries(frames: [(repository: String, worktree: String)]) -> [PaletteEntry] {
        var entries = CommandCatalog.all.filter { spec in
            spec.id != .commandPalette && !spec.id.rawValue.hasPrefix("frame.select.")
        }.map { spec in
            PaletteEntry(
                id: "command.\(spec.id)", kind: .command, title: spec.title.replacingOccurrences(of: "…", with: ""),
                shortcut: spec.shortcut, run: {})
        }
        entries += frames.enumerated().map { index, frame in
            PaletteEntry(
                id: "frame.\(index + 1)", kind: .frame, title: "Frame \(index + 1)", detail: "\(frame.repository) / \(frame.worktree)",
                shortcut: index < 9 ? KeyEquivalent("\(index + 1)") : nil, run: {})
        }
        return entries
    }

    /// The scene with the palette open on `query`, the selection on the top row. A card that reuses the palette's
    /// gives its own header, hint and empty line.
    public func renderPalette(
        over scene: CaptureScene, window: CGSize, entries: [PaletteEntry], query: String, header: String? = nil,
        hint: String? = nil, empty: String? = nil
    ) throws(CaptureError) -> CGImage {
        let model = PaletteModel(entries: entries, recency: PaletteRecency())
        model.query = query
        let card = PaletteCardView(frame: .zero)
        if let header { card.header.stringValue = header }
        if let hint { card.field.hint = hint }
        if let empty { card.rows.emptyText = empty }
        card.palette = appearance
        card.model = model
        card.field.stringValue = query
        card.place(in: window)
        let frame = card.frame
        let width = scene.image.width, height = scene.image.height
        guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { throw .noContext }
        let base = try Self.compose(scene.image, card: frame, appearance: appearance, scale: scale, window: window)
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { throw .noContext }
        context.draw(base, in: CGRect(x: 0, y: 0, width: width, height: height))
        // The view flips itself, so the context stays upright, with the card's bottom left as its origin.
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: frame.minX, y: window.height - frame.maxY)
        let graphics = NSGraphicsContext(cgContext: context, flipped: false)
        card.contents.displayIgnoringOpacity(card.contents.bounds, in: graphics)
        guard let image = context.makeImage() else { throw .noContext }
        return image
    }

    /// The scene under a card drawn by Core Animation, shadows included, on the card's own frame.
    private static func compose(
        _ ground: CGImage, card frame: CGRect, appearance: Appearance, scale: CGFloat, window: CGSize
    ) throws(CaptureError) -> CGImage {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
              let space = CGColorSpace(name: CGColorSpace.sRGB)
        else { throw .render(.noMetalDevice) }
        let width = ground.width, height = ground.height
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: descriptor) else { throw .render(.textureCreationFailed) }
        let renderer = CARenderer(mtlTexture: texture, options: [kCARendererMetalCommandQueue: queue, kCARendererColorSpace: space])
        let root = CALayer()
        let card = CardLayer()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        root.anchorPoint = .zero
        root.position = .zero
        root.bounds = CGRect(x: 0, y: 0, width: width, height: height)
        root.isGeometryFlipped = true
        let scene = CALayer()
        scene.anchorPoint = .zero
        scene.bounds = CGRect(origin: .zero, size: window)
        scene.position = .zero
        scene.sublayerTransform = CATransform3DMakeScale(scale, scale, 1)
        let backdrop = CALayer()
        backdrop.anchorPoint = .zero
        backdrop.bounds = CGRect(origin: .zero, size: window)
        backdrop.position = .zero
        backdrop.contents = ground
        card.appearance = appearance
        card.setLevel(.overlay)
        card.frame = frame
        scene.addSublayer(backdrop)
        scene.addSublayer(card)
        root.addSublayer(scene)
        CATransaction.commit()
        root.layoutIfNeeded()
        card.layoutIfNeeded()
        renderer.layer = root
        renderer.bounds = root.bounds
        CATransaction.flush()
        renderer.beginFrame(atTime: CACurrentMediaTime(), timeStamp: nil)
        renderer.addUpdate(renderer.bounds)
        renderer.render()
        renderer.endFrame()
        guard let wait = queue.makeCommandBuffer() else { throw .render(.commandBufferFailed("no buffer")) }
        wait.commit()
        wait.waitUntilCompleted()
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        texture.getBytes(&bytes, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        // The renderer writes its first row at the bottom of the tree, so the rows go back in order.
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
