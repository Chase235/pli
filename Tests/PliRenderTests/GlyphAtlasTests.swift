import Metal
import Testing
import PliRender

@Suite struct GlyphAtlasTests {
    let device: any MTLDevice

    init() throws {
        device = try #require(MTLCreateSystemDefaultDevice())
    }

    private func insertSolid(
        _ atlas: GlyphAtlas, key: UInt32, kind: GlyphAtlas.Kind = .grayscale, width: Int, height: Int, value: UInt8
    ) throws -> GlyphAtlas.Region {
        let bytesPerPixel = kind == .grayscale ? 1 : 4
        let pixels = [UInt8](repeating: value, count: width * height * bytesPerPixel)
        return try pixels.withUnsafeBytes { raw in
            try atlas.insert(
                GlyphAtlas.Key(font: 1, glyph: key), kind: kind,
                width: width, height: height, pixels: raw, bytesPerRow: width * bytesPerPixel)
        }
    }

    private func readGray(_ atlas: GlyphAtlas, _ region: GlyphAtlas.Region) -> [UInt8] {
        var out = [UInt8](repeating: 0, count: region.width * region.height)
        out.withUnsafeMutableBytes { raw in
            if let base = raw.baseAddress {
                atlas.grayscaleTexture.getBytes(
                    base, bytesPerRow: region.width,
                    from: MTLRegionMake2D(region.x, region.y, region.width, region.height), mipmapLevel: 0)
            }
        }
        return out
    }

    @Test func regionsNeverOverlapAndStayInside() throws {
        let atlas = try GlyphAtlas(device: device, grayscaleSide: 256)
        var regions: [GlyphAtlas.Region] = []
        for i in 0..<300 {
            let w = 3 + (i * 7) % 13
            let h = 5 + (i * 11) % 17
            regions.append(try insertSolid(atlas, key: UInt32(i), width: w, height: h, value: 1))
        }
        for r in regions {
            #expect(r.x >= 0 && r.y >= 0)
            #expect(r.x + r.width <= atlas.grayscaleSide && r.y + r.height <= atlas.grayscaleSide)
        }
        for i in regions.indices {
            for j in regions.indices where j > i {
                let a = regions[i], b = regions[j]
                let apart = a.x + a.width <= b.x || b.x + b.width <= a.x || a.y + a.height <= b.y || b.y + b.height <= a.y
                #expect(apart, "regions \(i) and \(j) overlap")
            }
        }
        #expect(atlas.count == 300)
    }

    @Test func lookupReturnsTheInsertedRegion() throws {
        let atlas = try GlyphAtlas(device: device)
        let region = try insertSolid(atlas, key: 42, width: 6, height: 9, value: 200)
        #expect(atlas.region(for: GlyphAtlas.Key(font: 1, glyph: 42)) == region)
        #expect(atlas.region(for: GlyphAtlas.Key(font: 1, glyph: 43)) == nil)
        #expect(atlas.region(for: GlyphAtlas.Key(font: 2, glyph: 42)) == nil)
        #expect(readGray(atlas, region).allSatisfy { $0 == 200 })
    }

    @Test func growsByDoublingAndKeepsEarlierGlyphs() throws {
        let atlas = try GlyphAtlas(device: device, grayscaleSide: 64, maxSide: 1024)
        let first = try insertSolid(atlas, key: 0, width: 10, height: 12, value: 77)
        let before = atlas.grayscaleTexture
        var key: UInt32 = 1
        while atlas.grayscaleSide == 64 {
            _ = try insertSolid(atlas, key: key, width: 16, height: 16, value: 9)
            key += 1
        }
        #expect(atlas.grayscaleSide == 128)
        #expect(atlas.grayscaleTexture !== before)
        #expect(atlas.grayscaleTexture.width == 128)
        #expect(atlas.region(for: GlyphAtlas.Key(font: 1, glyph: 0)) == first)
        #expect(readGray(atlas, first).allSatisfy { $0 == 77 })
    }

    @Test func reportsFullAtTheLargestSide() throws {
        let atlas = try GlyphAtlas(device: device, grayscaleSide: 64, colorSide: 64, maxSide: 128)
        #expect(throws: RenderError.atlasFull) {
            for key in 0..<1000 {
                _ = try insertSolid(atlas, key: UInt32(key), width: 16, height: 16, value: 1)
            }
        }
        #expect(atlas.grayscaleSide == 128)
    }

    @Test func theColorPageStopsAtHalfTheGrayscaleSide() throws {
        let atlas = try GlyphAtlas(device: device, grayscaleSide: 64, colorSide: 64, maxSide: 256)
        #expect(atlas.maxColorSide == 128)
        #expect(throws: RenderError.atlasFull) {
            for key in 0..<1000 {
                _ = try insertSolid(atlas, key: UInt32(key), kind: .color, width: 16, height: 16, value: 1)
            }
        }
        #expect(atlas.colorSide == 128)
        #expect(throws: RenderError.glyphTooLarge(width: 129, height: 4)) {
            _ = try insertSolid(atlas, key: 5000, kind: .color, width: 129, height: 4, value: 1)
        }
    }

    @Test func defaultsKeepBothPagesWithinTheMemoryBudget() throws {
        let atlas = try GlyphAtlas(device: device)
        #expect(atlas.maxSide * atlas.maxSide <= 16 * 1024 * 1024)
        #expect(atlas.maxColorSide * atlas.maxColorSide * 4 <= 16 * 1024 * 1024)
    }

    @Test func rejectsGlyphsLargerThanTheLargestSide() throws {
        let atlas = try GlyphAtlas(device: device, grayscaleSide: 64, colorSide: 64, maxSide: 128)
        #expect(throws: RenderError.glyphTooLarge(width: 129, height: 4)) {
            _ = try insertSolid(atlas, key: 1, width: 129, height: 4, value: 1)
        }
    }

    @Test func resetEmptiesTheAtlasAndBumpsTheGeneration() throws {
        let atlas = try GlyphAtlas(device: device, grayscaleSide: 64)
        while atlas.grayscaleSide == 64 {
            _ = try insertSolid(atlas, key: UInt32(atlas.count), width: 20, height: 20, value: 1)
        }
        let generation = atlas.generation
        try atlas.reset()
        #expect(atlas.generation == generation + 1)
        #expect(atlas.count == 0)
        #expect(atlas.grayscaleSide == 64)
        #expect(atlas.region(for: GlyphAtlas.Key(font: 1, glyph: 0)) == nil)
    }

    @Test func colorGlyphsGoToTheColorTexture() throws {
        let atlas = try GlyphAtlas(device: device)
        let region = try insertSolid(atlas, key: 5, kind: .color, width: 4, height: 4, value: 128)
        #expect(region.kind == .color)
        #expect(atlas.colorTexture.pixelFormat == .bgra8Unorm)
        #expect(atlas.grayscaleTexture.pixelFormat == .r8Unorm)
        var out = [UInt8](repeating: 0, count: 64)
        out.withUnsafeMutableBytes { raw in
            if let base = raw.baseAddress {
                atlas.colorTexture.getBytes(
                    base, bytesPerRow: 16, from: MTLRegionMake2D(region.x, region.y, 4, 4), mipmapLevel: 0)
            }
        }
        #expect(out.allSatisfy { $0 == 128 })
    }

    @Test func emptyGlyphsTakeNoSpace() throws {
        let atlas = try GlyphAtlas(device: device)
        let region = try atlas.insert(
            GlyphAtlas.Key(font: 1, glyph: 32), kind: .grayscale, width: 0, height: 0,
            pixels: UnsafeRawBufferPointer(start: nil, count: 0), bytesPerRow: 0)
        #expect(region.width == 0 && region.height == 0)
        #expect(atlas.region(for: GlyphAtlas.Key(font: 1, glyph: 32)) == region)
    }

    @Test func rejectsShortPixelBuffers() throws {
        let atlas = try GlyphAtlas(device: device)
        let pixels = [UInt8](repeating: 0, count: 10)
        #expect(throws: RenderError.self) {
            try pixels.withUnsafeBytes { raw in
                _ = try atlas.insert(
                    GlyphAtlas.Key(font: 1, glyph: 1), kind: .grayscale,
                    width: 4, height: 4, pixels: raw, bytesPerRow: 4)
            }
        }
    }

    @Test(arguments: [0, 3, 100, 32768])
    func rejectsSidesThatAreNotPowersOfTwoInRange(side: Int) {
        #expect(throws: RenderError.invalidAtlasSize(side)) {
            _ = try GlyphAtlas(device: device, grayscaleSide: side)
        }
    }
}

@Suite struct AtlasGrowthRenderingTests {
    @Test func glyphsDrawnBeforeGrowthDrawTheSameAfter() throws {
        let renderer = try Renderer(grayscaleAtlasSide: 64, colorAtlasSide: 64, maxAtlasSide: 2048)
        let f = try Fixture(columns: 40, rows: 6, scale: 2, renderer: renderer)
        let before = try f.draw("\u{1b}[?25lpli")
        let side = renderer.atlas.grayscaleSide
        var text = "\u{1b}[2;1H"
        for cp in 0x41...0x7A { text += String(UnicodeScalar(UInt8(cp))) }
        text += "\u{1b}[1m"
        for cp in 0x41...0x7A { text += String(UnicodeScalar(UInt8(cp))) }
        let after = try f.draw(text)
        #expect(renderer.atlas.grayscaleSide > side)
        #expect(renderer.atlas.generation == 0)
        let cells = f.cell(0, 0, span: 3)
        var same = true
        for y in cells.y..<(cells.y + cells.height) {
            for x in cells.x..<(cells.x + cells.width) where before[x, y] != after[x, y] { same = false }
        }
        #expect(same)
    }
}
