import Foundation

/// The colors of the current appearance, as the Appearance message carries them to a helper for its color answers
/// (SPEC 8.6). The app sends them when it connects and again whenever the appearance changes. `foreground`,
/// `background` and `cursor` answer OSC 10, 11 and 12, and `scheme` answers `CSI ? 996 n`. `palette` is ANSI colors
/// 0 to 15; 16 to 255 keep the xterm cube and grey ramp.
///
/// ``Message`` leaves the Appearance message out, so a peer that does not handle it reads it as a type it does not
/// know and answers ``Unsupported``, as every helper built before it does. A peer that handles it reads it with
/// ``init(decoding:)``.
public struct TerminalColors: Codable, Hashable, Sendable {
    public enum Scheme: String, Codable, Hashable, Sendable, CaseIterable {
        case dark
        case light
    }

    /// Written as `#rrggbb` in lowercase. Either case reads.
    public struct Color: Codable, Hashable, Sendable, CustomStringConvertible {
        public let red: UInt8
        public let green: UInt8
        public let blue: UInt8

        public init(red: UInt8, green: UInt8, blue: UInt8) {
            self.red = red
            self.green = green
            self.blue = blue
        }

        public init(from decoder: any Decoder) throws {
            let container = try decoder.singleValueContainer()
            let text = try container.decode(String.self)
            guard let color = Color(hex: text) else {
                throw DecodingError.dataCorruptedError(
                    in: container, debugDescription: "not a #rrggbb color: \(text.clamped(toUTF8: 32))")
            }
            self = color
        }

        public func encode(to encoder: any Encoder) throws {
            var container = encoder.singleValueContainer()
            try container.encode(description)
        }

        public var description: String {
            "#" + [red, green, blue].map { byte in
                let digits = String(byte, radix: 16)
                return digits.count == 1 ? "0" + digits : digits
            }.joined()
        }

        /// Reads each digit itself, because Swift's integer parsing also takes a sign.
        private init?(hex text: String) {
            let bytes = Array(text.utf8)
            guard bytes.count == 7, bytes[0] == UInt8(ascii: "#") else { return nil }
            var value: UInt32 = 0
            for byte in bytes.dropFirst() {
                let digit: UInt8
                switch byte {
                case UInt8(ascii: "0") ... UInt8(ascii: "9"): digit = byte - UInt8(ascii: "0")
                case UInt8(ascii: "a") ... UInt8(ascii: "f"): digit = byte - UInt8(ascii: "a") + 10
                case UInt8(ascii: "A") ... UInt8(ascii: "F"): digit = byte - UInt8(ascii: "A") + 10
                default: return nil
                }
                value = value << 4 | UInt32(digit)
            }
            self.init(
                red: UInt8(truncatingIfNeeded: value >> 16), green: UInt8(truncatingIfNeeded: value >> 8),
                blue: UInt8(truncatingIfNeeded: value))
        }
    }

    public static let paletteCount = 16

    public let scheme: Scheme
    public let foreground: Color
    public let background: Color
    public let cursor: Color
    public let selection: Color
    public let palette: [Color]

    /// Nil unless `palette` holds exactly ``paletteCount`` colors.
    public init?(scheme: Scheme, foreground: Color, background: Color, cursor: Color, selection: Color, palette: [Color]) {
        guard palette.count == Self.paletteCount else { return nil }
        self.scheme = scheme
        self.foreground = foreground
        self.background = background
        self.cursor = cursor
        self.selection = selection
        self.palette = palette
    }

    /// A frame of any other type is `unknownType`, and an Appearance frame that does not read is `malformed`.
    public init(decoding frame: Frame) throws(MessageError) {
        guard frame.header.type == .appearance else { throw .unknownType(frame.header.type) }
        do {
            self = try Coding.decode(TerminalColors.self, from: frame.payload)
        } catch {
            throw .malformed(.appearance, Coding.describe(error))
        }
    }

    private enum CodingKeys: String, CodingKey {
        case scheme
        case foreground
        case background
        case cursor
        case selection
        case palette
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        palette = try container.decode([Color].self, forKey: .palette)
        guard palette.count == Self.paletteCount else {
            throw DecodingError.dataCorruptedError(
                forKey: .palette, in: container, debugDescription: "\(palette.count) colors, not \(Self.paletteCount)")
        }
        scheme = try container.decode(Scheme.self, forKey: .scheme)
        foreground = try container.decode(Color.self, forKey: .foreground)
        background = try container.decode(Color.self, forKey: .background)
        cursor = try container.decode(Color.self, forKey: .cursor)
        selection = try container.decode(Color.self, forKey: .selection)
    }
}
