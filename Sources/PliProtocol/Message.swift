import Foundation

/// Every message pli speaks except Appearance, whose ``TerminalColors`` a peer reads on its own. Control messages
/// carry compact JSON. Output, Input, InputAck and Snapshot carry little-endian binary, and Resync and Close carry
/// nothing.
///
/// `inputAck` names the last input sequence written to the PTY. `resync` tells a client that fell too far behind
/// that its queued output and events were dropped. State follows, then a fresh snapshot when the client takes
/// output. Replies to the client's own frames are never dropped.
public enum Message: Hashable, Sendable {
    case hello(Hello)
    case unsupported(Unsupported)
    case refused(Refused)
    case attach(Attach)
    case snapshot(SnapshotChunk)
    case output(Output)
    case input(Input)
    case inputAck(sequence: UInt64)
    case resize(TerminalSize)
    case resync
    case close
    case key(KeyInput)
    case paste(PasteInput)
    case focus(FocusChange)
    case mouse(MouseInput)
    case event(Event)
    case state(SessionState)
    case ack(Ack)

    public var type: MessageType {
        switch self {
        case .hello: .hello
        case .unsupported: .unsupported
        case .refused: .refused
        case .attach: .attach
        case .snapshot: .snapshot
        case .output: .output
        case .input: .input
        case .inputAck: .inputAck
        case .resize: .resize
        case .resync: .resync
        case .close: .close
        case .key: .key
        case .paste: .paste
        case .focus: .focus
        case .mouse: .mouse
        case .event: .event
        case .state: .state
        case .ack: .ack
        }
    }

    /// Output, Input and Snapshot bytes are copied out of the frame, so a message can be kept or passed to another
    /// queue without holding the decoder's buffer.
    public init(decoding frame: Frame) throws(MessageError) {
        let type = frame.header.type
        let payload = frame.payload
        switch type {
        case .hello: self = .hello(try Self.json(payload, type))
        case .unsupported: self = .unsupported(try Self.json(payload, type))
        case .refused: self = .refused(try Self.json(payload, type))
        case .attach: self = .attach(try Self.json(payload, type))
        case .snapshot: self = .snapshot(try Self.snapshot(payload))
        case .output:
            let (offset, bytes) = try Self.counted(payload, type)
            self = .output(Output(offset: offset, bytes: Array(bytes)))
        case .input:
            let (sequence, bytes) = try Self.counted(payload, type)
            self = .input(Input(sequence: sequence, bytes: Array(bytes)))
        case .inputAck: self = .inputAck(sequence: try Self.counted(payload, type).0)
        case .resize: self = .resize(try Self.json(payload, type))
        case .resync: self = .resync
        case .close: self = .close
        case .key: self = .key(try Self.json(payload, type))
        case .paste: self = .paste(try Self.json(payload, type))
        case .focus: self = .focus(try Self.json(payload, type))
        case .mouse: self = .mouse(try Self.json(payload, type))
        case .event: self = .event(try Self.json(payload, type))
        case .state: self = .state(try Self.json(payload, type))
        case .ack: self = .ack(try Self.json(payload, type))
        default: throw .unknownType(type)
        }
    }

    private static func json<T: Decodable>(_ payload: ArraySlice<UInt8>, _ type: MessageType) throws(MessageError) -> T {
        do {
            return try Coding.decode(T.self, from: payload)
        } catch {
            throw .malformed(type, Coding.describe(error))
        }
    }

    private static func counted(_ payload: ArraySlice<UInt8>, _ type: MessageType) throws(MessageError) -> (UInt64, ArraySlice<UInt8>) {
        guard payload.count >= 8 else { throw .malformed(type, "shorter than its 8-byte count") }
        return (payload.littleEndian(at: payload.startIndex), payload.dropFirst(8))
    }

    private static func snapshot(_ payload: ArraySlice<UInt8>) throws(MessageError) -> SnapshotChunk {
        guard payload.count >= SnapshotChunk.headerSize else {
            throw .malformed(.snapshot, "shorter than its 16-byte chunk header")
        }
        let base = payload.startIndex
        guard let format = SnapshotFormat(code: payload[base]) else {
            throw .malformed(.snapshot, "unknown format code \(payload[base])")
        }
        return SnapshotChunk(
            format: format,
            offset: payload.littleEndian(at: base + 8),
            index: payload.littleEndian(at: base + 4),
            isLast: payload[base + 1] & 1 == 1,
            data: Array(payload.dropFirst(SnapshotChunk.headerSize)))
    }
}

/// `unknownType` is answered with ``Unsupported`` and `malformed` with ``Refused``. Neither ends the connection.
public enum MessageError: Error, Hashable, Sendable {
    case unknownType(MessageType)
    case malformed(MessageType, String)
}
