import AppKit
import PliDesign
import PliTerminal
@testable import PliUI
import Testing

private extension SRGB {
    var rgb: RGB { RGB(red: red, green: green, blue: blue) }
}

private extension RGB {
    func steps(from other: RGB) -> Int {
        max(abs(Int(red) - Int(other.red)), abs(Int(green) - Int(other.green)), abs(Int(blue) - Int(other.blue)))
    }
}

/// The alpha of one pixel of a baked image, counted from the top left.
private func alpha(_ image: CGImage, x: Int, y: Int) -> UInt8 {
    var pixel = [UInt8](repeating: 0, count: 4)
    guard let space = CGColorSpace(name: CGColorSpace.sRGB),
          let context = CGContext(
            data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return 0 }
    context.draw(image, in: CGRect(x: -x, y: y - image.height + 1, width: image.width, height: image.height))
    return pixel[3]
}

private func joinedSliceCard(
    _ appearance: Appearance, style: CardLayer.ShadowStyle, scale: CGFloat = 2, size: CGSize = CGSize(width: 120, height: 80)
) -> (scene: CALayer, card: CardLayer) {
    let scene = CALayer()
    scene.isGeometryFlipped = true
    scene.frame = CGRect(x: 0, y: 0, width: 200, height: 160)
    let card = CardLayer()
    card.appearance = appearance
    card.shadowScale = scale
    card.shadowStyle = style
    scene.addSublayer(card)
    card.frame = CGRect(origin: CGPoint(x: 40, y: 40), size: size)
    card.layoutIfNeeded()
    return (scene, card)
}

@MainActor @Suite struct ShadowSliceTests {
    @Test(arguments: Appearance.allCases, [Elevation.rest, .lifted])
    func aBakedShadowIsSymmetricAndFadesBeforeItsEdge(_ appearance: Appearance, _ level: Elevation) {
        for scale in [1.0, 2.0] as [CGFloat] {
          for shadow in appearance.depth[level] {
            let baked = ShadowSlice.baked(shadow, tokens: appearance.tokens, scale: scale)
            let side = 2 * (baked.margin + baked.corner) + 1
            #expect(baked.image.width == Int(side * scale))
            #expect(baked.image.height == baked.image.width)
            #expect(baked.margin >= 3 * shadow.shadowRadius + shadow.spread, "wide enough for three sigma")
            let middle = baked.image.width / 2
            let expected = Int((shadow.alpha * 255).rounded())
            #expect(abs(Int(alpha(baked.image, x: middle, y: middle)) - expected) <= 2, "full strength inside the card")
            #expect(alpha(baked.image, x: 0, y: middle) <= 1, "nothing at the outer edge")
            #expect(alpha(baked.image, x: middle, y: 0) <= 1)
            let a = alpha(baked.image, x: 3, y: middle), b = alpha(baked.image, x: baked.image.width - 4, y: middle)
            #expect(a == b, "it falls off the same way on both sides")
          }
        }
    }

    /// The blur is the plain separable sum over a kernel cut at three sigma, zero beyond the field's edges.
    @Test(arguments: [0.0, 0.5, 1.5, 4.0] as [CGFloat])
    func theBlurIsTheSeparableGaussianSum(_ sigma: CGFloat) {
        let width = 23
        var field = [Float](repeating: 0, count: width * width)
        for index in field.indices { field[index] = Float((index * 7919) % 101) / 100 }
        var expected = field
        if sigma > 0.01 {
            let reach = Int((3 * sigma).rounded(.up))
            var kernel = (-reach...reach).map { Float(exp(-Double($0 * $0) / Double(2 * sigma * sigma))) }
            let total = kernel.reduce(0, +)
            kernel = kernel.map { $0 / total }
            var across = [Float](repeating: 0, count: field.count)
            for row in 0..<width {
                for column in 0..<width {
                    for tap in -reach...reach where (0..<width).contains(column + tap) {
                        across[row * width + column] += field[row * width + column + tap] * kernel[tap + reach]
                    }
                }
            }
            expected = [Float](repeating: 0, count: field.count)
            for row in 0..<width {
                for column in 0..<width {
                    for tap in -reach...reach where (0..<width).contains(row + tap) {
                        expected[row * width + column] += across[(row + tap) * width + column] * kernel[tap + reach]
                    }
                }
            }
        }
        ShadowSlice.gaussian(&field, width: width, height: width, sigma: sigma)
        for index in field.indices { #expect(abs(field[index] - expected[index]) < 1e-4, "at \(index)") }
    }

    @Test func theSameShadowIsBakedOnce() {
        let shadow = Appearance.graphite.depth.rest[0]
        let first = ShadowSlice.baked(shadow, tokens: Appearance.graphite.tokens, scale: 2)
        let builds = ShadowSlice.builds
        let second = ShadowSlice.baked(shadow, tokens: Appearance.graphite.tokens, scale: 2)
        #expect(first.image === second.image)
        #expect(ShadowSlice.builds == builds)
    }

    @Test(arguments: Appearance.allCases)
    func aSliceCardCastsNoLayerShadowAndRasterizesNothing(_ appearance: Appearance) throws {
        let (_, card) = joinedSliceCard(appearance, style: .slice)
        for level in [Elevation.rest, .lifted] {
            let plates = try #require(card.plates[level])
            #expect(plates.count == appearance.depth[level].count)
            for (plate, shadow) in zip(plates, appearance.depth[level]) {
                #expect(plate.shadowOpacity == 0, "the image is the shadow")
                #expect(plate.shadowPath == nil)
                #expect(!plate.shouldRasterize)
                #expect(plate.contents != nil)
                #expect(plate.contentsScale == 2)
                let baked = ShadowSlice.baked(shadow, tokens: appearance.tokens, scale: 2)
                #expect(plate.frame == CGRect(
                    x: -baked.margin, y: -baked.margin + shadow.offsetY,
                    width: 120 + 2 * baked.margin, height: 80 + 2 * baked.margin))
                let side = 2 * (baked.margin + baked.corner) + 1
                #expect(plate.contentsCenter == CGRect(
                    x: (baked.margin + baked.corner) / side, y: (baked.margin + baked.corner) / side,
                    width: 1 / side, height: 1 / side))
            }
        }
        for plate in card.plates[.overlay] ?? [] {
            #expect(plate.shadowPath != nil, "the overlay keeps its path plates, which never resize")
        }
    }

    @Test func resizingStretchesTheSameImagesAndBakesNothing() throws {
        let (_, card) = joinedSliceCard(.graphite, style: .slice)
        let builds = ShadowSlice.builds
        let plate = try #require(card.plates[.rest]?.first)
        let image = plate.contents
        card.frame = CGRect(x: 40, y: 40, width: 300, height: 220)
        card.layoutIfNeeded()
        #expect(plate.contents as AnyObject === image as AnyObject)
        #expect(ShadowSlice.builds == builds)
        #expect(plate.bounds.width > 300, "the plate follows the card's size")
    }

    @Test(arguments: Appearance.allCases, [1.0, 2.0])
    func aSliceCardLooksLikeAPathCard(_ appearance: Appearance, _ scale: CGFloat) throws {
        for level in [Elevation.rest, .lifted] {
            let path = joinedSliceCard(appearance, style: .path, scale: scale)
            path.card.setLevel(level)
            let slice = joinedSliceCard(appearance, style: .slice, scale: scale)
            slice.card.setLevel(level)
            let ground = appearance.colors.bg.cgColor()
            let a = try LayerRender(path.scene, size: CGSize(width: 200, height: 160), scale: scale, ground: ground)
            let b = try LayerRender(slice.scene, size: CGSize(width: 200, height: 160), scale: scale, ground: ground)
            b.save("slice-\(level)-\(appearance)-\(Int(scale))x")
            for (x, y) in [(100, 124), (100, 128), (100, 134), (100, 150), (100, 38), (100, 30), (30, 80), (36, 80), (38, 126), (168, 128), (35, 125), (165, 125)] {
                let off = a[CGFloat(x), CGFloat(y)].steps(from: b[CGFloat(x), CGFloat(y)])
                #expect(off <= 4, "\(level) \(appearance) \(scale)x at \(x), \(y): path \(a[CGFloat(x), CGFloat(y)]) slice \(b[CGFloat(x), CGFloat(y)])")
            }
        }
    }

    @Test func theSliceFollowsAnAppearanceChange() throws {
        let (scene, card) = joinedSliceCard(.graphite, style: .slice)
        let before = try #require(card.plates[.rest]?.first?.contents)
        card.appearance = .day
        card.layoutIfNeeded()
        let after = try #require(card.plates[.rest]?.first?.contents)
        #expect(before as AnyObject !== after as AnyObject)
        _ = scene
    }
}
