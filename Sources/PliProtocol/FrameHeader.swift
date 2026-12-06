/// The 12 bytes before every payload, little-endian: `u32` payload length, `u16` type, `u16` channel, `u32` sequence.
public struct FrameHeader: Hashable, Sendable {
    public static let size = 12

    public var length: UInt32
    public var type: MessageType
    /// Zero is the connection itself. Other values name an attachment, so one connection can later carry several sessions.
    public var channel: UInt16
    /// The sender's frame count on this connection, from zero, wrapping at 2^32. Replies name the frame they answer by it.
    public var sequence: UInt32

    public init(length: UInt32, type: MessageType, channel: UInt16, sequence: UInt32) {
        self.length = length
        self.type = type
        self.channel = channel
        self.sequence = sequence
    }

    public func append(to bytes: inout [UInt8]) {
        bytes.appendLittleEndian(length)
        bytes.appendLittleEndian(type.rawValue)
        bytes.appendLittleEndian(channel)
        bytes.appendLittleEndian(sequence)
    }

    init<C: RandomAccessCollection>(reading bytes: C, at offset: Int) where C.Element == UInt8, C.Index == Int {
        length = bytes.littleEndian(at: offset)
        type = MessageType(rawValue: bytes.littleEndian(at: offset + 4))
        channel = bytes.littleEndian(at: offset + 6)
        sequence = bytes.littleEndian(at: offset + 8)
    }
}
