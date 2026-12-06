/// `payload` shares storage with the decoder that produced it, so reading it copies nothing, and holding the frame
/// holds the decoder's whole buffer. Decode it into a ``Message`` to keep it. Its indices start at
/// `payload.startIndex`, not at zero.
public struct Frame: Hashable, Sendable {
    public var header: FrameHeader
    public var payload: ArraySlice<UInt8>

    public init(header: FrameHeader, payload: ArraySlice<UInt8>) {
        self.header = header
        self.payload = payload
    }
}

/// Why a byte stream cannot be read as pli frames. Each one ends the connection, because the framing is lost.
/// `payloadTooLarge` carries the length the header declared.
public enum FrameError: Error, Hashable, Sendable {
    case badMagic
    case truncatedPreface
    case majorMismatch(local: UInt16, remote: UInt16)
    case payloadTooLarge(UInt32)
}
