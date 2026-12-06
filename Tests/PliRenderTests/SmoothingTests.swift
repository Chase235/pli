import AppKit
import CoreText
import Metal
@testable import PliRender
import Testing

/// SPEC 8.2: font smoothing thickens stems at 1x, the way Ghostty's font-thicken does, and is
/// off at 2x. Coverage is compared against Core Text drawing the same glyphs with smoothing off.
@Suite struct SmoothingTests {
    private let sample = Array("lmWHil|")

    private func atlasCoverage(scale: Double) throws -> Int {
        let renderer = try Renderer()
        let set = try renderer.fontSet(pointSize: 13, scale: scale)
        var total = 0
        for character in sample {
            let cp = try #require(character.unicodeScalars.first).value
            let glyph = try set.glyph(codepoint: cp, style: 0, wide: false)
            var pixels = [UInt8](repeating: 0, count: Int(glyph.width) * Int(glyph.height))
            pixels.withUnsafeMutableBytes { raw in
                guard let base = raw.baseAddress else { return }
                renderer.atlas.grayscaleTexture.getBytes(
                    base, bytesPerRow: Int(glyph.width),
                    from: MTLRegionMake2D(Int(glyph.atlasX), Int(glyph.atlasY), Int(glyph.width), Int(glyph.height)),
                    mipmapLevel: 0)
            }
            total += pixels.reduce(0) { $0 + Int($1) }
        }
        return total
    }

    private func referenceCoverage(scale: Double, smoothing: Bool) throws -> Int {
        let font = NSFont.monospacedSystemFont(ofSize: 13 * scale, weight: .regular) as CTFont
        let side = Int(13 * scale * 3)
        var total = 0
        for character in sample {
            var units = Array(String(character).utf16)
            var glyph: CGGlyph = 0
            #expect(CTFontGetGlyphsForCharacters(font, &units, &glyph, 1))
            var pixels = [UInt8](repeating: 0, count: side * side)
            pixels.withUnsafeMutableBytes { raw in
                guard let context = CGContext(
                    data: raw.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side,
                    space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue)
                else { return }
                context.setAllowsFontSmoothing(true)
                context.setShouldSmoothFonts(smoothing)
                context.setAllowsAntialiasing(true)
                context.setShouldAntialias(true)
                context.setFillColor(gray: 1, alpha: 1)
                var position = CGPoint(x: Double(side) / 3, y: Double(side) / 3)
                CTFontDrawGlyphs(font, &glyph, &position, 1, context)
            }
            total += pixels.reduce(0) { $0 + Int($1) }
        }
        return total
    }

    @Test func oneXGlyphsAreSmoothedAndThickerThanPlainRasterization() throws {
        let drawn = try atlasCoverage(scale: 1)
        let plain = try referenceCoverage(scale: 1, smoothing: false)
        let smoothed = try referenceCoverage(scale: 1, smoothing: true)
        print("1x coverage: atlas \(drawn), plain \(plain), smoothed \(smoothed)")
        #expect(Double(drawn) > Double(plain) * 1.15, "1x stems are no thicker than with smoothing off")
        #expect(abs(Double(drawn) / Double(smoothed) - 1) < 0.03)
    }

    @Test func twoXGlyphsMatchPlainRasterization() throws {
        let drawn = try atlasCoverage(scale: 2)
        let plain = try referenceCoverage(scale: 2, smoothing: false)
        let smoothed = try referenceCoverage(scale: 2, smoothing: true)
        print("2x coverage: atlas \(drawn), plain \(plain), smoothed \(smoothed)")
        #expect(abs(Double(drawn) / Double(plain) - 1) < 0.02, "2x glyphs differ from plain rasterization")
        #expect(Double(smoothed) > Double(plain) * 1.05, "precondition: smoothing would show at 2x")
    }
}
