import GhosttyVt

public struct KeyModifiers: OptionSet, Hashable, Sendable {
    public let rawValue: UInt16

    public init(rawValue: UInt16) {
        self.rawValue = rawValue
    }

    public static let shift = KeyModifiers(rawValue: 1 << 0)
    public static let control = KeyModifiers(rawValue: 1 << 1)
    public static let alt = KeyModifiers(rawValue: 1 << 2)
    public static let `super` = KeyModifiers(rawValue: 1 << 3)
    public static let capsLock = KeyModifiers(rawValue: 1 << 4)
    public static let numLock = KeyModifiers(rawValue: 1 << 5)
    /// The side bits say the right-hand key is down. Each counts only with its modifier.
    public static let rightShift = KeyModifiers(rawValue: 1 << 6)
    public static let rightControl = KeyModifiers(rawValue: 1 << 7)
    public static let rightAlt = KeyModifiers(rawValue: 1 << 8)
    public static let rightSuper = KeyModifiers(rawValue: 1 << 9)
}

public enum KeyAction: Hashable, Sendable {
    case press, release, `repeat`

    var ghostty: GhosttyKeyAction {
        switch self {
        case .press: GHOSTTY_KEY_ACTION_PRESS
        case .release: GHOSTTY_KEY_ACTION_RELEASE
        case .repeat: GHOSTTY_KEY_ACTION_REPEAT
        }
    }
}

/// Which Option keys send Alt instead of composing characters. A new encoder sends Alt for both,
/// as SPEC 8.4 sets.
public enum OptionAsAlt: Hashable, Sendable {
    case never, always, leftOnly, rightOnly

    var ghostty: GhosttyOptionAsAlt {
        switch self {
        case .never: GHOSTTY_OPTION_AS_ALT_FALSE
        case .always: GHOSTTY_OPTION_AS_ALT_TRUE
        case .leftOnly: GHOSTTY_OPTION_AS_ALT_LEFT
        case .rightOnly: GHOSTTY_OPTION_AS_ALT_RIGHT
        }
    }

    package func sendsAlt(_ modifiers: KeyModifiers) -> Bool {
        guard modifiers.contains(.alt) else { return false }
        switch self {
        case .never: return false
        case .always: return true
        case .leftOnly: return !modifiers.contains(.rightAlt)
        case .rightOnly: return modifiers.contains(.rightAlt)
        }
    }
}

/// A key event from any platform. Text is what the layout typed, before Control applied.
/// Consumed modifiers are the ones the layout used for the text. Nil means every modifier
/// except Control, Super and an Option that sends Alt, as Ghostty assumes on macOS.
public struct KeyEvent: Hashable, Sendable {
    public var key: Key
    public var action: KeyAction
    public var modifiers: KeyModifiers
    public var consumedModifiers: KeyModifiers?
    public var text: String
    public var unshiftedCodepoint: Unicode.Scalar?
    public var isComposing: Bool

    public init(
        key: Key,
        action: KeyAction = .press,
        modifiers: KeyModifiers = [],
        consumedModifiers: KeyModifiers? = nil,
        text: String = "",
        unshiftedCodepoint: Unicode.Scalar? = nil,
        isComposing: Bool = false
    ) {
        self.key = key
        self.action = action
        self.modifiers = modifiers
        self.consumedModifiers = consumedModifiers
        self.text = text
        self.unshiftedCodepoint = unshiftedCodepoint
        self.isComposing = isComposing
    }

    // The key event header forbids C0, DEL and the macOS function key range in text, since
    // the encoder derives those keys itself. Such text is dropped whole.
    var encodableText: String {
        let unsafe = text.unicodeScalars.contains { isControl($0) || (0xF700...0xF8FF).contains($0.value) }
        return unsafe ? "" : text
    }
}

/// Turns key events into the bytes a program expects, from the terminal's live modes.
/// Confined to one thread at a time, like a terminal.
public final class KeyEncoder {
    public var optionAsAlt: OptionAsAlt = .always
    private let encoder: GhosttyKeyEncoder
    private let event: GhosttyKeyEvent

    public convenience init() throws(TerminalError) {
        try self.init(allocator: nil)
    }

    init(allocator: UnsafePointer<GhosttyAllocator>?) throws(TerminalError) {
        var madeEncoder: GhosttyKeyEncoder?
        try check(ghostty_key_encoder_new(allocator, &madeEncoder), "ghostty_key_encoder_new")
        guard let madeEncoder else { throw .library(call: "ghostty_key_encoder_new", code: 0) }
        var madeEvent: GhosttyKeyEvent?
        let result = ghostty_key_event_new(allocator, &madeEvent)
        guard result == GHOSTTY_SUCCESS, let madeEvent else {
            ghostty_key_encoder_free(madeEncoder)
            throw TerminalError(result, call: "ghostty_key_event_new")
        }
        encoder = madeEncoder
        event = madeEvent
    }

    deinit {
        ghostty_key_event_free(event)
        ghostty_key_encoder_free(encoder)
    }

    public func encode(_ keyEvent: KeyEvent, for terminal: Terminal) throws(TerminalError) -> [UInt8] {
        terminal.enter()
        defer { terminal.leave() }
        try check(ghostty_key_encoder_set_from_terminal(encoder, terminal.handle), "ghostty_key_encoder_set_from_terminal")
        var optionAsAlt = self.optionAsAlt.ghostty
        try check(
            ghostty_key_encoder_set(encoder, GHOSTTY_KEY_ENCODER_OPT_MACOS_OPTION_AS_ALT, &optionAsAlt),
            "ghostty_key_encoder_set(MACOS_OPTION_AS_ALT)")
        var consumed = keyEvent.consumedModifiers ?? keyEvent.modifiers.subtracting([.control, .super])
        if keyEvent.consumedModifiers == nil, self.optionAsAlt.sendsAlt(keyEvent.modifiers) { consumed.remove(.alt) }
        try check(ghostty_key_event_set_action(event, keyEvent.action.ghostty), "ghostty_key_event_set_action")
        try check(ghostty_key_event_set_key(event, keyEvent.key.ghostty), "ghostty_key_event_set_key")
        try check(ghostty_key_event_set_mods(event, keyEvent.modifiers.rawValue), "ghostty_key_event_set_mods")
        try check(ghostty_key_event_set_consumed_mods(event, consumed.rawValue), "ghostty_key_event_set_consumed_mods")
        try check(
            ghostty_key_event_set_unshifted_codepoint(event, keyEvent.unshiftedCodepoint?.value ?? 0),
            "ghostty_key_event_set_unshifted_codepoint")
        try check(ghostty_key_event_set_composing(event, keyEvent.isComposing), "ghostty_key_event_set_composing")
        var text = keyEvent.encodableText
        // The event borrows the text bytes, so it is cleared before they go out of scope.
        let encoded = text.withUTF8 { utf8 in
            ghostty_key_event_set_utf8(event, GhosttyString(ptr: utf8.baseAddress, len: utf8.count))
            defer { ghostty_key_event_set_utf8(event, GhosttyString(ptr: nil, len: 0)) }
            return encodeEvent()
        }
        return try encoded.get()
    }

    private func encodeEvent() -> Result<[UInt8], TerminalError> {
        var needed = 0
        let quick = withUnsafeTemporaryAllocation(of: UInt8.self, capacity: 64) { buffer in
            let result = ghostty_key_encoder_encode(encoder, event, buffer.baseAddress, buffer.count, &needed)
            return result == GHOSTTY_SUCCESS ? Array(buffer.prefix(needed)) : nil
        }
        if let quick { return .success(quick) }
        var output = [UInt8](repeating: 0, count: needed)
        var written = 0
        let result = ghostty_key_encoder_encode(encoder, event, &output, output.count, &written)
        guard result == GHOSTTY_SUCCESS else { return .failure(TerminalError(result, call: "ghostty_key_encoder_encode")) }
        return .success(Array(output.prefix(written)))
    }
}
