import GhosttyVt

/// How much a frame must redraw, ordered from nothing to everything.
public enum RenderDirty: Hashable, Comparable, Sendable {
    case clean, partial, full
}

public enum CursorStyle: Hashable, Sendable {
    case bar, block, underline, blockHollow
}

/// Where and how to draw the cursor. Column and row are nil while the cursor is outside
/// the viewport.
public struct RenderCursor: Hashable, Sendable {
    public var column: Int?
    public var row: Int?
    public var isVisible = true
    public var isBlinking = false
    public var isPasswordInput = false
    public var isOnWideTail = false
    public var style = CursorStyle.block

    public init() {}
}

public struct RenderColors: Hashable, Sendable {
    public var background: RGB
    public var foreground: RGB
    public var cursor: RGB?

    public init(background: RGB, foreground: RGB, cursor: RGB?) {
        self.background = background
        self.foreground = foreground
        self.cursor = cursor
    }
}

public enum CellWidth: Hashable, Sendable {
    case narrow, wide, spacerTail, spacerHead
}

public enum Underline: Hashable, Sendable {
    case none, single, double, curly, dotted, dashed
}

public enum StyleColor: Hashable, Sendable {
    case palette(UInt8)
    case rgb(RGB)

    init?(_ color: GhosttyStyleColor) {
        switch UInt32(color.tag) {
        case GHOSTTY_STYLE_COLOR_PALETTE.rawValue: self = .palette(color.value.palette)
        case GHOSTTY_STYLE_COLOR_RGB.rawValue: self = .rgb(RGB(color.value.rgb))
        default: return nil
        }
    }
}

/// A cell's style as the program set it. Its colors are unresolved: draw with the cell's
/// resolved colors, and use these for underline colors and bold-as-bright choices.
public struct CellStyle: Hashable, Sendable {
    public var isBold = false
    public var isItalic = false
    public var isFaint = false
    public var isBlinking = false
    public var isInverse = false
    public var isInvisible = false
    public var isStrikethrough = false
    public var isOverlined = false
    public var underline = Underline.none
    public var foreground: StyleColor?
    public var background: StyleColor?
    public var underlineColor: StyleColor?

    public static let plain = CellStyle()

    public init() {}

    init(_ style: GhosttyStyle) {
        let flags = style.flags
        isBold = flags & 1 << 0 != 0
        isItalic = flags & 1 << 1 != 0
        isFaint = flags & 1 << 2 != 0
        isBlinking = flags & 1 << 3 != 0
        isInverse = flags & 1 << 4 != 0
        isInvisible = flags & 1 << 5 != 0
        isStrikethrough = flags & 1 << 6 != 0
        isOverlined = flags & 1 << 7 != 0
        underline = switch (flags >> 8) & 0x7 {
        case 1: .single
        case 2: .double
        case 3: .curly
        case 4: .dotted
        case 5: .dashed
        default: .none
        }
        foreground = StyleColor(style.fg_color)
        background = StyleColor(style.bg_color)
        underlineColor = StyleColor(style.underline_color)
    }
}

/// One cell of a render row. Foreground and background are resolved through the palette,
/// and nil means the default color.
public struct RenderCell: Hashable, Sendable {
    public var column: Int
    public var codepoint: UInt32
    public var graphemeCount: Int
    public var width: CellWidth
    public var style: CellStyle
    public var foreground: RGB?
    public var background: RGB?
    public var isSelected: Bool
    /// The cell is part of an OSC 8 hyperlink; ``Terminal/hyperlink(at:)`` gives its target.
    public var hasHyperlink: Bool

    public init(
        column: Int,
        codepoint: UInt32,
        graphemeCount: Int,
        width: CellWidth = .narrow,
        style: CellStyle = .plain,
        foreground: RGB? = nil,
        background: RGB? = nil,
        isSelected: Bool = false,
        hasHyperlink: Bool = false
    ) {
        self.column = column
        self.codepoint = codepoint
        self.graphemeCount = graphemeCount
        self.width = width
        self.style = style
        self.foreground = foreground
        self.background = background
        self.isSelected = isSelected
        self.hasHyperlink = hasHyperlink
    }
}

/// A row seen during a render state iteration. It reads nothing once its visit is over.
public struct RenderRow {
    public let y: Int
    public let isDirty: Bool
    public let selection: ClosedRange<Int>?
    let state: RenderState
    let visit: UInt64

    public func forEachCell(_ body: (RenderCell) -> Void) {
        guard state.isVisiting(visit) else { return }
        for column in 0..<state.columns {
            guard let cell = state.readCell(column, selection: selection) else { return }
            body(cell)
        }
    }

    public func cell(atColumn column: Int) -> RenderCell? {
        guard state.isVisiting(visit), (0..<state.columns).contains(column) else { return nil }
        return state.readCell(column, selection: selection)
    }

    /// Copies the cell's grapheme cluster, base codepoint first, and returns its length.
    /// Returns 0 for an empty cell, a column outside the row, or a finished visit. The buffer
    /// keeps its storage, so one reserved buffer serves every cell without allocating.
    public func graphemes(atColumn column: Int, into buffer: inout [UInt32]) -> Int {
        buffer.removeAll(keepingCapacity: true)
        guard state.isVisiting(visit), (0..<state.columns).contains(column) else { return 0 }
        return state.readGraphemes(column, into: &buffer)
    }
}

/// A copy of what one frame needs from a terminal: rows, cells, cursor and colors.
/// It only reads the terminal during an update, and dirty flags gather across updates until
/// markClean is called. An update takes the terminal's dirty marks, so give each terminal one
/// render state. Confined to one thread at a time, like a terminal.
public final class RenderState {
    public private(set) var dirty = RenderDirty.clean
    public private(set) var columns = 0
    public private(set) var rows = 0
    public private(set) var colors = RenderColors(
        background: RGB(red: 0, green: 0, blue: 0), foreground: RGB(red: 255, green: 255, blue: 255), cursor: nil)
    public private(set) var cursor = RenderCursor()
    private var undrawnChange = RenderDirty.clean
    private let allocator: UnsafePointer<GhosttyAllocator>?
    private var state: GhosttyRenderState
    private let rowIterator: GhosttyRenderStateRowIterator
    private let rowCells: GhosttyRenderStateRowCells
    private let palette: UnsafeMutablePointer<GhosttyColorRgb>
    private var visiting: UInt64?
    private var visits: UInt64 = 0
    private var iterating = false
    #if DEBUG
    private let confinement = ThreadConfinement()
    #endif

    public convenience init() throws(TerminalError) {
        try self.init(allocator: nil)
    }

    init(allocator: UnsafePointer<GhosttyAllocator>?) throws(TerminalError) {
        var madeState: GhosttyRenderState?
        try check(ghostty_render_state_new(allocator, &madeState), "ghostty_render_state_new")
        guard let madeState else { throw .library(call: "ghostty_render_state_new", code: 0) }
        var madeIterator: GhosttyRenderStateRowIterator?
        let iteratorResult = ghostty_render_state_row_iterator_new(allocator, &madeIterator)
        guard iteratorResult == GHOSTTY_SUCCESS, let madeIterator else {
            ghostty_render_state_free(madeState)
            throw TerminalError(iteratorResult, call: "ghostty_render_state_row_iterator_new")
        }
        var madeCells: GhosttyRenderStateRowCells?
        let cellsResult = ghostty_render_state_row_cells_new(allocator, &madeCells)
        guard cellsResult == GHOSTTY_SUCCESS, let madeCells else {
            ghostty_render_state_row_iterator_free(madeIterator)
            ghostty_render_state_free(madeState)
            throw TerminalError(cellsResult, call: "ghostty_render_state_row_cells_new")
        }
        self.allocator = allocator
        state = madeState
        rowIterator = madeIterator
        rowCells = madeCells
        palette = .allocate(capacity: 256)
        palette.initialize(repeating: GhosttyColorRgb(), count: 256)
    }

    deinit {
        palette.deallocate()
        ghostty_render_state_row_cells_free(rowCells)
        ghostty_render_state_row_iterator_free(rowIterator)
        ghostty_render_state_free(state)
    }

    /// Copies the terminal's frame and returns how much to redraw. A change to the cursor alone
    /// reports partial with no dirty rows, so draw the cursor from `cursor` on every frame that
    /// is not clean. A change to the default colors reports full.
    @discardableResult
    public func update(from terminal: Terminal) throws(TerminalError) -> RenderDirty {
        enter()
        defer { leave() }
        guard !iterating else { throw .iterationInProgress }
        terminal.enter()
        defer { terminal.leave() }
        if terminal.dirtyMarksTaken {
            try startOver()
            terminal.dirtyMarksTaken = false
        }
        try check(ghostty_render_state_update(state, terminal.handle), "ghostty_render_state_update")
        readFrameState()
        return dirty
    }

    // Rows whose dirty marks another reader took are only copied again by a new render state.
    // Setting this one's dirty flag to full does not copy them.
    private func startOver() throws(TerminalError) {
        var made: GhosttyRenderState?
        try check(ghostty_render_state_new(allocator, &made), "ghostty_render_state_new")
        guard let made else { throw .library(call: "ghostty_render_state_new", code: 0) }
        ghostty_render_state_free(state)
        state = made
    }

    public func paletteColor(_ index: UInt8) -> RGB {
        RGB(palette[Int(index)])
    }

    /// Visits every row top to bottom, or only the rows to redraw. A full redraw counts every
    /// row as dirty.
    public func forEachRow(dirtyOnly: Bool = false, _ body: (RenderRow) -> Void) throws(TerminalError) {
        enter()
        defer { leave() }
        guard !iterating else { throw .iterationInProgress }
        iterating = true
        defer {
            iterating = false
            visiting = nil
        }
        var iterator: GhosttyRenderStateRowIterator? = rowIterator
        try check(ghostty_render_state_get(state, GHOSTTY_RENDER_STATE_DATA_ROW_ITERATOR, &iterator), "ghostty_render_state_get(ROW_ITERATOR)")
        while advance(dirtyOnly: dirtyOnly) {
            var cells: GhosttyRenderStateRowCells? = rowCells
            var rowDirty = false
            var y: Int32 = 0
            var range = GhosttyRenderStateRowSelection()
            range.size = MemoryLayout<GhosttyRenderStateRowSelection>.stride
            try check(ghostty_render_state_row_get(rowIterator, GHOSTTY_RENDER_STATE_ROW_DATA_CELLS, &cells), "ghostty_render_state_row_get(CELLS)")
            ghostty_render_state_row_get(rowIterator, GHOSTTY_RENDER_STATE_ROW_DATA_DIRTY, &rowDirty)
            ghostty_render_state_row_get(rowIterator, GHOSTTY_RENDER_STATE_ROW_DATA_VIEWPORT_Y, &y)
            let hasSelection = ghostty_render_state_row_get(rowIterator, GHOSTTY_RENDER_STATE_ROW_DATA_SELECTION, &range)
            let selection: ClosedRange<Int>? = hasSelection == GHOSTTY_SUCCESS && range.start_x <= range.end_x
                ? Int(range.start_x)...Int(range.end_x) : nil
            visits &+= 1
            visiting = visits
            body(RenderRow(y: Int(y), isDirty: rowDirty || dirty == .full, selection: selection, state: self, visit: visits))
            visiting = nil
        }
    }

    /// Marks the frame drawn: clears the global and every row dirty flag.
    public func markClean() {
        enter()
        defer { leave() }
        ghostty_render_state_clean(state)
        dirty = .clean
        undrawnChange = .clean
    }

    func isVisiting(_ visit: UInt64) -> Bool {
        visiting == visit
    }

    private func advance(dirtyOnly: Bool) -> Bool {
        guard dirtyOnly, dirty != .full else { return ghostty_render_state_row_iterator_next(rowIterator) }
        var y: UInt16 = 0
        return ghostty_render_state_row_iterator_next_dirty(rowIterator, &y)
    }

    func readCell(_ column: Int, selection: ClosedRange<Int>?) -> RenderCell? {
        guard ghostty_render_state_row_cells_select(rowCells, UInt16(column)) == GHOSTTY_SUCCESS else { return nil }
        var raw: GhosttyCell = 0
        guard ghostty_render_state_row_cells_get(rowCells, GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_RAW, &raw) == GHOSTTY_SUCCESS else {
            return nil
        }
        var codepoint: UInt32 = 0
        var wide = GHOSTTY_CELL_WIDE_NARROW
        var content = GHOSTTY_CELL_CONTENT_CODEPOINT
        var styled = false
        var linked = false
        ghostty_cell_get(raw, GHOSTTY_CELL_DATA_CODEPOINT, &codepoint)
        ghostty_cell_get(raw, GHOSTTY_CELL_DATA_WIDE, &wide)
        ghostty_cell_get(raw, GHOSTTY_CELL_DATA_CONTENT_TAG, &content)
        ghostty_cell_get(raw, GHOSTTY_CELL_DATA_HAS_STYLING, &styled)
        ghostty_cell_get(raw, GHOSTTY_CELL_DATA_HAS_HYPERLINK, &linked)
        var cell = RenderCell(
            column: column, codepoint: codepoint, graphemeCount: codepoint == 0 ? 0 : 1, width: CellWidth(wide),
            style: .plain, foreground: nil, background: nil, isSelected: selection?.contains(column) ?? false,
            hasHyperlink: linked)
        if content == GHOSTTY_CELL_CONTENT_CODEPOINT_GRAPHEME {
            var count: UInt32 = 0
            ghostty_render_state_row_cells_get(rowCells, GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_GRAPHEMES_LEN, &count)
            cell.graphemeCount = Int(count)
        }
        if styled {
            var style = GhosttyStyle()
            if ghostty_render_state_row_cells_get(rowCells, GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_STYLE, &style) == GHOSTTY_SUCCESS {
                cell.style = CellStyle(style)
            }
            cell.foreground = resolved(GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_FG_COLOR)
        }
        if styled || content == GHOSTTY_CELL_CONTENT_BG_COLOR_PALETTE || content == GHOSTTY_CELL_CONTENT_BG_COLOR_RGB {
            cell.background = resolved(GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_BG_COLOR)
        }
        return cell
    }

    func readGraphemes(_ column: Int, into buffer: inout [UInt32]) -> Int {
        guard ghostty_render_state_row_cells_select(rowCells, UInt16(column)) == GHOSTTY_SUCCESS else { return 0 }
        var count: UInt32 = 0
        ghostty_render_state_row_cells_get(rowCells, GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_GRAPHEMES_LEN, &count)
        guard count > 0 else { return 0 }
        buffer.append(contentsOf: repeatElement(0, count: Int(count)))
        let copied = buffer.withUnsafeMutableBufferPointer { storage in
            var target = GhosttyCodepointBuffer(ptr: storage.baseAddress, cap: storage.count, len: 0)
            let result = ghostty_render_state_row_cells_get(rowCells, GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_GRAPHEMES_BUF, &target)
            return result == GHOSTTY_SUCCESS ? min(target.len, storage.count) : 0
        }
        buffer.removeLast(buffer.count - copied)
        return copied
    }

    private func resolved(_ data: GhosttyRenderStateRowCellsData) -> RGB? {
        var color = GhosttyColorRgb()
        guard ghostty_render_state_row_cells_get(rowCells, data, &color) == GHOSTTY_SUCCESS else { return nil }
        return RGB(color)
    }

    private func readFrameState() {
        let previousCursor = cursor
        let previousColors = colors
        var dirtiness = GHOSTTY_RENDER_STATE_DIRTY_FALSE
        var width: UInt16 = 0
        var height: UInt16 = 0
        ghostty_render_state_get(state, GHOSTTY_RENDER_STATE_DATA_DIRTY, &dirtiness)
        ghostty_render_state_get(state, GHOSTTY_RENDER_STATE_DATA_COLS, &width)
        ghostty_render_state_get(state, GHOSTTY_RENDER_STATE_DATA_ROWS, &height)
        let reported: RenderDirty = switch dirtiness {
        case GHOSTTY_RENDER_STATE_DIRTY_FULL: .full
        case GHOSTTY_RENDER_STATE_DIRTY_PARTIAL: .partial
        default: .clean
        }
        columns = Int(width)
        rows = Int(height)

        var frameColors = GhosttyRenderStateColors()
        frameColors.size = MemoryLayout<GhosttyRenderStateColors>.stride
        if ghostty_render_state_get(state, GHOSTTY_RENDER_STATE_DATA_COLORS, &frameColors) == GHOSTTY_SUCCESS {
            colors = RenderColors(
                background: RGB(frameColors.background),
                foreground: RGB(frameColors.foreground),
                cursor: frameColors.cursor_has_value ? RGB(frameColors.cursor) : nil)
            withUnsafeBytes(of: &frameColors.palette) { source in
                guard let base = source.baseAddress else { return }
                UnsafeMutableRawPointer(palette).copyMemory(
                    from: base, byteCount: min(source.count, 256 * MemoryLayout<GhosttyColorRgb>.stride))
            }
        }

        var frameCursor = GhosttyRenderStateCursor()
        frameCursor.size = MemoryLayout<GhosttyRenderStateCursor>.stride
        if ghostty_render_state_get(state, GHOSTTY_RENDER_STATE_DATA_CURSOR, &frameCursor) == GHOSTTY_SUCCESS {
            var next = RenderCursor()
            if frameCursor.viewport_has_value {
                next.column = Int(frameCursor.viewport_x)
                next.row = Int(frameCursor.viewport_y)
                next.isOnWideTail = frameCursor.wide_tail
            }
            next.isVisible = frameCursor.visible
            next.isBlinking = frameCursor.blinking
            next.isPasswordInput = frameCursor.password_input
            next.style = switch frameCursor.visual_style {
            case GHOSTTY_CURSOR_STYLE_BAR: .bar
            case GHOSTTY_CURSOR_STYLE_UNDERLINE: .underline
            case GHOSTTY_CURSOR_STYLE_BLOCK_HOLLOW: .blockHollow
            default: .block
            }
            cursor = next
        }

        // libghostty-vt 1.0.1 reports clean when only the cursor or the default colors change.
        if colors.background != previousColors.background || colors.foreground != previousColors.foreground {
            undrawnChange = .full
        } else if cursor != previousCursor || colors.cursor != previousColors.cursor {
            undrawnChange = max(undrawnChange, .partial)
        }
        dirty = max(reported, undrawnChange)
    }

    #if DEBUG
    private func enter() {
        assert(confinement.enter(), "a pli RenderState was used from two threads at once")
    }

    private func leave() {
        confinement.leave()
    }
    #else
    @inline(__always) private func enter() {}
    @inline(__always) private func leave() {}
    #endif
}

extension CellWidth {
    init(_ wide: GhosttyCellWide) {
        self = switch wide {
        case GHOSTTY_CELL_WIDE_WIDE: .wide
        case GHOSTTY_CELL_WIDE_SPACER_TAIL: .spacerTail
        case GHOSTTY_CELL_WIDE_SPACER_HEAD: .spacerHead
        default: .narrow
        }
    }
}
