import GhosttyVt

/// Whether the terminal's ground is dark or light, as a program asks for it with `CSI ? 996 n`.
public enum TerminalColorScheme: Sendable, Hashable, CaseIterable {
    case dark
    case light

    var ghostty: GhosttyColorScheme {
        switch self {
        case .dark: GHOSTTY_COLOR_SCHEME_DARK
        case .light: GHOSTTY_COLOR_SCHEME_LIGHT
        }
    }

    /// The bytes that tell a program the scheme, `CSI ? 997 ; 1 n` for dark and `CSI ? 997 ; 2 n` for light. They
    /// answer a query and, while the program has set mode 2031, announce a change.
    public var report: [UInt8] {
        var buffer = [UInt8](repeating: 0, count: 16)
        var written = 0
        let result = buffer.withUnsafeMutableBufferPointer {
            ghostty_color_scheme_report_encode(ghostty, $0.baseAddress, $0.count, &written)
        }
        precondition(result == GHOSTTY_SUCCESS, "a scheme report fits in sixteen bytes")
        return Array(buffer.prefix(written))
    }
}
