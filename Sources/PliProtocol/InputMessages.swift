/// Modifier keys in libghostty-vt 1.0.1's bit layout (`GhosttyMods`). A side bit says the right-hand key is down and
/// counts only with its modifier. Bits a newer peer sends that this build does not know are dropped when read.
public struct InputModifiers: OptionSet, Codable, Hashable, Sendable {
    public let rawValue: UInt16

    public init(rawValue: UInt16) {
        self.rawValue = rawValue
    }

    public static let shift = InputModifiers(rawValue: 1 << 0)
    public static let control = InputModifiers(rawValue: 1 << 1)
    public static let alt = InputModifiers(rawValue: 1 << 2)
    public static let `super` = InputModifiers(rawValue: 1 << 3)
    public static let capsLock = InputModifiers(rawValue: 1 << 4)
    public static let numLock = InputModifiers(rawValue: 1 << 5)
    public static let rightShift = InputModifiers(rawValue: 1 << 6)
    public static let rightControl = InputModifiers(rawValue: 1 << 7)
    public static let rightAlt = InputModifiers(rawValue: 1 << 8)
    public static let rightSuper = InputModifiers(rawValue: 1 << 9)
    public static let all = InputModifiers(rawValue: 0x3FF)

    public init(from decoder: any Decoder) throws {
        rawValue = try decoder.singleValueContainer().decode(UInt16.self) & Self.all.rawValue
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

/// A key event a leaf sends. The helper encodes it with its own terminal's live modes, as SPEC 8.4 asks.
///
/// `key` is a physical key in libghostty-vt 1.0.1's numbering of the W3C code values, and a code this build does not
/// know is an unidentified key. `text` is what the layout typed, before Control applied. A nil `consumedModifiers`
/// lets the helper assume them as Ghostty does on macOS. `sequence` shares Input's sequence space, so InputAck
/// confirms keys too. A missing `optionAsAlt` means Option sends Alt, the default SPEC 8.4 sets.
public struct KeyInput: Codable, Hashable, Sendable {
    public enum Action: String, Codable, Hashable, Sendable, CaseIterable {
        case press
        case release
        case `repeat`
    }

    public enum OptionAsAlt: String, Codable, Hashable, Sendable, CaseIterable {
        case never
        case always
        case left
        case right
    }

    /// More text than this in one key is malformed. An input method's long commit goes as a Paste from `text`.
    public static let maxTextBytes = Wire.maxTextBytes

    public var sequence: UInt64
    public var key: UInt32
    public var action: Action
    public var modifiers: InputModifiers
    public var consumedModifiers: InputModifiers?
    public var text: String
    public var unshiftedCodepoint: Unicode.Scalar?
    public var isComposing: Bool
    public var optionAsAlt: OptionAsAlt

    public init(
        sequence: UInt64, key: UInt32, action: Action, modifiers: InputModifiers = [],
        consumedModifiers: InputModifiers? = nil, text: String = "", unshiftedCodepoint: Unicode.Scalar? = nil,
        isComposing: Bool = false, optionAsAlt: OptionAsAlt = .always
    ) {
        self.sequence = sequence
        self.key = key
        self.action = action
        self.modifiers = modifiers
        self.consumedModifiers = consumedModifiers
        self.text = text
        self.unshiftedCodepoint = unshiftedCodepoint
        self.isComposing = isComposing
        self.optionAsAlt = optionAsAlt
    }

    private enum CodingKeys: String, CodingKey {
        case sequence
        case key
        case action
        case modifiers
        case consumedModifiers
        case text
        case unshifted
        case composing
        case optionAsAlt
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        sequence = try container.decode(UInt64.self, forKey: .sequence)
        key = try container.decode(UInt32.self, forKey: .key)
        action = try container.decode(Action.self, forKey: .action)
        modifiers = try container.decodeIfPresent(InputModifiers.self, forKey: .modifiers) ?? []
        consumedModifiers = try container.decodeIfPresent(InputModifiers.self, forKey: .consumedModifiers)
        text = try container.decodeIfPresent(String.self, forKey: .text) ?? ""
        guard text.utf8.count <= Self.maxTextBytes else {
            throw DecodingError.dataCorruptedError(
                forKey: .text, in: container, debugDescription: "over \(Self.maxTextBytes) bytes of text")
        }
        if let value = try container.decodeIfPresent(UInt32.self, forKey: .unshifted) {
            guard let scalar = Unicode.Scalar(value) else {
                throw DecodingError.dataCorruptedError(forKey: .unshifted, in: container, debugDescription: "not a Unicode scalar")
            }
            unshiftedCodepoint = scalar
        }
        isComposing = try container.decodeIfPresent(Bool.self, forKey: .composing) ?? false
        optionAsAlt = try container.decodeIfPresent(OptionAsAlt.self, forKey: .optionAsAlt) ?? .always
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(sequence, forKey: .sequence)
        try container.encode(key, forKey: .key)
        try container.encode(action, forKey: .action)
        try container.encode(modifiers, forKey: .modifiers)
        try container.encodeIfPresent(consumedModifiers, forKey: .consumedModifiers)
        try container.encode(text, forKey: .text)
        try container.encodeIfPresent(unshiftedCodepoint?.value, forKey: .unshifted)
        try container.encode(isComposing, forKey: .composing)
        try container.encode(optionAsAlt, forKey: .optionAsAlt)
    }
}

/// Text to paste. The helper brackets it while the program asks for bracketed paste, and refuses text that could
/// run a command with `unsafe-paste` unless `allowUnsafe` is set, so the app can ask first. Text is never cut. Text
/// that does not fit one frame goes in several Paste messages, each a paste of its own. `sequence` shares Input's
/// sequence space.
public struct PasteInput: Codable, Hashable, Sendable {
    public enum Source: String, Codable, Hashable, Sendable, CaseIterable {
        /// The user pasted from a clipboard.
        case clipboard
        /// Text inserted another way, such as a drop or an input method commit.
        case text
    }

    public var sequence: UInt64
    public var text: String
    public var source: Source
    public var allowUnsafe: Bool

    public init(sequence: UInt64, text: String, source: Source = .clipboard, allowUnsafe: Bool = false) {
        self.sequence = sequence
        self.text = text
        self.source = source
        self.allowUnsafe = allowUnsafe
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        sequence = try container.decode(UInt64.self, forKey: .sequence)
        text = try container.decode(String.self, forKey: .text)
        source = try container.decodeIfPresent(Source.self, forKey: .source) ?? .clipboard
        allowUnsafe = try container.decodeIfPresent(Bool.self, forKey: .allowUnsafe) ?? false
    }
}

/// The leaf gained or lost focus. The helper writes the focus report only while the program asks for one.
public struct FocusChange: Codable, Hashable, Sendable {
    public var focused: Bool

    public init(focused: Bool) {
        self.focused = focused
    }
}

/// A mouse event in the leaf's grid pixels, with the origin at the grid's top left, and the geometry that places it
/// in cells. The helper encodes it only while the program asks for mouse reports. Wheel motion is a press of a
/// wheel button.
public struct MouseInput: Codable, Hashable, Sendable {
    public enum Action: String, Codable, Hashable, Sendable, CaseIterable {
        case press
        case release
        case motion
    }

    public enum Button: String, Codable, Hashable, Sendable, CaseIterable {
        case left
        case right
        case middle
        case wheelUp
        case wheelDown
        case wheelLeft
        case wheelRight
        case back
        case forward
        case button10
        case button11
    }

    /// The drawn grid in pixels. Sizes are at least one, and a zero is malformed when read.
    public struct Geometry: Codable, Hashable, Sendable {
        public var screenWidth: UInt32
        public var screenHeight: UInt32
        public var cellWidth: UInt32
        public var cellHeight: UInt32
        public var paddingTop: UInt32
        public var paddingBottom: UInt32
        public var paddingLeft: UInt32
        public var paddingRight: UInt32

        public init(
            screenWidth: UInt32, screenHeight: UInt32, cellWidth: UInt32, cellHeight: UInt32, paddingTop: UInt32 = 0,
            paddingBottom: UInt32 = 0, paddingLeft: UInt32 = 0, paddingRight: UInt32 = 0
        ) {
            self.screenWidth = screenWidth
            self.screenHeight = screenHeight
            self.cellWidth = cellWidth
            self.cellHeight = cellHeight
            self.paddingTop = paddingTop
            self.paddingBottom = paddingBottom
            self.paddingLeft = paddingLeft
            self.paddingRight = paddingRight
        }

        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            func size(_ key: CodingKeys) throws -> UInt32 {
                let value = try container.decode(UInt32.self, forKey: key)
                guard value > 0 else {
                    throw DecodingError.dataCorruptedError(forKey: key, in: container, debugDescription: "must be at least one")
                }
                return value
            }
            screenWidth = try size(.screenWidth)
            screenHeight = try size(.screenHeight)
            cellWidth = try size(.cellWidth)
            cellHeight = try size(.cellHeight)
            paddingTop = try container.decodeIfPresent(UInt32.self, forKey: .paddingTop) ?? 0
            paddingBottom = try container.decodeIfPresent(UInt32.self, forKey: .paddingBottom) ?? 0
            paddingLeft = try container.decodeIfPresent(UInt32.self, forKey: .paddingLeft) ?? 0
            paddingRight = try container.decodeIfPresent(UInt32.self, forKey: .paddingRight) ?? 0
        }
    }

    public var action: Action
    public var button: Button?
    public var modifiers: InputModifiers
    public var x: Double
    public var y: Double
    public var isAnyButtonPressed: Bool
    public var geometry: Geometry

    public init(
        action: Action, button: Button?, modifiers: InputModifiers = [], x: Double, y: Double,
        isAnyButtonPressed: Bool = false, geometry: Geometry
    ) {
        self.action = action
        self.button = button
        self.modifiers = modifiers
        self.x = x
        self.y = y
        self.isAnyButtonPressed = isAnyButtonPressed
        self.geometry = geometry
    }

    private enum CodingKeys: String, CodingKey {
        case action
        case button
        case modifiers
        case x
        case y
        case anyButtonPressed
        case geometry
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        action = try container.decode(Action.self, forKey: .action)
        button = try container.decodeIfPresent(Button.self, forKey: .button)
        modifiers = try container.decodeIfPresent(InputModifiers.self, forKey: .modifiers) ?? []
        x = try container.decode(Double.self, forKey: .x)
        y = try container.decode(Double.self, forKey: .y)
        isAnyButtonPressed = try container.decodeIfPresent(Bool.self, forKey: .anyButtonPressed) ?? false
        geometry = try container.decode(Geometry.self, forKey: .geometry)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(action, forKey: .action)
        try container.encodeIfPresent(button, forKey: .button)
        try container.encode(modifiers, forKey: .modifiers)
        try container.encode(x, forKey: .x)
        try container.encode(y, forKey: .y)
        try container.encode(isAnyButtonPressed, forKey: .anyButtonPressed)
        try container.encode(geometry, forKey: .geometry)
    }
}
