@testable import PliRender
import Testing

// Private-use and unassigned codepoints all take the one replacement glyph, so they never fill
// the atlas and never reset it. The lookup caches must stay bounded without that reset.
@Suite(.serialized) struct GlyphCacheTests {
    @Test func lookupsStayBoundedWhileTheAtlasHasRoom() throws {
        let renderer = try Renderer()
        let set = try renderer.fontSet(pointSize: 13, scale: 2)
        for cp in UInt32(0xF0001)...UInt32(0xF1388) {
            for style in 0..<FontSet.styles { _ = try set.glyph(codepoint: cp, style: style, wide: false) }
        }
        #expect(renderer.atlas.generation == 0)
        #expect(set.cachedEntries.codepoints <= FontSet.lookupLimit)
        #expect(set.cachedCapacity.codepoints <= 2 * FontSet.lookupLimit)
    }

    @Test func clustersThatDrawNothingStayBounded() throws {
        let renderer = try Renderer()
        let set = try renderer.fontSet(pointSize: 13, scale: 2)
        var cluster: [UInt32] = [0x20, 0, 0]
        for first in UInt32(0)..<UInt32(48) {
            for second in UInt32(0)..<UInt32(48) {
                cluster[1] = 0xE0100 + first
                cluster[2] = 0xE0100 + second
                let glyph = try cluster.withUnsafeBufferPointer { try set.cluster($0, style: 0, wide: false) }
                #expect(glyph.isEmpty)
            }
        }
        #expect(renderer.atlas.generation == 0)
        #expect(set.cachedEntries.clusters <= FontSet.clusterLimit)
    }

    @Test func aCacheEmptiedAtItsLimitResolvesTheSameGlyphsAgain() throws {
        let renderer = try Renderer()
        let set = try renderer.fontSet(pointSize: 13, scale: 2)
        let han = (UInt32(0x6C34)..<UInt32(0x6C34 + 40)).map { $0 }
        let first = try han.map { try set.glyph(codepoint: $0, style: 0, wide: true) }
        let stored = renderer.atlas.count
        for cp in UInt32(0xF0000)..<UInt32(0xF0000) + UInt32(FontSet.lookupLimit) + 8 {
            _ = try set.glyph(codepoint: cp, style: 0, wide: false)
        }
        #expect(set.cachedEntries.codepoints < FontSet.lookupLimit)
        let again = try han.map { try set.glyph(codepoint: $0, style: 0, wide: true) }
        #expect(again.map(\.atlasX) == first.map(\.atlasX) && again.map(\.atlasY) == first.map(\.atlasY))
        #expect(renderer.atlas.count <= stored + 1)
    }

    @Test(arguments: [(UInt32(0x273B), "Menlo-Regular"), (0x0915, "KohinoorDevanagari-Regular")])
    func fallbackGlyphsResolveAgainAfterAnAtlasReset(cp: UInt32, face: String) throws {
        let renderer = try Renderer()
        let set = try renderer.fontSet(pointSize: 13, scale: 2)
        let before = try set.glyph(codepoint: cp, style: 0, wide: false)
        #expect(set.cachedEntries.codepoints > 0)
        try renderer.atlas.reset()
        set.synchronize()
        #expect(set.cachedEntries.codepoints == 0)
        let after = try set.glyph(codepoint: cp, style: 0, wide: false)
        #expect(!after.isEmpty && after.width == before.width && after.height == before.height)
        #expect(set.face(codepoint: cp, style: 0, presentation: .text)?.name == face)
    }
}
