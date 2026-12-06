import GhosttyVt

extension Terminal {
    /// The active area as plain text: one line per row, trailing spaces and blank rows trimmed.
    public func screenText() throws(TerminalError) -> String {
        enter()
        defer { leave() }
        var selection = try activeAreaSelection()
        let bytes = try format(.plainText, selection: &selection)
        return String(decoding: bytes, as: UTF8.self)
    }

    /// The last rows that hold text, at most `count`, reaching back into history.
    /// Blank rows below the last text are skipped; blank rows between text are kept.
    public func lastLines(_ count: Int) throws(TerminalError) -> String {
        guard count >= 0 else { throw .invalidArgument("count") }
        guard count > 0 else { return "" }
        enter()
        defer { leave() }
        var total = 0
        try check(ghostty_terminal_get(handle, GHOSTTY_TERMINAL_DATA_TOTAL_ROWS, &total), "ghostty_terminal_get(TOTAL_ROWS)")
        guard total > 0 else { return "" }
        // Blank rows below the last text can outnumber the screen, so the window widens until it
        // holds count rows of text or the whole history.
        var span = count >= total - rows ? total : rows + count
        while true {
            let first = total - span
            var selection = try gridSelection(
                from: point(GHOSTTY_POINT_TAG_SCREEN, x: 0, y: first),
                to: point(GHOSTTY_POINT_TAG_SCREEN, x: columns - 1, y: total - 1))
            let text = String(decoding: try format(.plainText, selection: &selection), as: UTF8.self)
            let lines = text.isEmpty ? [] : text.split(separator: "\n", omittingEmptySubsequences: false)
            if lines.count >= count || first == 0 {
                return lines.suffix(count).joined(separator: "\n")
            }
            span = span > total / 2 ? total : span * 2
        }
    }

    func activeAreaSelection() throws(TerminalError) -> GhosttySelection {
        try gridSelection(
            from: point(GHOSTTY_POINT_TAG_ACTIVE, x: 0, y: 0),
            to: point(GHOSTTY_POINT_TAG_ACTIVE, x: columns - 1, y: rows - 1))
    }

    func gridSelection(from start: GhosttyPoint, to end: GhosttyPoint) throws(TerminalError) -> GhosttySelection {
        var selection = GhosttySelection()
        try check(ghostty_terminal_grid_ref(handle, start, &selection.start), "ghostty_terminal_grid_ref")
        try check(ghostty_terminal_grid_ref(handle, end, &selection.end), "ghostty_terminal_grid_ref")
        return selection
    }

    func point(_ tag: GhosttyPointTag, x: Int, y: Int) -> GhosttyPoint {
        var point = GhosttyPoint()
        point.tag = tag
        point.value.coordinate = GhosttyPointCoordinate(
            x: UInt16(clamping: x),
            y: UInt32(clamping: y))
        return point
    }

    func format(
        _ options: FormatOptions,
        selection: UnsafePointer<GhosttySelection>?
    ) throws(TerminalError) -> [UInt8] {
        let formatter = try formatter(options, selection: selection)
        let (result, bytes) = ByteSink.collect { ghostty_formatter_format(formatter, $0) }
        try check(result, "ghostty_formatter_format")
        return bytes
    }

    func format(
        _ options: FormatOptions,
        selection: UnsafePointer<GhosttySelection>?,
        to writer: GhosttyWriter
    ) throws(TerminalError) {
        let formatter = try formatter(options, selection: selection)
        try check(ghostty_formatter_format(formatter, writer), "ghostty_formatter_format")
    }

    private func formatter(
        _ options: FormatOptions,
        selection: UnsafePointer<GhosttySelection>?
    ) throws(TerminalError) -> GhosttyFormatter {
        let formatter = try requireFormatter()
        var emit = options.emit
        var unwrap = options.unwrap
        var trim = options.trim
        var extras = options.extras
        try check(ghostty_formatter_set(formatter, GHOSTTY_FORMATTER_OPT_EMIT, &emit), "ghostty_formatter_set(EMIT)")
        try check(ghostty_formatter_set(formatter, GHOSTTY_FORMATTER_OPT_UNWRAP, &unwrap), "ghostty_formatter_set(UNWRAP)")
        try check(ghostty_formatter_set(formatter, GHOSTTY_FORMATTER_OPT_TRIM, &trim), "ghostty_formatter_set(TRIM)")
        try check(ghostty_formatter_set(formatter, GHOSTTY_FORMATTER_OPT_EXTRAS, &extras), "ghostty_formatter_set(EXTRAS)")
        try check(
            ghostty_formatter_set(formatter, GHOSTTY_FORMATTER_OPT_SELECTION, selection),
            "ghostty_formatter_set(SELECTION)")
        return formatter
    }
}

struct FormatOptions {
    var emit: GhosttyFormatterFormat
    var unwrap: Bool
    var trim: Bool
    var extras: GhosttyFormatterExtras

    static let plainText = FormatOptions(
        emit: GHOSTTY_FORMATTER_FORMAT_PLAIN, unwrap: false, trim: true, extras: GHOSTTY_FORMATTER_EXTRAS_NONE)
}
