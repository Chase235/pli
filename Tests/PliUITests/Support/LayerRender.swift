import CoreGraphics
import Foundation
import ImageIO
import Metal
import PliRender
import PliTerminal
import QuartzCore

/// A layer tree drawn offscreen by Core Animation's own renderer, which draws the shadows that `render(in:)` skips
/// (SPEC 16.2). Points count from the top left, as in pli's flipped views.
struct LayerRender {
    let width: Int
    let height: Int
    let scale: CGFloat
    private let bytes: [UInt8]

    /// Draws `scene`, `size` points across, at `scale`, over `ground`.
    init(_ scene: CALayer, size: CGSize, scale: CGFloat, ground: CGColor, flippedRoot: Bool = true) throws {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else {
            throw RenderError.noMetalDevice
        }
        width = Int((size.width * scale).rounded())
        height = Int((size.height * scale).rounded())
        self.scale = scale
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: descriptor),
              let space = CGColorSpace(name: CGColorSpace.sRGB)
        else { throw RenderError.textureCreationFailed }
        let renderer = CARenderer(
            mtlTexture: texture, options: [kCARendererMetalCommandQueue: queue, kCARendererColorSpace: space])
        let root = CALayer()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        root.anchorPoint = .zero
        root.position = .zero
        root.bounds = CGRect(x: 0, y: 0, width: width, height: height)
        root.backgroundColor = ground
        root.isGeometryFlipped = flippedRoot
        root.sublayerTransform = CATransform3DMakeScale(scale, scale, 1)
        root.addSublayer(scene)
        CATransaction.commit()
        root.layoutIfNeeded()
        scene.layoutIfNeeded()
        renderer.layer = root
        renderer.bounds = root.bounds
        CATransaction.flush()
        renderer.beginFrame(atTime: CACurrentMediaTime(), timeStamp: nil)
        renderer.addUpdate(renderer.bounds)
        renderer.render()
        renderer.endFrame()
        guard let wait = queue.makeCommandBuffer() else { throw RenderError.commandBufferFailed("no buffer") }
        wait.commit()
        wait.waitUntilCompleted()
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        texture.getBytes(&bytes, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        self.bytes = bytes
        scene.removeFromSuperlayer()
    }

    /// Writes the render for a person to look at when PLI_RENDER_PNG_DIR names a folder.
    func save(_ name: String) {
        guard let folder = ProcessInfo.processInfo.environment["PLI_RENDER_PNG_DIR"] else { return }
        var rows = [UInt8](repeating: 0, count: bytes.count)
        for row in 0..<height {
            let from = (height - 1 - row) * width * 4
            rows.replaceSubrange((row * width * 4)..<((row + 1) * width * 4), with: bytes[from..<(from + width * 4)])
        }
        let info = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: &rows, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
                bitmapInfo: info),
              let image = context.makeImage(),
              let destination = CGImageDestinationCreateWithURL(
                URL(fileURLWithPath: folder).appendingPathComponent("\(name).png") as CFURL, "public.png" as CFString, 1, nil)
        else { return }
        CGImageDestinationAddImage(destination, image, nil)
        CGImageDestinationFinalize(destination)
    }

    /// The pixel at a point, counted from the top left.
    subscript(x: CGFloat, y: CGFloat) -> RGB {
        let column = min(width - 1, max(0, Int(x * scale)))
        let row = min(height - 1, max(0, Int(y * scale)))
        // The renderer writes its first row at the bottom of the tree.
        let i = ((height - 1 - row) * width + column) * 4
        return RGB(red: bytes[i + 2], green: bytes[i + 1], blue: bytes[i])
    }
}
