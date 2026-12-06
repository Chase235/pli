import GhosttyVt

extension Terminal {
    /// The target of the OSC 8 hyperlink on the cell at `point` in the viewport, as the program
    /// wrote it, or nil when the cell has none. Show it as untrusted text before opening it.
    public func hyperlink(at point: GridPoint) throws(TerminalError) -> String? {
        enter()
        defer { leave() }
        var ref = try gridRef(point)
        var needed = 0
        let sized = ghostty_grid_ref_hyperlink_uri(&ref, nil, 0, &needed)
        if sized == GHOSTTY_SUCCESS { return nil }
        guard sized == GHOSTTY_OUT_OF_SPACE else {
            try check(sized, "ghostty_grid_ref_hyperlink_uri")
            return nil
        }
        var bytes = [UInt8](repeating: 0, count: needed)
        var written = 0
        try check(ghostty_grid_ref_hyperlink_uri(&ref, &bytes, bytes.count, &written), "ghostty_grid_ref_hyperlink_uri")
        return String(decoding: bytes.prefix(written), as: UTF8.self)
    }
}
