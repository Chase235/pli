import AppKit
import CoreImage
import Metal
import PliDesign
import PliRender
import QuartzCore

/// What a settings capture shows.
public struct SettingsScene: Sendable {
    public var icon: AppIcon = .field
    public var hoveredIcon: AppIcon?
    public var pointSize = 13
    public var framesShowingText = 3
    /// The line under the text size, as settings writes it for that many frames.
    public var note: String { SettingsModel.textNote(frames: framesShowingText) }
    public var option: OptionKey = .both
    public var focusIcon = false

    public init() {}
}

/// A scrim and a card over a canvas scene, for the review captures of SPEC 16.2. Core Animation's own renderer draws the
/// scrim's filter, the card and its three shadow layers over the scene. It runs on synthetic sessions only.
extension CanvasCapture {
    /// The scene with the scrim and a card of `cardSize` centered over it. `populate` puts the card's content in once
    /// the card is in the tree. `blurDrawn` says whether the renderer drew the scrim's blur itself.
    func renderOverlayCard(
        over scene: CaptureScene, window: CGSize, cardSize: CGSize, populate: (CardLayer) -> Void
    ) throws(CaptureError) -> (image: CGImage, blurDrawn: Bool) {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
              let space = CGColorSpace(name: CGColorSpace.sRGB)
        else { throw .render(.noMetalDevice) }
        let ground = scene.image
        let width = ground.width, height = ground.height
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: descriptor) else { throw .render(.textureCreationFailed) }
        let renderer = CARenderer(mtlTexture: texture, options: [kCARendererMetalCommandQueue: queue, kCARendererColorSpace: space])
        let tokens = appearance.tokens
        let card = CardLayer()
        let root = CALayer()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        root.anchorPoint = .zero
        root.position = .zero
        root.bounds = CGRect(x: 0, y: 0, width: width, height: height)
        root.isGeometryFlipped = true
        let stage = CALayer()
        stage.anchorPoint = .zero
        stage.bounds = CGRect(origin: .zero, size: window)
        stage.position = .zero
        stage.sublayerTransform = CATransform3DMakeScale(scale, scale, 1)
        let backdrop = CALayer()
        backdrop.anchorPoint = .zero
        backdrop.bounds = stage.bounds
        backdrop.position = .zero
        backdrop.contents = ground
        let scrim = CALayer()
        scrim.anchorPoint = .zero
        scrim.bounds = stage.bounds
        scrim.position = .zero
        let blur = CIFilter(name: "CIGaussianBlur")
        blur?.setValue(appearance.scrim.blur * scale, forKey: kCIInputRadiusKey)
        scrim.backgroundFilters = blur.map { [$0] }
        scrim.backgroundColor = tokens[.bg].copy(alpha: appearance.scrim.tint)
        card.appearance = appearance
        card.setLevel(.overlay)
        card.frame = CGRect(
            x: ((window.width - cardSize.width) / 2).rounded(), y: ((window.height - cardSize.height) / 2).rounded(),
            width: cardSize.width, height: cardSize.height)
        stage.addSublayer(backdrop)
        stage.addSublayer(scrim)
        stage.addSublayer(card)
        root.addSublayer(stage)
        CATransaction.commit()
        populate(card)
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
        // A corner far from the card shows whether the sharp dot grid survived under the tint.
        return (image, Self.isBlurred(rows, width: width, height: height, scale: scale))
    }

    /// The scene with settings' scrim and card over it.
    public func renderSettings(
        over scene: CaptureScene, window: CGSize, state: SettingsScene
    ) throws(CaptureError) -> (image: CGImage, blurDrawn: Bool) {
        let layers = SettingsLayer()
        var drawing = SettingsDrawing(palette: appearance, icon: state.icon, hoveredIcon: state.hoveredIcon)
        drawing.sizeText = "\(state.pointSize) pt"
        drawing.note = state.note
        drawing.showsReset = state.pointSize != Int(Typography.grid)
        drawing.option = state.option
        drawing.version = "pli 0.1.0 (1)"
        drawing.scale = scale
        drawing.focused = .icon(state.icon)
        drawing.showsFocus = state.focusIcon
        return try renderOverlayCard(over: scene, window: window, cardSize: SettingsGeometry().size) { card in
            card.content.addSublayer(layers)
            layers.update(drawing)
        }
    }

    /// The dot grid is one pixel pairs of 1.5 pt dots on a 16 pt pitch, so a blurred corner has far less local contrast.
    private static func isBlurred(_ rows: [UInt8], width: Int, height: Int, scale: CGFloat) -> Bool {
        var spread = 0
        let side = Int(160 * scale)
        let x0 = width - side - 4, y0 = height - side - 4
        for y in y0..<(y0 + side) {
            for x in x0..<(x0 + side - 1) {
                let a = Int(rows[(y * width + x) * 4]), b = Int(rows[(y * width + x + 1) * 4])
                spread = max(spread, abs(a - b))
            }
        }
        return spread < 3
    }
}
