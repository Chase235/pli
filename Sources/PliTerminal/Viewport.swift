import GhosttyVt

public enum ViewportScroll: Hashable, Sendable {
    case top
    case bottom
    /// Scrolls by rows. Negative values move up into history.
    case rows(Int)
    /// Puts this row of the scrollable area, counted from the top of history, at the top.
    case row(Int)
    /// Moves by shell prompts, which needs OSC 133 marks from the shell.
    case prompts(Int)
}

/// The scrollable area in rows, in the same row space as the row case of a viewport scroll.
public struct Scrollbar: Hashable, Sendable {
    public var total: Int
    public var offset: Int
    public var visible: Int

    public init(total: Int, offset: Int, visible: Int) {
        self.total = total
        self.offset = offset
        self.visible = visible
    }
}

extension Terminal {
    public func scrollViewport(_ scroll: ViewportScroll) throws(TerminalError) {
        var behavior = GhosttyTerminalScrollViewport()
        switch scroll {
        case .top:
            behavior.tag = GHOSTTY_TERMINAL_SCROLL_VIEWPORT_TOP
        case .bottom:
            behavior.tag = GHOSTTY_TERMINAL_SCROLL_VIEWPORT_BOTTOM
        case .rows(let delta):
            behavior.tag = GHOSTTY_TERMINAL_SCROLL_VIEWPORT_DELTA
            behavior.value.delta = delta
        case .row(let row):
            guard row >= 0 else { throw .invalidArgument("row") }
            behavior.tag = GHOSTTY_TERMINAL_SCROLL_VIEWPORT_ROW
            behavior.value.row = row
        case .prompts(let delta):
            behavior.tag = GHOSTTY_TERMINAL_SCROLL_VIEWPORT_DELTA_PROMPT
            behavior.value.delta_prompt = delta
        }
        enter()
        defer { leave() }
        try check(ghostty_terminal_scroll_viewport(handle, behavior), "ghostty_terminal_scroll_viewport")
    }

    public var scrollbar: Scrollbar {
        enter()
        defer { leave() }
        var bar = GhosttyTerminalScrollbar()
        ghostty_terminal_get(handle, GHOSTTY_TERMINAL_DATA_SCROLLBAR, &bar)
        return Scrollbar(
            total: Int(clamping: bar.total),
            offset: Int(clamping: bar.offset),
            visible: Int(clamping: bar.len))
    }

    public var isViewportAtBottom: Bool {
        enter()
        defer { leave() }
        var active = true
        ghostty_terminal_get(handle, GHOSTTY_TERMINAL_DATA_VIEWPORT_ACTIVE, &active)
        return active
    }
}
