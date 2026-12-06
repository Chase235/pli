import AppKit
import Metal
import PliDesign
import PliRender
import QuartzCore

/// The launch splash drawn offscreen at a moment of its timeline, for the review captures of SPEC 16.2. Core
/// Animation's own renderer plays the real animations to `time`, so a frame shows what the window would.
@MainActor
public enum SplashCapture {
    /// The window's whole area, shadow margin included, over `ground`, which stands in for the desktop.
    public static func render(
        at time: TimeInterval, scale: CGFloat, reducesMotion: Bool = false, ground: SRGB = SRGB(hex: 0x6B6A68), image: CGImage? = nil
    ) throws(CaptureError) -> CGImage {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
              let space = CGColorSpace(name: CGColorSpace.sRGB)
        else { throw .render(.noMetalDevice) }
        let size = Splash.windowSize
        let width = Int((size.width * scale).rounded()), height = Int((size.height * scale).rounded())
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: descriptor) else { throw .render(.textureCreationFailed) }
        let renderer = CARenderer(mtlTexture: texture, options: [kCARendererMetalCommandQueue: queue, kCARendererColorSpace: space])
        let scene = SplashScene(image: image ?? SplashImage.load())
        let stage = CALayer()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        stage.anchorPoint = .zero
        stage.position = .zero
        stage.bounds = CGRect(x: 0, y: 0, width: width, height: height)
        stage.backgroundColor = ground.cgColor()
        stage.sublayerTransform = CATransform3DMakeScale(scale, scale, 1)
        stage.addSublayer(scene.root)
        CATransaction.commit()
        let begin = CACurrentMediaTime()
        scene.play(reducesMotion: reducesMotion, begin: begin, glowEnded: {}, faded: {})
        renderer.layer = stage
        renderer.bounds = stage.bounds
        CATransaction.flush()
        renderer.beginFrame(atTime: begin + time, timeStamp: nil)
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
            let result = context.makeImage()
        else { throw .noContext }
        return result
    }
}
