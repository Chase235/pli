import Darwin
import IOSurface
import PliTerminal

/// Draws instances straight into a locked BGRA IOSurface, pixel for pixel what the shaders draw.
/// Opaque rectangles fill with plain stores and glyph coverage blends by hand from the atlas's
/// CPU copies, because one Core Graphics call per glyph or per cell background costs more than
/// a whole row's budget. Each blend computes the shaders' premultiplied source-over, alpha
/// included, so glyphs on a clear ground keep their coverage, and rounds once, where the GPU
/// rounds from half precision, so the two paths differ by at most 1 in 255 for each partly
/// covered instance that lands on a pixel.
struct CPUPainter {
    private let base: UnsafeMutableRawPointer
    private let stride: Int
    private let width: Int
    private let height: Int
    private let padding: Int
    private let cellWidth: Int
    private let cellHeight: Int
    private let gray: (base: UnsafePointer<UInt8>, side: Int)
    private let color: (base: UnsafePointer<UInt8>, side: Int)
    private let tables: BlendTables

    /// Draws into `surface`, which the caller has locked for writing.
    init(surface: IOSurfaceRef, padding: Int, metrics: CellMetrics, atlas: GlyphAtlas, tables: BlendTables) {
        base = IOSurfaceGetBaseAddress(surface)
        stride = IOSurfaceGetBytesPerRow(surface)
        width = IOSurfaceGetWidth(surface)
        height = IOSurfaceGetHeight(surface)
        self.padding = padding
        cellWidth = metrics.width
        cellHeight = metrics.height
        gray = atlas.pixels(.grayscale)
        color = atlas.pixels(.color)
        self.tables = tables
    }

    static func word(_ rgb: RGB) -> UInt32 {
        UInt32(rgb.blue) | UInt32(rgb.green) << 8 | UInt32(rgb.red) << 16 | 0xFF00_0000
    }

    /// The band of surface pixels one grid row covers, across the whole width.
    func band(row: Int) -> (top: Int, bottom: Int)? {
        let top = padding + row * cellHeight
        let bottom = min(top + cellHeight, height)
        return top < bottom ? (top, bottom) : nil
    }

    /// Fills a rectangle of surface pixels with an opaque color.
    func fill(x: Int, y: Int, width w: Int, height h: Int, _ rgb: RGB) {
        fill(x: x, y: y, width: w, height: h, word: Self.word(rgb))
    }

    /// Fills a rectangle of surface pixels with one premultiplied pixel, 0 for clear.
    func fill(x: Int, y: Int, width w: Int, height h: Int, word: UInt32) {
        let left = max(0, x), right = min(width, x + w)
        let top = max(0, y), bottom = min(height, y + h)
        guard left < right, top < bottom else { return }
        var word = word
        let bytes = (right - left) * 4
        for y in top..<bottom { memset_pattern4(row(y) + left, &word, bytes) }
    }

    /// A background or block cursor, placed on the grid as the rect shader places it.
    func draw(_ rect: RectInstance) {
        let rgb = RGB(
            red: UInt8(truncatingIfNeeded: rect.color), green: UInt8(truncatingIfNeeded: rect.color >> 8),
            blue: UInt8(truncatingIfNeeded: rect.color >> 16))
        fill(x: padding + Int(rect.x), y: padding + Int(rect.y), width: Int(rect.width), height: Int(rect.height), rgb)
    }

    /// One glyph, decoration or solid cursor piece, clipped as the glyph shader clips it.
    /// `recolor` replaces the color of a recolorable glyph under a block cursor.
    func draw(_ g: GlyphInstance, recolor: RGB?) {
        let cellLeft = Int(g.column) * cellWidth, cellTop = Int(g.row) * cellHeight
        let x = Int(g.x), y = Int(g.y)
        var x0 = x, x1 = x + Int(g.width)
        if g.flags & GlyphFlag.clipX != 0 {
            x0 = max(x0, cellLeft)
            x1 = min(x1, cellLeft + cellWidth * Int(g.span))
        }
        let y0 = max(y, cellTop), y1 = min(y + Int(g.height), cellTop + cellHeight)
        let left = max(0, padding + x0), right = min(width, padding + x1)
        let top = max(0, padding + y0), bottom = min(height, padding + y1)
        guard left < right, top < bottom else { return }

        var r = UInt32(truncatingIfNeeded: g.color) & 0xFF
        var gr = UInt32(truncatingIfNeeded: g.color >> 8) & 0xFF
        var b = UInt32(truncatingIfNeeded: g.color >> 16) & 0xFF
        let a = UInt32(truncatingIfNeeded: g.color >> 24) & 0xFF
        if let recolor, g.flags & GlyphFlag.recolor != 0 {
            r = UInt32(recolor.red)
            gr = UInt32(recolor.green)
            b = UInt32(recolor.blue)
        }
        let mode = g.flags & 3
        if mode == GlyphFlag.solid {
            blendSolid(left, top, right, bottom, r: r, g: gr, b: b, a: a)
        } else if mode == GlyphFlag.color {
            blendColor(left, top, right, bottom, glyph: g, alpha: a)
        } else {
            blendCoverage(left, top, right, bottom, glyph: g, r: r, g: gr, b: b, a: a)
        }
    }

    private func row(_ y: Int) -> UnsafeMutablePointer<UInt32> {
        (base + y * stride).assumingMemoryBound(to: UInt32.self)
    }

    // Each channel is (source * 65025 premultiplied + destination * (65025 - k) + 32512) / 65025,
    // with k the source alpha times 65025, rounded once. Alpha follows the same rule, so an
    // opaque destination stays opaque and a clear one takes the source's coverage.
    @inline(__always)
    static func blend(_ d: UInt32, r: UInt32, g: UInt32, b: UInt32, k: UInt32) -> UInt32 {
        let inverse = 65025 - k
        let nb = (b + (d & 0xFF) * inverse + 32512) / 65025
        let ng = (g + ((d >> 8) & 0xFF) * inverse + 32512) / 65025
        let nr = (r + ((d >> 16) & 0xFF) * inverse + 32512) / 65025
        let na = (255 * k + (d >> 24) * inverse + 32512) / 65025
        return nb | ng << 8 | nr << 16 | na << 24
    }

    private func blendSolid(_ left: Int, _ top: Int, _ right: Int, _ bottom: Int, r: UInt32, g: UInt32, b: UInt32, a: UInt32) {
        let k = a * 255
        for y in top..<bottom {
            let line = row(y)
            for x in left..<right {
                line[x] = Self.blend(line[x], r: r * k, g: g * k, b: b * k, k: k)
            }
        }
    }

    private func blendCoverage(
        _ left: Int, _ top: Int, _ right: Int, _ bottom: Int, glyph g: GlyphInstance,
        r: UInt32, g green: UInt32, b: UInt32, a: UInt32
    ) {
        // Most of a glyph's box shows one color, the field or its cell's background, and the
        // corner pixel shows it before the glyph draws.
        let under = row(top)[left]
        let table = tables.table(r: r, g: green, b: b, a: a, over: under)
        let side = gray.side
        let sourceX = Int(g.atlasX) - padding - Int(g.x)
        let sourceY = Int(g.atlasY) - padding - Int(g.y)
        for y in top..<bottom {
            let line = row(y)
            let source = gray.base + (sourceY + y) * side + sourceX
            for x in left..<right {
                let coverage = source[x]
                let d = line[x]
                if d == under {
                    // No coverage leaves a pixel as it was, clear or not.
                    if coverage == 0 { continue }
                    var value = table[Int(coverage)]
                    if value == 0 {
                        let k = a * UInt32(coverage)
                        value = Self.blend(under, r: r * k, g: green * k, b: b * k, k: k)
                        table[Int(coverage)] = value
                    }
                    line[x] = value
                } else if coverage != 0 {
                    let k = a * UInt32(coverage)
                    line[x] = Self.blend(d, r: r * k, g: green * k, b: b * k, k: k)
                }
            }
        }
    }

    private func blendColor(_ left: Int, _ top: Int, _ right: Int, _ bottom: Int, glyph g: GlyphInstance, alpha a: UInt32) {
        let side = color.side
        let sourceX = Int(g.atlasX) - padding - Int(g.x)
        let sourceY = Int(g.atlasY) - padding - Int(g.y)
        let scale = a * 255
        for y in top..<bottom {
            let line = row(y)
            let source = UnsafeRawPointer(color.base + ((sourceY + y) * side + sourceX) * 4)
                .assumingMemoryBound(to: UInt32.self)
            for x in left..<right {
                let texel = source[x]
                let sa = texel >> 24
                if sa == 0 { continue }
                // An opaque texel at full alpha blends to itself.
                if sa == 255, a == 255 {
                    line[x] = texel
                    continue
                }
                let k = sa * a
                line[x] = Self.blend(
                    line[x], r: ((texel >> 16) & 0xFF) * scale, g: ((texel >> 8) & 0xFF) * scale,
                    b: (texel & 0xFF) * scale, k: k)
            }
        }
    }
}

/// Source-over results of one color over one destination color, by coverage, kept for the
/// pairs a screen draws, so a glyph pixel over the color under its glyph costs one load. A table
/// fills as glyphs ask for its entries, so a pair drawn once costs no more than blending its
/// pixels directly. Tables sit in sets of four chosen by a hash of the pair, so a screen with
/// more colors than the cache holds replaces a few tables, never all of them.
final class BlendTables {
    static let sets = 16
    static let ways = 4
    /// No pair has this key: a premultiplied destination never holds a channel above its alpha.
    static let empty: UInt64 = 0x00FF_FFFF
    /// The destination's whole word, alpha included, so a clear pixel and an opaque black one
    /// never share a table.
    private var keys = [UInt64](repeating: empty, count: sets * ways)
    private var victims = [Int](repeating: 0, count: sets)
    private let entries: UnsafeMutablePointer<UInt32>
    private var last = 0

    init() {
        entries = .allocate(capacity: Self.sets * Self.ways * 256)
        entries.initialize(repeating: 0, count: Self.sets * Self.ways * 256)
    }

    deinit {
        entries.deallocate()
    }

    /// The table for one color over `destination`. An entry of 0 is not filled yet. Only faint
    /// coverage over a clear pixel blends to 0, and refilling that entry gives 0 again.
    func table(r: UInt32, g: UInt32, b: UInt32, a: UInt32, over destination: UInt32) -> UnsafeMutablePointer<UInt32> {
        let key = UInt64(r | g << 8 | b << 16 | a << 24) << 32 | UInt64(destination)
        if keys[last] == key { return entries + last * 256 }
        let set = Int((key &* 0x9E37_79B9_7F4A_7C15) >> 60)
        let first = set * Self.ways
        for index in first..<(first + Self.ways) where keys[index] == key {
            last = index
            return entries + index * 256
        }
        let index = first + victims[set]
        victims[set] = (victims[set] + 1) % Self.ways
        keys[index] = key
        last = index
        let table = entries + index * 256
        table.update(repeating: 0, count: 256)
        return table
    }
}
