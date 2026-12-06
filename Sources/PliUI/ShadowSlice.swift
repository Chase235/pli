import Accelerate
import CoreGraphics
import Foundation
import PliDesign

/// A card's shadow baked into a nine-slice image, for a card that moves and resizes on a spring (SPEC 15.4). A
/// `shadowPath` keeps the shape it had when it was set, so it cannot follow a frame that changes size additively; an
/// image stretched between fixed corners follows any size the layer takes, on the same additive springs as the
/// rest of the move.
///
/// One image holds one shadow layer: the card's outline, blurred with Core Animation's Gaussian (its radius is the
/// sigma), tinted and set to the layer's alpha. It is drawn straight down in the image's middle and the plate that
/// shows it takes the offset, so the image is the same top and bottom, whichever way the tree above it runs.
enum ShadowSlice {
    struct Baked {
        let image: CGImage
        /// How far the image reaches past the card's outline on every side, in points.
        let margin: CGFloat
        /// The corner's part of the image, from the outline's edge in to the stretched middle, in points.
        let corner: CGFloat

        /// The side of the image in points: both margins, both corners and the one point that stretches.
        var side: CGFloat { 2 * (margin + corner) + 1 }
    }

    private struct Key: Hashable {
        let layer: ShadowLayer
        let scale: CGFloat
    }

    private struct Store {
        var images: [Key: Baked] = [:]
        var builds = 0
    }

    private static let store = LockedStore()

    /// Layers draw on the main thread, but a lock keeps the cache honest if one ever does not.
    private final class LockedStore: @unchecked Sendable {
        // @unchecked: `value` is read and written only while holding `lock`.
        private let lock = NSLock()
        private var value = Store()

        func withValue<T>(_ body: (inout Store) -> T) -> T {
            lock.lock()
            defer { lock.unlock() }
            return body(&value)
        }
    }

    /// How many images have been drawn, for a test to count.
    static var builds: Int { store.withValue { $0.builds } }

    static func baked(_ layer: ShadowLayer, tokens: AppearanceTokens, scale: CGFloat) -> Baked {
        let key = Key(layer: layer, scale: scale)
        if let known = store.withValue({ $0.images[key] }) { return known }
        let baked = bake(layer, tokens: tokens, scale: scale)
        store.withValue {
            $0.images[key] = baked
            $0.builds += 1
        }
        return baked
    }

    private static func bake(_ shadow: ShadowLayer, tokens: AppearanceTokens, scale: CGFloat) -> Baked {
        let sigma = shadow.shadowRadius * scale
        let margin = (3 * shadow.shadowRadius + max(0, shadow.spread)).rounded(.up)
        // A continuous corner reaches 1.53 radii along each edge.
        let corner = (CardShape.extent * (Metrics.cardRadius + shadow.spread)).rounded(.up)
        let side = 2 * (margin + corner) + 1
        let pixels = Int((side * scale).rounded())
        let space = CGColorSpaceCreateDeviceGray()
        var coverage = [UInt8](repeating: 0, count: pixels * pixels)
        coverage.withUnsafeMutableBytes { bytes in
            guard let context = CGContext(
                data: bytes.baseAddress, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: pixels,
                space: space, bitmapInfo: CGImageAlphaInfo.none.rawValue)
            else { return }
            context.scaleBy(x: scale, y: scale)
            let card = CGRect(x: margin, y: margin, width: 2 * corner + 1, height: 2 * corner + 1)
            context.addPath(CardShape.path(in: card.insetBy(dx: -shadow.spread, dy: -shadow.spread), radius: Metrics.cardRadius + shadow.spread))
            context.setFillColor(gray: 1, alpha: 1)
            context.fillPath()
        }
        var field = coverage.map { Float($0) / 255 }
        gaussian(&field, width: pixels, height: pixels, sigma: sigma)
        let color = tokens.shadowColor(shadow)
        let tint = (color.components ?? [0, 0, 0]).map { Float($0) }
        let red = tint[0], green = tint.count > 2 ? tint[1] : tint[0], blue = tint.count > 2 ? tint[2] : tint[0]
        var rgba = [UInt8](repeating: 0, count: pixels * pixels * 4)
        for index in 0..<(pixels * pixels) {
            let a = min(1, max(0, field[index])) * Float(shadow.alpha)
            rgba[index * 4] = UInt8((red * a * 255).rounded())
            rgba[index * 4 + 1] = UInt8((green * a * 255).rounded())
            rgba[index * 4 + 2] = UInt8((blue * a * 255).rounded())
            rgba[index * 4 + 3] = UInt8((a * 255).rounded())
        }
        let provider = CGDataProvider(data: Data(rgba) as CFData)!
        let image = CGImage(
            width: pixels, height: pixels, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: pixels * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: provider,
            decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
        return Baked(image: image, margin: margin, corner: corner)
    }

    /// A separable Gaussian over a field, zero beyond its edges. Each pass is a sum of shifted rows through vDSP, and
    /// the rows pass runs on the transpose, so the bake stays quick on the main thread even in a debug build.
    static func gaussian(_ field: inout [Float], width: Int, height: Int, sigma: CGFloat) {
        guard sigma > 0.01 else { return }
        let reach = Int((3 * sigma).rounded(.up))
        var kernel = (-reach...reach).map { Float(exp(-Double($0 * $0) / Double(2 * sigma * sigma))) }
        let total = kernel.reduce(0, +)
        kernel = kernel.map { $0 / total }
        var down = blurredDown(field, width: width, height: height, kernel: kernel)
        var across = [Float](repeating: 0, count: field.count)
        vDSP_mtrans(down, 1, &across, 1, vDSP_Length(width), vDSP_Length(height))
        down = blurredDown(across, width: height, height: width, kernel: kernel)
        vDSP_mtrans(down, 1, &field, 1, vDSP_Length(height), vDSP_Length(width))
    }

    /// Every row becomes the kernel's weighted sum of the rows around it.
    private static func blurredDown(_ field: [Float], width: Int, height: Int, kernel: [Float]) -> [Float] {
        let reach = kernel.count / 2
        var result = [Float](repeating: 0, count: field.count)
        field.withUnsafeBufferPointer { source in
            result.withUnsafeMutableBufferPointer { target in
                for row in 0..<height {
                    for tap in max(-reach, -row)...min(reach, height - 1 - row) {
                        var weight = kernel[tap + reach]
                        let from = source.baseAddress! + (row + tap) * width
                        let into = target.baseAddress! + row * width
                        vDSP_vsma(from, 1, &weight, into, 1, into, 1, vDSP_Length(width))
                    }
                }
            }
        }
        return result
    }
}
