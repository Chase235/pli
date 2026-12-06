import Metal
@testable import PliRender
import Testing

@Suite struct AtlasCopyTests {
    @Test func theCPUCopyMatchesEachTexture() throws {
        let device = try #require(MTLCreateSystemDefaultDevice())
        let atlas = try GlyphAtlas(device: device, grayscaleSide: 64, colorSide: 64, maxSide: 256)
        var key: UInt32 = 0
        for kind in [GlyphAtlas.Kind.grayscale, .color] {
            let bytesPerPixel = kind == .grayscale ? 1 : 4
            while (kind == .grayscale ? atlas.grayscaleSide : atlas.colorSide) < 128 {
                let w = 5 + Int(key % 11), h = 7 + Int(key % 13)
                let pixels = (0..<(w * h * bytesPerPixel)).map { UInt8(truncatingIfNeeded: $0 &* 31 &+ Int(key)) }
                _ = try pixels.withUnsafeBytes {
                    try atlas.insert(GlyphAtlas.Key(font: 1, glyph: key), kind: kind, width: w, height: h, pixels: $0,
                                     bytesPerRow: w * bytesPerPixel)
                }
                key += 1
            }
            let texture = kind == .grayscale ? atlas.grayscaleTexture : atlas.colorTexture
            let copy = atlas.pixels(kind)
            #expect(copy.side == texture.width)
            var read = [UInt8](repeating: 0, count: copy.side * copy.side * bytesPerPixel)
            read.withUnsafeMutableBytes { raw in
                guard let base = raw.baseAddress else { return }
                texture.getBytes(base, bytesPerRow: copy.side * bytesPerPixel,
                                 from: MTLRegionMake2D(0, 0, copy.side, copy.side), mipmapLevel: 0)
            }
            let same = read.withUnsafeBufferPointer { buffer in
                (0..<buffer.count).allSatisfy { buffer[$0] == copy.base[$0] }
            }
            #expect(same, "\(kind) copy differs from its texture")
        }
    }
}
