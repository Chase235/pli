import Darwin
@testable import PliRender
import PliTerminal
import Testing

private let hideCursor = "\u{1b}[?25l"

/// Claude Code's status symbols from SPEC 0.2's renderer list. SF Mono draws the dot and the
/// circle itself; Menlo and STIX Two Math draw the rest.
private let statusSymbols: [UInt32] = [0x273B, 0x2736, 0x2733, 0x2722, 0x00B7, 0x23FA, 0x25CF, 0x2726]

private func mallocBytesInUse() -> Int {
    var stats = malloc_statistics_t()
    malloc_zone_statistics(nil, &stats)
    return stats.size_in_use
}

private func hasColor(_ p: Pixels, _ rect: (x: Int, y: Int, width: Int, height: Int)) -> Bool {
    p.count(in: rect) { !$0.isGray } > 0
}

@Suite struct FallbackFaceTests {
    private func set(scale: Double = 2) throws -> (Renderer, FontSet) {
        let renderer = try Renderer()
        return (renderer, try renderer.fontSet(pointSize: 13, scale: scale))
    }

    @Test(arguments: statusSymbols)
    func aStatusSymbolIsATextGlyph(cp: UInt32) throws {
        let (_, set) = try set()
        let glyph = try set.glyph(codepoint: cp, style: 0, wide: false)
        #expect(!glyph.isEmpty)
        #expect(glyph.flags & GlyphFlag.color == 0, "U+\(String(cp, radix: 16)) took the color atlas")
        let face = try #require(set.face(codepoint: cp, style: 0, presentation: .text))
        #expect(face.name != "AppleColorEmoji")
        #expect(!face.replaced)
    }

    @Test func everyBraillePatternIsATextGlyph() throws {
        let (_, set) = try set()
        for cp in UInt32(0x2800)...UInt32(0x28FF) {
            let glyph = try set.glyph(codepoint: cp, style: 0, wide: false)
            #expect(glyph.flags & GlyphFlag.color == 0, "U+\(String(cp, radix: 16)) took the color atlas")
            #expect(glyph.isEmpty == (cp == 0x2800), "U+\(String(cp, radix: 16))")
            let face = set.face(codepoint: cp, style: 0, presentation: .text)
            #expect(face?.name == "AppleSymbols", "U+\(String(cp, radix: 16)) came from \(face?.name ?? "nothing")")
        }
    }

    @Test func facesComeInTheSpecOrder() throws {
        let (_, set) = try set()
        let cases: [(UInt32, Presentation, String)] = [
            (0x0041, .text, ".AppleSystemUIFontMonospaced-Regular"),
            (0x25CF, .text, ".AppleSystemUIFontMonospaced-Regular"),
            (0x273B, .text, "Menlo-Regular"),
            (0x23FA, .text, "STIXTwoMath-Regular"),
            (0x2801, .text, "AppleSymbols"),
            (0x6C34, .text, "HiraginoSans-W3"),
            (0x4E13, .text, "PingFangSC-Regular"),
            (0xAC00, .text, "AppleSDGothicNeo-Regular"),
            (0x05D0, .text, "CourierNewPSMT"),
            (0x0915, .text, "KohinoorDevanagari-Regular"),
            (0x0E01, .text, "Ayuthaya"),
            (0x0531, .text, "NotoSansArmenian-Regular"),
            (0x1F642, .emoji, "AppleColorEmoji"),
            (0x231A, .emoji, "AppleColorEmoji"),
            (0x231A, .text, "STIXTwoMath-Regular"),
        ]
        for (cp, presentation, name) in cases {
            #expect(set.face(codepoint: cp, style: 0, presentation: presentation)?.name == name, "U+\(String(cp, radix: 16))")
        }
        #expect(set.face(codepoint: 0x41, style: 1, presentation: .text)?.name == ".AppleSystemUIFontMonospaced-Bold")
    }

    /// Scripts main drew through Core Text's search, each from the face that search chose or, for
    /// Devanagari, one in Core Text's own cascade list.
    @Test(arguments: [
        (UInt32(0xAC00), "AppleSDGothicNeo-Regular"), (0xD55C, "AppleSDGothicNeo-Regular"),
        (0x05D0, "CourierNewPSMT"), (0x0627, "CourierNewPSMT"), (0x0915, "KohinoorDevanagari-Regular"),
        (0x0E01, "Ayuthaya"), (0x0531, "NotoSansArmenian-Regular"), (0x10D0, "Menlo-Regular"),
    ])
    func aScriptMainDrewKeepsItsGlyphs(cp: UInt32, name: String) throws {
        let (_, set) = try set()
        let wide = (0xAC00...0xD7A3).contains(cp)
        let face = try #require(set.face(codepoint: cp, style: 0, presentation: .text))
        #expect(face.name == name)
        #expect(!face.replaced)
        let glyph = try set.glyph(codepoint: cp, style: 0, wide: wide)
        let replacement = try set.glyph(codepoint: 0xF0000, style: 0, wide: wide)
        #expect(!glyph.isEmpty)
        #expect(glyph.atlasX != replacement.atlasX || glyph.atlasY != replacement.atlasY)
    }

    @Test func textPresentationNeverReachesTheColorFace() throws {
        let (_, set) = try set()
        // U+1F321 has text presentation by default and only Apple Color Emoji draws it.
        let face = try #require(set.face(codepoint: 0x1F321, style: 0, presentation: .text))
        #expect(face.replaced)
        #expect(face.name == "Menlo-Regular")
        let glyph = try set.glyph(codepoint: 0x1F321, style: 0, wide: false)
        #expect(!glyph.isEmpty && glyph.flags & GlyphFlag.color == 0)
    }

    /// Ethiopic is outside the list.
    @Test func aCodepointNoFaceDrawsShowsTheReplacementGlyph() throws {
        let (_, set) = try set()
        let ethiopic = try set.glyph(codepoint: 0x1200, style: 0, wide: false)
        let unassigned = try set.glyph(codepoint: 0xF0000, style: 0, wide: false)
        #expect(!ethiopic.isEmpty)
        #expect(ethiopic.atlasX == unassigned.atlasX && ethiopic.atlasY == unassigned.atlasY)
        #expect(set.face(codepoint: 0x1200, style: 0, presentation: .text)?.replaced == true)
    }

    @Test func invisibleCodepointsDrawNothing() throws {
        let (_, set) = try set()
        for cp: UInt32 in [0x200B, 0x200D, 0xFE0F, 0x2028, 0x0007, 0x3000] {
            #expect(try set.glyph(codepoint: cp, style: 0, wide: false).isEmpty, "U+\(String(cp, radix: 16))")
        }
    }

    @Test func presentationFollowsTheVariationSelectorThenTheDefault() {
        func of(_ cps: [UInt32]) -> Presentation {
            cps.withUnsafeBufferPointer { Presentation.of($0) }
        }
        #expect(of([0x2733]) == .text)
        #expect(of([0x2733, 0xFE0F]) == .emoji)
        #expect(of([0x231A]) == .emoji)
        #expect(of([0x231A, 0xFE0E]) == .text)
        #expect(of([0x1F44D, 0x1F3FD]) == .emoji)
        #expect(of([0x261D, 0x1F3FD]) == .emoji)
        #expect(of([0x23, 0x20E3]) == .text)
        #expect(of([0x23, 0xFE0F, 0x20E3]) == .emoji)
        #expect(of([0x1F1FA, 0x1F1F8]) == .emoji)
        #expect(of([0x65, 0x301]) == .text)
    }
}

/// Heap counts are process wide and other suites run alongside, so each check takes the
/// smallest of eight short windows: a window with no outside allocation shows only pli's own.
@Suite(.serialized) struct FallbackGrowthTests {
    private static let windowSize = 5_000

    private func set() throws -> (Renderer, FontSet) {
        let renderer = try Renderer()
        return (renderer, try renderer.fontSet(pointSize: 13, scale: 2))
    }

    private func leastGrowth(_ body: () throws -> Void) rethrows -> (least: Int, all: [Int]) {
        try body()
        var growth: [Int] = []
        for _ in 0..<8 {
            let before = mallocBytesInUse()
            try body()
            growth.append(mallocBytesInUse() - before)
        }
        return (growth.min() ?? 0, growth)
    }

    @Test func missingCodepointsNeverGrowCoreTextsCaches() throws {
        let (renderer, set) = try set()
        var next = UInt32(0xF0000)
        let atlasCount = renderer.atlas.count
        let growth = try leastGrowth {
            for _ in 0..<Self.windowSize {
                _ = try set.glyph(codepoint: next, style: Int(next % 4), wide: false)
                next += 1
            }
        }
        print("heap growth over 5,000 missing codepoints: \(growth.least) bytes, the least of \(growth.all)")
        // Asking Core Text to search grew the heap by about 750 KB per window in a probe.
        #expect(growth.least < 128 * 1024)
        #expect(renderer.atlas.count <= atlasCount + 4)
        #expect(set.cachedEntries.codepoints <= FontSet.lookupLimit)
        #expect(set.cachedCapacity.codepoints <= 2 * FontSet.lookupLimit)
    }

    @Test func clustersWithAMissingBaseNeverGrowCoreTextsCaches() throws {
        let (_, set) = try set()
        var next = UInt32(0x100000)
        let growth = try leastGrowth {
            for _ in 0..<Self.windowSize {
                let cluster: [UInt32] = [next, 0x301]
                _ = try cluster.withUnsafeBufferPointer { try set.cluster($0, style: 0, wide: false) }
                next += 1
            }
        }
        print("heap growth over 5,000 clusters with a missing base: \(growth.least) bytes, the least of \(growth.all)")
        // Shaping them with Core Text's own fallback grew the heap by 250 KB or more per window in a probe.
        #expect(growth.least < 128 * 1024)
        #expect(set.cachedEntries.clusters <= FontSet.clusterLimit)
    }
}

@Suite struct FallbackPixelTests {
    @Test(arguments: [1.0, 2.0])
    func statusSymbolsDrawGrayInsideTheirCells(scale: Double) throws {
        let f = try Fixture(columns: 20, rows: 3, scale: scale)
        var text = hideCursor
        for (index, cp) in statusSymbols.enumerated() {
            text += "\u{1b}[1;\(2 * index + 1)H" + String(Character(try #require(Unicode.Scalar(cp))))
        }
        let p = try f.draw(text, name: "status-\(Int(scale))x")
        for index in statusSymbols.indices {
            let cell = f.cell(2 * index, 0)
            #expect(p.count(in: cell) { $0 != pliBackground } > 0, "symbol \(index) drew nothing")
            #expect(!hasColor(p, cell), "symbol \(index) drew in color")
            #expect(p.all(in: f.cell(2 * index + 1, 0)) { $0 == pliBackground }, "symbol \(index) spilled right")
        }
        #expect(p.all(in: f.cell(0, 1, span: 20)) { $0 == pliBackground }, "a symbol spilled down")
    }

    @Test(arguments: [1.0, 2.0])
    func braillePatternsDrawGrayInsideTheirCells(scale: Double) throws {
        let f = try Fixture(columns: 64, rows: 8, scale: scale)
        var text = hideCursor
        for row in 0..<4 {
            text += "\u{1b}[\(2 * row + 1);1H"
            for column in 0..<64 {
                let cp = UInt32(0x2800 + row * 64 + column)
                text += String(Character(try #require(Unicode.Scalar(cp))))
            }
        }
        let p = try f.draw(text, name: "braille-\(Int(scale))x")
        #expect(!hasColor(p, (0, 0, p.width, p.height)))
        for row in 0..<4 {
            #expect(p.all(in: f.cell(0, 2 * row + 1, span: 64)) { $0 == pliBackground }, "row \(row) spilled down")
            for column in 1..<64 {
                #expect(p.count(in: f.cell(column, 2 * row)) { $0 != pliBackground } > 0, "pattern \(row * 64 + column) drew nothing")
            }
        }
    }

    @Test func onlyEmojiPresentationDrawsInColor() throws {
        let f = try Fixture(columns: 24, rows: 2, scale: 2)
        let samples: [(String, Bool)] = [
            ("\u{2733}", false), ("\u{2733}\u{FE0E}", false), ("\u{2733}\u{FE0F}", true),
            ("\u{23FA}", false), ("\u{23FA}\u{FE0F}", true),
            ("\u{231A}", true), ("\u{231A}\u{FE0E}", false),
            ("\u{2764}", false), ("\u{2764}\u{FE0F}", true),
            ("\u{1F642}", true),
        ]
        var text = hideCursor
        for (index, sample) in samples.enumerated() {
            text += "\u{1b}[1;\(2 * index + 1)H" + sample.0
        }
        let p = try f.draw(text, name: "presentation")
        for (index, sample) in samples.enumerated() {
            let cell = f.cell(2 * index, 0, span: 2)
            #expect(p.count(in: cell) { $0 != pliBackground } > 0, "sample \(index) drew nothing")
            #expect(hasColor(p, cell) == sample.1, "sample \(index) \(sample.1 ? "lost" : "took") color")
        }
    }
}
