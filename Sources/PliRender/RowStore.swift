/// Per-row instances that persist between frames, so a frame rebuilds only its dirty rows.
/// Each cell adds at most one background and four glyph instances: underline, text,
/// strikethrough and overline. Fixed row strides keep the hot loop free of allocation.
///
/// A row's work estimates what the CPU path spends drawing it, in units of one blended glyph
/// pixel: each glyph pixel counts 1, each color glyph pixel 2, each pixel a fill writes a fifth,
/// each background 64 more, and each color drawn over a background the row has not drawn it
/// over before 256, a blend table's worth. One unit took about 0.37 ns on an M5 Pro.
final class RowStore {
    static let glyphsPerCell = 4

    private(set) var columns = 0
    private(set) var rows = 0
    private(set) var rects: UnsafeMutablePointer<RectInstance>
    private(set) var glyphs: UnsafeMutablePointer<GlyphInstance>
    private(set) var widths: UnsafeMutablePointer<UInt8>
    private(set) var rectCounts: UnsafeMutablePointer<Int>
    private(set) var glyphCounts: UnsafeMutablePointer<Int>
    private(set) var work: UnsafeMutablePointer<Int>

    init() {
        rects = .allocate(capacity: 1)
        glyphs = .allocate(capacity: 1)
        widths = .allocate(capacity: 1)
        rectCounts = .allocate(capacity: 1)
        glyphCounts = .allocate(capacity: 1)
        work = .allocate(capacity: 1)
        rectCounts[0] = 0
        glyphCounts[0] = 0
        work[0] = 0
    }

    deinit {
        free()
    }

    func resize(columns: Int, rows: Int) {
        guard columns != self.columns || rows != self.rows else { return }
        free()
        let cells = max(1, columns * rows)
        rects = .allocate(capacity: cells)
        glyphs = .allocate(capacity: cells * Self.glyphsPerCell)
        widths = .allocate(capacity: cells)
        widths.initialize(repeating: 0, count: cells)
        rectCounts = .allocate(capacity: max(1, rows))
        rectCounts.initialize(repeating: 0, count: max(1, rows))
        glyphCounts = .allocate(capacity: max(1, rows))
        glyphCounts.initialize(repeating: 0, count: max(1, rows))
        work = .allocate(capacity: max(1, rows))
        work.initialize(repeating: 0, count: max(1, rows))
        self.columns = columns
        self.rows = rows
    }

    func setCounts(row: Int, rects: Int, glyphs: Int, work: Int) {
        rectCounts[row] = rects
        glyphCounts[row] = glyphs
        self.work[row] = work
    }

    private func free() {
        rects.deallocate()
        glyphs.deallocate()
        widths.deallocate()
        rectCounts.deallocate()
        glyphCounts.deallocate()
        work.deallocate()
    }
}
