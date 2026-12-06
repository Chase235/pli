public enum Wire {
    /// Both sides of a connection must speak the same major version.
    public static let major: UInt16 = 1

    /// The most bytes one frame may carry after its header, 1 MiB. Larger data is sent in chunks.
    public static let maxPayload = 1 << 20

    /// Program text longer than this, in UTF-8 bytes, is cut at a character boundary in every control message.
    public static let maxTextBytes = 4096
}

extension Array where Element == UInt8 {
    mutating func appendLittleEndian<T: FixedWidthInteger>(_ value: T) {
        Swift.withUnsafeBytes(of: value.littleEndian) { append(contentsOf: $0) }
    }
}

extension RandomAccessCollection where Element == UInt8, Index == Int {
    /// Callers check that the bytes are there first.
    func littleEndian<T: FixedWidthInteger>(at offset: Int, as type: T.Type = T.self) -> T {
        var value = T.zero
        for byte in 0 ..< MemoryLayout<T>.size {
            value |= T(truncatingIfNeeded: self[offset + byte]) << (byte * 8)
        }
        return value
    }
}

extension String {
    func clamped(toUTF8 maxBytes: Int = Wire.maxTextBytes) -> String {
        guard utf8.count > maxBytes else { return self }
        var used = 0
        var end = startIndex
        for character in self {
            let size = character.utf8.count
            guard used + size <= maxBytes else { break }
            used += size
            end = index(after: end)
        }
        return String(self[..<end])
    }
}
