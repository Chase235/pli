import GhosttyVt

/// A cell in the viewport. Row 0 is the top visible row, which moves when the viewport scrolls.
public struct GridPoint: Hashable, Sendable {
    public var column: Int
    public var row: Int

    public init(column: Int, row: Int) {
        self.column = column
        self.row = row
    }
}

extension Terminal {
    public var hasSelection: Bool {
        enter()
        defer { leave() }
        var selection = GhosttySelection()
        return ghostty_terminal_get(handle, GHOSTTY_TERMINAL_DATA_SELECTION, &selection) == GHOSTTY_SUCCESS
    }

    public func select(from start: GridPoint, to end: GridPoint, rectangle: Bool = false) throws(TerminalError) {
        enter()
        defer { leave() }
        var selection = GhosttySelection()
        selection.start = try gridRef(start)
        selection.end = try gridRef(end)
        selection.rectangle = rectangle
        try install(&selection)
    }

    /// Selects the word under the point. Returns false, keeping the current selection, when
    /// the point holds no word.
    @discardableResult
    public func selectWord(at point: GridPoint) throws(TerminalError) -> Bool {
        enter()
        defer { leave() }
        var options = GhosttyTerminalSelectWordOptions()
        options.size = MemoryLayout<GhosttyTerminalSelectWordOptions>.stride
        options.ref = try gridRef(point)
        var selection = GhosttySelection()
        return try installIfFound(ghostty_terminal_select_word(handle, &options, &selection), &selection)
    }

    @discardableResult
    public func selectLine(at point: GridPoint) throws(TerminalError) -> Bool {
        enter()
        defer { leave() }
        var options = GhosttyTerminalSelectLineOptions()
        options.size = MemoryLayout<GhosttyTerminalSelectLineOptions>.stride
        options.ref = try gridRef(point)
        var selection = GhosttySelection()
        return try installIfFound(ghostty_terminal_select_line(handle, &options, &selection), &selection)
    }

    @discardableResult
    public func selectAll() throws(TerminalError) -> Bool {
        enter()
        defer { leave() }
        var selection = GhosttySelection()
        return try installIfFound(ghostty_terminal_select_all(handle, &selection), &selection)
    }

    public func clearSelection() {
        enter()
        defer { leave() }
        ghostty_terminal_set(handle, GHOSTTY_TERMINAL_OPT_SELECTION, nil)
    }

    /// The selected text as Ghostty copies it: soft-wrapped lines joined, trailing spaces
    /// trimmed. Nil without a selection.
    public func selectionText() throws(TerminalError) -> String? {
        enter()
        defer { leave() }
        var selection = GhosttySelection()
        let result = ghostty_terminal_get(handle, GHOSTTY_TERMINAL_DATA_SELECTION, &selection)
        if result == GHOSTTY_NO_VALUE { return nil }
        try check(result, "ghostty_terminal_get(SELECTION)")
        return String(decoding: try format(.copy, selection: &selection), as: UTF8.self)
    }

    func gridRef(_ point: GridPoint) throws(TerminalError) -> GhosttyGridRef {
        guard (0..<columns).contains(point.column), (0..<rows).contains(point.row) else {
            throw .invalidArgument("point")
        }
        var ref = GhosttyGridRef()
        let result = ghostty_terminal_grid_ref(
            handle, self.point(GHOSTTY_POINT_TAG_VIEWPORT, x: point.column, y: point.row), &ref)
        try check(result, "ghostty_terminal_grid_ref")
        return ref
    }

    private func installIfFound(_ result: GhosttyResult, _ selection: inout GhosttySelection) throws(TerminalError) -> Bool {
        if result == GHOSTTY_NO_VALUE { return false }
        try check(result, "ghostty_terminal_select")
        try install(&selection)
        return true
    }

    private func install(_ selection: inout GhosttySelection) throws(TerminalError) {
        try check(ghostty_terminal_set(handle, GHOSTTY_TERMINAL_OPT_SELECTION, &selection), "ghostty_terminal_set(SELECTION)")
    }
}

extension FormatOptions {
    static let copy = FormatOptions(
        emit: GHOSTTY_FORMATTER_FORMAT_PLAIN, unwrap: true, trim: true, extras: GHOSTTY_FORMATTER_EXTRAS_NONE)
}
