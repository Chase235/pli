import Darwin

/// Allocation-free scanning over raw command output. Ranges index into `bytes`.
struct ByteText {
    let bytes: UnsafeRawBufferPointer

    var count: Int { bytes.count }

    subscript(index: Int) -> UInt8 { bytes[index] }

    func firstIndex(of byte: UInt8, in range: Range<Int>) -> Int? {
        guard !range.isEmpty, let base = bytes.baseAddress else { return nil }
        guard let hit = memchr(base + range.lowerBound, Int32(byte), range.count) else { return nil }
        return base.distance(to: UnsafeRawPointer(hit))
    }

    func slice(_ range: Range<Int>) -> UnsafeRawBufferPointer {
        UnsafeRawBufferPointer(rebasing: bytes[range])
    }

    /// `withUTF8Buffer`, because `utf8Start` traps on a literal stored as a single scalar.
    func equals(_ range: Range<Int>, _ literal: StaticString) -> Bool {
        literal.withUTF8Buffer { expected in
            guard range.count == expected.count else { return false }
            guard let base = bytes.baseAddress, let start = expected.baseAddress else { return range.isEmpty }
            return memcmp(base + range.lowerBound, start, range.count) == 0
        }
    }

    func hasPrefix(_ literal: StaticString, in range: Range<Int>) -> Bool {
        let length = literal.withUTF8Buffer { $0.count }
        guard range.count >= length else { return false }
        return equals(range.lowerBound..<(range.lowerBound + length), literal)
    }

    func string(_ range: Range<Int>) -> String? {
        let span = slice(range)
        var ascii = true
        for byte in span where byte >= 0x80 {
            ascii = false
            break
        }
        if !ascii {
            let failed = transcode(span.makeIterator(), from: UTF8.self, to: UTF8.self, stoppingOnError: true) { _ in }
            if failed { return nil }
        }
        return String(decoding: span, as: UTF8.self)
    }

    func decimal(_ range: Range<Int>) -> Int? {
        guard !range.isEmpty else { return nil }
        var value = 0
        for index in range {
            let digit = bytes[index] &- 0x30
            guard digit <= 9 else { return nil }
            let (shifted, overflowA) = value.multipliedReportingOverflow(by: 10)
            let (sum, overflowB) = shifted.addingReportingOverflow(Int(digit))
            guard !overflowA, !overflowB else { return nil }
            value = sum
        }
        return value
    }

    /// Git prints SHA-1 or SHA-256 names in lowercase hex.
    func objectID(_ range: Range<Int>) -> String? {
        guard range.count == 40 || range.count == 64 else { return nil }
        for index in range {
            let byte = bytes[index]
            guard (0x30...0x39).contains(byte) || (0x61...0x66).contains(byte) else { return nil }
        }
        return String(decoding: slice(range), as: UTF8.self)
    }
}

extension Array where Element == UInt8 {
    func withByteText<T, E: Error>(_ body: (ByteText) throws(E) -> T) throws(E) -> T {
        let result: Result<T, E> = withUnsafeBytes { raw in
            do throws(E) {
                return .success(try body(ByteText(bytes: raw)))
            } catch {
                return .failure(error)
            }
        }
        return try result.get()
    }
}

enum ObjectName {
    static func isNull(_ oid: String) -> Bool {
        oid.utf8.allSatisfy { $0 == 0x30 }
    }
}
