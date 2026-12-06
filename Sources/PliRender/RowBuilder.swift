import PliTerminal

extension LeafRenderer {
    /// Rebuilds every row, or only the rows the render state marks dirty, and returns how many.
    func rebuildRows(_ state: RenderState, full: Bool, frame: FrameContext) throws(RenderError) -> Int {
        if full {
            for row in 0..<store.rows { store.setCounts(row: row, rects: 0, glyphs: 0, work: 0) }
            pendingRows.removeAll(keepingCapacity: true)
        }
        // Rows still waiting on glyphs are visited with the dirty ones, which takes every row's turn through the
        // iterator, so a frame with none pays nothing for it.
        let revisit = !full && !pendingRows.isEmpty
        var rebuilt = 0
        var failure: RenderError?
        do {
            try state.forEachRow(dirtyOnly: !full && !revisit) { row in
                guard failure == nil, row.y >= 0, row.y < store.rows else { return }
                if revisit, !row.isDirty, !pendingRows.contains(row.y) { return }
                do throws(RenderError) {
                    try buildRow(row, state: state, frame: frame)
                    markChanged(row: row.y)
                    rebuilt += 1
                } catch {
                    failure = error
                }
            }
        } catch {
            throw .terminal(error)
        }
        if let failure { throw failure }
        return full ? store.rows : rebuilt
    }

    private func buildRow(_ row: RenderRow, state: RenderState, frame: FrameContext) throws(RenderError) {
        let y = row.y
        let columns = store.columns
        let rects = store.rects + y * columns
        let glyphs = store.glyphs + y * columns * RowStore.glyphsPerCell
        let widths = store.widths + y * columns
        widths.update(repeating: StoredWidth.narrow, count: columns)
        let cellWidth = metrics.width, cellHeight = metrics.height
        let rowTop = y * cellHeight
        let fonts = fontSet
        let selection = row.selection
        var rectCount = 0, glyphCount = 0
        var lastRectEnd = -1
        var lastRectColor: UInt32 = 0
        var failure: RenderError?
        var work = 0
        // Colors over backgrounds the row has drawn, by a 9-bit hash; a collision only lowers the estimate.
        var drawnOver = SIMD8<UInt64>()
        let deferrals = fontSet.budget.deferrals

        func put(_ g: AtlasGlyph, column: Int, span: Int, color: UInt32, over background: UInt32) {
            guard !g.isEmpty else { return }
            glyphs[glyphCount] = GlyphInstance(
                x: Int16(truncatingIfNeeded: column * cellWidth + Int(g.offsetX)),
                y: Int16(truncatingIfNeeded: rowTop + Int(g.offsetY)),
                width: g.width, height: g.height, atlasX: g.atlasX, atlasY: g.atlasY,
                column: UInt16(truncatingIfNeeded: column), row: UInt16(truncatingIfNeeded: y),
                color: color, flags: (g.flags & GlyphFlag.shaderMask) | GlyphFlag.recolor,
                span: UInt16(truncatingIfNeeded: span))
            glyphCount += 1
            let area = Int(g.width) * Int(g.height)
            guard g.flags & 3 != GlyphFlag.color else {
                work += 2 * area
                return
            }
            work += area
            let hash = Int(truncatingIfNeeded: ((UInt64(color) << 32 | UInt64(background)) &* 0x9E37_79B9_7F4A_7C15) >> 55)
            let bit = UInt64(1) << UInt64(hash & 63)
            if drawnOver[hash >> 6] & bit == 0 {
                drawnOver[hash >> 6] |= bit
                work += 256
            }
        }

        row.forEachCell { cell in
            let x = cell.column
            guard failure == nil, x < columns else { return }
            let style = cell.style
            var background = cell.background
            var foreground = cell.foreground ?? frame.foreground
            if style.isInverse {
                let swapped = foreground
                foreground = background ?? frame.background
                background = swapped
            }
            let isTail = cell.width == .spacerTail
            if let selection, selection.contains(isTail ? x - 1 : x) {
                background = frame.selection
            }
            var under: UInt32 = 0
            if let background, background != frame.background {
                let packed = background.packed()
                let left = x * cellWidth
                if lastRectEnd == left, lastRectColor == packed, rectCount > 0 {
                    rects[rectCount - 1].width &+= UInt16(truncatingIfNeeded: cellWidth)
                } else {
                    rects[rectCount] = RectInstance(
                        x: Int16(truncatingIfNeeded: left), y: Int16(truncatingIfNeeded: rowTop),
                        width: UInt16(truncatingIfNeeded: cellWidth), height: UInt16(truncatingIfNeeded: cellHeight),
                        color: packed)
                    rectCount += 1
                    work += 64
                }
                work += cellWidth * cellHeight / 5
                lastRectEnd = left + cellWidth
                lastRectColor = packed
                under = packed
            }

            let isWide = cell.width == .wide
            widths[x] = isWide ? StoredWidth.wide : (isTail ? StoredWidth.tail : StoredWidth.narrow)
            if style.isInvisible { return }
            let alpha = style.isFaint ? frame.faint : 255
            let color = foreground.packed(alpha: alpha)
            let face = (style.isBold ? 1 : 0) + (style.isItalic ? 2 : 0)

            do throws(RenderError) {
                if let kind = Self.decoration(for: style.underline) {
                    let underlineColor = style.underlineColor.map { Self.resolve($0, state) } ?? foreground
                    put(try fonts.decoration(kind), column: x, span: 1, color: underlineColor.packed(alpha: alpha), over: under)
                }
                let span = isWide ? 2 : 1
                if cell.graphemeCount > 1 {
                    let length = min(row.graphemes(atColumn: x, into: &graphemes), Self.graphemeLimit)
                    if length > 0 {
                        let glyph = try graphemes.withUnsafeBufferPointer { (all) throws(RenderError) in
                            try fonts.cluster(UnsafeBufferPointer(rebasing: all[0..<length]), style: face, wide: isWide)
                        }
                        put(glyph, column: x, span: span, color: color, over: under)
                    }
                } else if cell.codepoint != 0, !isTail, cell.width != .spacerHead {
                    put(
                        try fonts.glyph(codepoint: cell.codepoint, style: face, wide: isWide), column: x, span: span,
                        color: color, over: under)
                }
                if style.isStrikethrough {
                    put(try fonts.decoration(.strikethrough), column: x, span: 1, color: color, over: under)
                }
                if style.isOverlined {
                    put(try fonts.decoration(.overline), column: x, span: 1, color: color, over: under)
                }
            } catch .atlasFull {
                atlasOverflowed = true
            } catch {
                failure = error
            }
        }
        store.setCounts(row: y, rects: rectCount, glyphs: glyphCount, work: work)
        if fontSet.budget.deferrals != deferrals { pendingRows.insert(y) } else { pendingRows.remove(y) }
        if let failure { throw failure }
    }

    private static func resolve(_ color: StyleColor, _ state: RenderState) -> RGB {
        switch color {
        case .palette(let index): state.paletteColor(index)
        case .rgb(let rgb): rgb
        }
    }

    private static func decoration(for underline: Underline) -> Decoration? {
        switch underline {
        case .none: nil
        case .single: .underline
        case .double: .doubleUnderline
        case .curly: .curlyUnderline
        case .dotted: .dottedUnderline
        case .dashed: .dashedUnderline
        }
    }
}
