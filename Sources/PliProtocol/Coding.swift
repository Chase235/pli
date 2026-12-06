import Foundation

enum Coding {
    static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return encoder
    }()

    private static let decoder = JSONDecoder()

    /// Reads a control payload only as UTF-8 with no byte order mark, the one form RFC 8259 (8.1) allows between
    /// systems. JSONDecoder alone also reads UTF-16 and UTF-32, which it detects by a byte order mark or by zero
    /// bytes, and lets invalid UTF-8 through in a value no key reads.
    static func decode<T: Decodable>(_ type: T.Type, from payload: ArraySlice<UInt8>) throws -> T {
        if let flaw = textFlaw(payload) {
            throw DecodingError.dataCorrupted(DecodingError.Context(codingPath: [], debugDescription: flaw))
        }
        return try decoder.decode(type, from: Data(payload))
    }

    private static func textFlaw(_ payload: ArraySlice<UInt8>) -> String? {
        if payload.starts(with: [0xEF, 0xBB, 0xBF]) { return "the payload starts with a byte order mark" }
        var bytes = payload.makeIterator()
        var utf8 = UTF8()
        while true {
            switch utf8.decode(&bytes) {
            case .scalarValue(let scalar) where scalar.value == 0: return "the payload holds a zero byte"
            case .scalarValue: continue
            case .emptyInput: return nil
            case .error: return "the payload is not UTF-8"
            }
        }
    }

    static func describe(_ error: any Error) -> String {
        guard let error = error as? DecodingError else { return String(describing: error) }
        switch error {
        case .dataCorrupted(let context): return text(context, "invalid data")
        case .keyNotFound(let key, let context): return text(context, "missing key \(key.stringValue)")
        case .typeMismatch(let type, let context): return text(context, "expected \(type)")
        case .valueNotFound(let type, let context): return text(context, "missing \(type)")
        @unknown default: return String(describing: error)
        }
    }

    private static func text(_ context: DecodingError.Context, _ what: String) -> String {
        let path = context.codingPath.map(\.stringValue).joined(separator: ".")
        let detail = context.debugDescription.clamped(toUTF8: 200)
        return path.isEmpty ? "\(what): \(detail)" : "\(what) at \(path): \(detail)"
    }
}

extension KeyedDecodingContainer {
    func decodeText(_ key: Key) throws -> String {
        try decode(String.self, forKey: key).clamped()
    }

    func decodeTextIfPresent(_ key: Key) throws -> String? {
        try decodeIfPresent(String.self, forKey: key)?.clamped()
    }
}

extension KeyedEncodingContainer {
    mutating func encodeText(_ value: String, forKey key: Key) throws {
        try encode(value.clamped(), forKey: key)
    }

    mutating func encodeTextIfPresent(_ value: String?, forKey key: Key) throws {
        try encodeIfPresent(value?.clamped(), forKey: key)
    }
}

extension UUID {
    init(decodingString decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let string = try container.decode(String.self)
        guard let uuid = UUID(uuidString: string) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "not a UUID: \(string.clamped(toUTF8: 64))")
        }
        self = uuid
    }

    func encodeLowercased(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(uuidString.lowercased())
    }
}
