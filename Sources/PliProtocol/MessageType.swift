/// A frame's type code. Codes are stable: a code is never changed, and a retired code is never reused.
/// Code zero is never assigned. The high byte groups codes: `0x00` for the connection, `0x01` for a session's bytes,
/// `0x02` for its events.
public struct MessageType: RawRepresentable, Hashable, Sendable, Codable, CustomStringConvertible {
    public let rawValue: UInt16

    public init(rawValue: UInt16) {
        self.rawValue = rawValue
    }

    public static let hello = MessageType(rawValue: 0x0001)
    public static let unsupported = MessageType(rawValue: 0x0002)
    public static let refused = MessageType(rawValue: 0x0003)

    public static let attach = MessageType(rawValue: 0x0101)
    public static let snapshot = MessageType(rawValue: 0x0102)
    public static let output = MessageType(rawValue: 0x0103)
    public static let input = MessageType(rawValue: 0x0104)
    public static let inputAck = MessageType(rawValue: 0x0105)
    public static let resize = MessageType(rawValue: 0x0106)
    public static let resync = MessageType(rawValue: 0x0107)
    public static let close = MessageType(rawValue: 0x0108)
    public static let key = MessageType(rawValue: 0x0109)
    public static let paste = MessageType(rawValue: 0x010A)
    public static let focus = MessageType(rawValue: 0x010B)
    public static let mouse = MessageType(rawValue: 0x010C)
    public static let appearance = MessageType(rawValue: 0x010D)

    public static let event = MessageType(rawValue: 0x0201)
    public static let state = MessageType(rawValue: 0x0202)
    public static let ack = MessageType(rawValue: 0x0203)

    /// Every type this build knows, in code order.
    public static let registry: [MessageType] = [
        .hello, .unsupported, .refused,
        .attach, .snapshot, .output, .input, .inputAck, .resize, .resync, .close, .key, .paste, .focus, .mouse,
        .appearance,
        .event, .state, .ack,
    ]

    /// The type's name, or nil for a code this build does not know.
    public var name: String? {
        switch self {
        case .hello: "Hello"
        case .unsupported: "Unsupported"
        case .refused: "Refused"
        case .attach: "Attach"
        case .snapshot: "Snapshot"
        case .output: "Output"
        case .input: "Input"
        case .inputAck: "InputAck"
        case .resize: "Resize"
        case .resync: "Resync"
        case .close: "Close"
        case .key: "Key"
        case .paste: "Paste"
        case .focus: "Focus"
        case .mouse: "Mouse"
        case .appearance: "Appearance"
        case .event: "Event"
        case .state: "State"
        case .ack: "Ack"
        default: nil
        }
    }

    public var isKnown: Bool { name != nil }

    public var description: String {
        if let name { return name }
        let digits = String(rawValue, radix: 16)
        return "0x" + String(repeating: "0", count: 4 - digits.count) + digits
    }
}
