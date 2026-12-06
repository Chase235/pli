import GhosttyVt

extension Terminal {
    public static let maxVersionReportBytes = 256

    /// Sets the name and version the terminal answers to XTVERSION (`CSI > q`) with, as in `pli 0.1.0`. Nil or an
    /// empty string restores libghostty's own. Control characters would end the DCS reply early, so text with any,
    /// or longer than ``maxVersionReportBytes``, throws `invalidArgument` and leaves the report as it was.
    public func setVersionReport(_ text: String?) throws(TerminalError) {
        let text = text ?? ""
        guard text.utf8.count <= Self.maxVersionReportBytes,
              !text.unicodeScalars.contains(where: { $0.value < 0x20 || (0x7F ... 0x9F).contains($0.value) })
        else { throw .invalidArgument("versionReport") }
        enter()
        defer { leave() }
        versionReportBytes?.deallocate()
        versionReportBytes = nil
        versionReport = nil
        if !text.isEmpty {
            let bytes = UnsafeMutableBufferPointer<UInt8>.allocate(capacity: text.utf8.count)
            _ = bytes.initialize(from: text.utf8)
            versionReportBytes = bytes
            versionReport = text
        }
        setCallback(GHOSTTY_TERMINAL_OPT_XTVERSION, raw(TerminalCallbacks.xtversion), enabled: versionReport != nil)
    }
}

extension TerminalCallbacks {
    static let xtversion: GhosttyTerminalXtversionFn = { _, userdata in
        guard let bytes = terminal(userdata)?.versionReportBytes, let base = bytes.baseAddress else {
            return GhosttyString(ptr: nil, len: 0)
        }
        return GhosttyString(ptr: UnsafePointer(base), len: bytes.count)
    }
}
