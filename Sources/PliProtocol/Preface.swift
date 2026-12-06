/// The eight bytes each side sends before its first frame: the bytes `pli` and a zero,
/// the major version as a little-endian `u16`, then a `u16` of zero.
public struct Preface: Hashable, Sendable {
    public static let size = 8
    static let magic: [UInt8] = [0x70, 0x6C, 0x69, 0x00]

    public var major: UInt16

    public init(major: UInt16 = Wire.major) {
        self.major = major
    }

    /// Reads a preface from the first eight bytes. The trailing `u16` is written as zero and ignored on read.
    public init(decoding bytes: some Collection<UInt8>) throws(FrameError) {
        let head = Array(bytes.prefix(Self.size))
        guard Self.couldStart(head) else { throw .badMagic }
        guard head.count == Self.size else { throw .truncatedPreface }
        major = head.littleEndian(at: 4)
    }

    public func append(to bytes: inout [UInt8]) {
        bytes.append(contentsOf: Self.magic)
        bytes.appendLittleEndian(major)
        bytes.appendLittleEndian(UInt16(0))
    }

    /// Whether `bytes` agree with the magic as far as they go.
    static func couldStart(_ bytes: some Collection<UInt8>) -> Bool {
        zip(bytes, magic).allSatisfy { $0 == $1 }
    }
}
