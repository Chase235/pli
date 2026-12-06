enum WorkingDirectory {
    /// The absolute path an OSC 7 report names: a bare path, a `file://` URI with its path percent-decoded, or
    /// kitty's `kitty-shell-cwd://` form, whose path is not encoded. Nil for anything else.
    static func path(fromReport report: String) -> String? {
        if report.hasPrefix("/") { return report }
        if let path = pathAfterHost(report, scheme: "file://") {
            return decoded(path)
        }
        if let path = pathAfterHost(report, scheme: "kitty-shell-cwd://") {
            return path
        }
        return nil
    }

    private static func pathAfterHost(_ report: String, scheme: String) -> String? {
        guard report.hasPrefix(scheme) else { return nil }
        let rest = report.dropFirst(scheme.count)
        guard let slash = rest.firstIndex(of: "/") else { return nil }
        return String(rest[slash...])
    }

    private static func decoded(_ path: String) -> String? {
        var bytes: [UInt8] = []
        bytes.reserveCapacity(path.utf8.count)
        var iterator = path.utf8.makeIterator()
        while let byte = iterator.next() {
            guard byte == UInt8(ascii: "%") else {
                bytes.append(byte)
                continue
            }
            guard let high = iterator.next().flatMap(hexValue), let low = iterator.next().flatMap(hexValue) else { return nil }
            bytes.append(high << 4 | low)
        }
        guard !bytes.contains(0) else { return nil }
        let text = String(decoding: bytes, as: UTF8.self)
        // Decoding replaces invalid UTF-8, so a round trip that changes the bytes means the path was not text.
        return text.utf8.elementsEqual(bytes) ? text : nil
    }

    private static func hexValue(_ byte: UInt8) -> UInt8? {
        switch byte {
        case UInt8(ascii: "0") ... UInt8(ascii: "9"): byte - UInt8(ascii: "0")
        case UInt8(ascii: "a") ... UInt8(ascii: "f"): byte - UInt8(ascii: "a") + 10
        case UInt8(ascii: "A") ... UInt8(ascii: "F"): byte - UInt8(ascii: "A") + 10
        default: nil
        }
    }
}
