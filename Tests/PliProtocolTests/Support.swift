import PliProtocol

/// SplitMix64, so every fuzz run is reproducible from its seed.
struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476C_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// The Unicode forms of JSON text besides bare UTF-8, which JSONDecoder on its own tries to detect and read.
enum OtherEncoding: CaseIterable, Sendable {
    case utf16LE, utf16BE, utf16LEWithMark, utf16BEWithMark
    case utf32LE, utf32BE, utf32LEWithMark, utf32BEWithMark
    case utf8WithMark

    func bytes(of text: String) -> [UInt8] {
        switch self {
        case .utf16LE: Self.units(text.utf16.map(UInt32.init), width: 2, bigEndian: false)
        case .utf16BE: Self.units(text.utf16.map(UInt32.init), width: 2, bigEndian: true)
        case .utf16LEWithMark: [0xFF, 0xFE] + Self.utf16LE.bytes(of: text)
        case .utf16BEWithMark: [0xFE, 0xFF] + Self.utf16BE.bytes(of: text)
        case .utf32LE: Self.units(text.unicodeScalars.map(\.value), width: 4, bigEndian: false)
        case .utf32BE: Self.units(text.unicodeScalars.map(\.value), width: 4, bigEndian: true)
        case .utf32LEWithMark: [0xFF, 0xFE, 0, 0] + Self.utf32LE.bytes(of: text)
        case .utf32BEWithMark: [0, 0, 0xFE, 0xFF] + Self.utf32BE.bytes(of: text)
        case .utf8WithMark: [0xEF, 0xBB, 0xBF] + Array(text.utf8)
        }
    }

    private static func units(_ values: [UInt32], width: Int, bigEndian: Bool) -> [UInt8] {
        values.flatMap { value in
            let bytes = (0 ..< width).map { UInt8(truncatingIfNeeded: value >> (8 * $0)) }
            return bigEndian ? bytes.reversed() : bytes
        }
    }
}

func hex(_ bytes: some Sequence<UInt8>) -> String {
    bytes.map { byte in
        let digits = String(byte, radix: 16)
        return digits.count == 1 ? "0" + digits : digits
    }.joined(separator: " ")
}

func bytes(_ hexString: String) -> [UInt8] {
    hexString.split(separator: " ").compactMap { UInt8($0, radix: 16) }
}

/// Decodes every frame in `stream`, fed in the given chunk sizes.
func decodeAll(_ stream: [UInt8], chunks: [Int], expectsPreface: Bool = true) throws(FrameError) -> [Frame] {
    var decoder = FrameDecoder(expectsPreface: expectsPreface)
    var frames: [Frame] = []
    var index = 0
    var sizes = chunks.makeIterator()
    while index < stream.count {
        let size = max(1, sizes.next() ?? (stream.count - index))
        let end = min(stream.count, index + size)
        decoder.append(stream[index ..< end])
        index = end
        while let frame = try decoder.next() {
            frames.append(frame)
        }
    }
    return frames
}
