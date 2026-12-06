import GhosttyVt

public enum CompressionMode: Hashable, Sendable {
    /// One bounded step, for an idle moment. Repeat while the result is pending.
    case incremental
    /// Every eligible page at once. It can stall on large history.
    case full
}

public enum CompressionResult: Hashable, Sendable {
    case unsupported, pending, complete
}

// libghostty-vt's token moves with output, not when a read such as a replay or a copy leaves the
// history pages it touched uncompressed, so the wrapper also watches the compressed page count.
struct CompressionWatch {
    var libraryToken: UInt64?
    var compressedPages = 0
    var token: UInt64 = 0

    mutating func fell(to count: Int) -> Bool {
        defer { compressedPages = count }
        return count < compressedPages
    }
}

extension Terminal {
    /// Changes whenever history may need compressing again: after output, and after a read such
    /// as a replay, a copy or a search brought compressed pages back out. Compare tokens for
    /// equality only, and restart an idle delay when the token changes.
    public var compressionActivity: UInt64 {
        enter()
        defer { leave() }
        var token: UInt64 = 0
        ghostty_terminal_compression_activity(handle, &token)
        let fell = compressionWatch.fell(to: memoryUsage.compressedPages)
        if token != compressionWatch.libraryToken || fell {
            compressionWatch.token &+= 1
        }
        compressionWatch.libraryToken = token
        return compressionWatch.token
    }

    /// Compresses idle history pages. Contents and the scrollback cap do not change.
    public func compressScrollback(_ mode: CompressionMode) throws(TerminalError) -> CompressionResult {
        enter()
        defer { leave() }
        requireIdle("compress")
        // A caller may keep the token it read before compressing, so the count this call leaves
        // is the new baseline. A fall since the last look moves the token first, as the new
        // baseline would hide it.
        if compressionWatch.fell(to: memoryUsage.compressedPages) { compressionWatch.token &+= 1 }
        var result = GHOSTTY_TERMINAL_COMPRESSION_RESULT_UNSUPPORTED
        let ghosttyMode = mode == .full
            ? GHOSTTY_TERMINAL_COMPRESSION_MODE_FULL
            : GHOSTTY_TERMINAL_COMPRESSION_MODE_INCREMENTAL
        try check(ghostty_terminal_compress(handle, ghosttyMode, &result), "ghostty_terminal_compress")
        compressionWatch.compressedPages = memoryUsage.compressedPages
        return switch result {
        case GHOSTTY_TERMINAL_COMPRESSION_RESULT_PENDING: .pending
        case GHOSTTY_TERMINAL_COMPRESSION_RESULT_COMPLETE: .complete
        default: .unsupported
        }
    }
}
