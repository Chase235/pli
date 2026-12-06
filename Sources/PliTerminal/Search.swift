import GhosttyVt

/// A match in viewport cells, both ends included, in the row space of ``GridPoint``.
public struct SearchMatch: Hashable, Sendable {
    public var start: GridPoint
    public var end: GridPoint

    public init(start: GridPoint, end: GridPoint) {
        self.start = start
        self.end = end
    }
}

/// Finds text in a terminal's screens and all of its history, for the find in SPEC 14. Matching
/// is byte for byte except for ASCII letters, which match either case. The search sees the
/// terminal as of its last ``update()``, so update it after output arrives. It keeps its
/// terminal, and it is confined to the terminal's thread like the terminal.
public final class TerminalSearch {
    public let terminal: Terminal
    /// The text being found, or empty while the search is idle.
    public private(set) var needle = ""
    private let search: GhosttySearch

    public init(_ terminal: Terminal) throws(TerminalError) {
        terminal.enter()
        defer { terminal.leave() }
        var made: GhosttySearch?
        try check(ghostty_search_new(terminal.allocator, &made, terminal.handle), "ghostty_search_new")
        guard let made else { throw .library(call: "ghostty_search_new", code: 0) }
        self.terminal = terminal
        search = made
    }

    deinit {
        terminal.enter()
        ghostty_search_free(search)
        terminal.leave()
    }

    /// Starts finding `text`, or goes idle with an empty one. The same text again keeps the
    /// matches, so a find bar can send every keystroke.
    public func find(_ text: String) throws(TerminalError) {
        terminal.enter()
        defer { terminal.leave() }
        terminal.requireIdle("search")
        var text = text
        let result = text.withUTF8 { utf8 in
            var value = GhosttyString(ptr: utf8.baseAddress, len: utf8.count)
            return ghostty_search_set(search, GHOSTTY_SEARCH_OPT_NEEDLE, &value)
        }
        try check(result, "ghostty_search_set(NEEDLE)")
        needle = text
    }

    /// Searches the screens and all of history as they are now. Long history takes a while.
    public func update() throws(TerminalError) {
        terminal.enter()
        defer { terminal.leave() }
        terminal.requireIdle("search")
        try check(ghostty_search_run(search), "ghostty_search_run")
    }

    public var matchCount: Int {
        var total = 0
        ghostty_search_get(search, GHOSTTY_SEARCH_DATA_TOTAL_MATCHES, &total)
        return total
    }

    /// The selected match's place among all matches, 0 for the newest, or nil with none selected.
    public var selectedIndex: Int? {
        var index = 0
        return ghostty_search_get(search, GHOSTTY_SEARCH_DATA_SELECTED_INDEX, &index) == GHOSTTY_SUCCESS ? index : nil
    }

    /// Selects the next older match, after the oldest the newest, and scrolls the viewport to it
    /// when it is off screen. Returns false when nothing matches.
    @discardableResult
    public func selectNext() throws(TerminalError) -> Bool {
        try select(ghostty_search_select_next)
    }

    /// Selects the next newer match, after the newest the oldest, as ``selectNext()`` does.
    @discardableResult
    public func selectPrevious() throws(TerminalError) -> Bool {
        try select(ghostty_search_select_prev)
    }

    /// The selected match, or nil when none is selected or it is not wholly on screen.
    public func selectedMatch() throws(TerminalError) -> SearchMatch? {
        terminal.enter()
        defer { terminal.leave() }
        terminal.requireIdle("search")
        // The match points at pages as of the last feed, and only a feed drops one whose page
        // went to new output when history was full.
        try check(ghostty_search_feed(search), "ghostty_search_feed")
        var selection = GhosttySelection()
        let result = ghostty_search_get(search, GHOSTTY_SEARCH_DATA_SELECTED_MATCH, &selection)
        if result == GHOSTTY_NO_VALUE { return nil }
        try check(result, "ghostty_search_get(SELECTED_MATCH)")
        return terminal.viewportMatch(selection)
    }

    /// The matches wholly on screen as the viewport is now, in reading order, for highlights.
    public func visibleMatches() throws(TerminalError) -> [SearchMatch] {
        terminal.enter()
        defer { terminal.leave() }
        terminal.requireIdle("search")
        // The viewport's list is refreshed only by a feed, and a scroll since the last one moved it.
        try check(ghostty_search_feed(search), "ghostty_search_feed")
        var query = GhosttySelectionBuffer(ptr: nil, cap: 0, len: 0)
        let sized = ghostty_search_get(search, GHOSTTY_SEARCH_DATA_VIEWPORT_MATCHES, &query)
        if sized == GHOSTTY_SUCCESS { return [] }
        guard sized == GHOSTTY_OUT_OF_SPACE else {
            try check(sized, "ghostty_search_get(VIEWPORT_MATCHES)")
            return []
        }
        var selections = [GhosttySelection](repeating: GhosttySelection(), count: query.len)
        var count = 0
        let result = selections.withUnsafeMutableBufferPointer { storage in
            var filled = GhosttySelectionBuffer(ptr: storage.baseAddress, cap: storage.count, len: 0)
            defer { count = min(filled.len, storage.count) }
            return ghostty_search_get(search, GHOSTTY_SEARCH_DATA_VIEWPORT_MATCHES, &filled)
        }
        try check(result, "ghostty_search_get(VIEWPORT_MATCHES)")
        return selections.prefix(count).compactMap(terminal.viewportMatch).sorted {
            ($0.start.row, $0.start.column) < ($1.start.row, $1.start.column)
        }
    }

    private func select(_ move: (GhosttySearch?) -> GhosttyResult) throws(TerminalError) -> Bool {
        terminal.enter()
        defer { terminal.leave() }
        terminal.requireIdle("search")
        let result = move(search)
        if result == GHOSTTY_NO_VALUE { return false }
        try check(result, "ghostty_search_select")
        return true
    }
}

extension Terminal {
    func viewportMatch(_ selection: GhosttySelection) -> SearchMatch? {
        var startRef = selection.start
        var endRef = selection.end
        var start = GhosttyPointCoordinate()
        var end = GhosttyPointCoordinate()
        guard ghostty_terminal_point_from_grid_ref(handle, &startRef, GHOSTTY_POINT_TAG_VIEWPORT, &start) == GHOSTTY_SUCCESS,
              ghostty_terminal_point_from_grid_ref(handle, &endRef, GHOSTTY_POINT_TAG_VIEWPORT, &end) == GHOSTTY_SUCCESS,
              Int(start.y) < rows, Int(end.y) < rows
        else { return nil }
        return SearchMatch(
            start: GridPoint(column: Int(start.x), row: Int(start.y)), end: GridPoint(column: Int(end.x), row: Int(end.y)))
    }
}
