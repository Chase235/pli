/// The colors a program picks inside a leaf, SPEC 15.1. The helper's terminal and the app's mirrors
/// both take the current appearance's palette.
public struct TerminalPalette: Sendable, Hashable {
    /// ANSI 0 to 15. Day turns the grey ladder over, light at 0 and dark at 7 and 15, so programs written
    /// for dark terminals keep reading on paper.
    public let ansi: [SRGB]
    /// Each selected cell keeps its own text color.
    public let selection: SRGB
    public let cursor: SRGB
    public let cursorText: SRGB

    /// All 256 entries: `ansi`, then the xterm cube and grey ramp, the 240 values libghostty-vt draws by default.
    public func table() -> [SRGB] {
        ansi + Self.cubeAndRamp
    }

    /// Entries 16 to 255, which both palettes share.
    public static let cubeAndRamp: [SRGB] = {
        let steps: [UInt8] = [0, 95, 135, 175, 215, 255]
        let cube = (0..<216).map { SRGB(red: steps[$0 / 36], green: steps[$0 / 6 % 6], blue: steps[$0 % 6]) }
        let ramp = (0..<24).map { step in
            let grey = UInt8(8 + 10 * step)
            return SRGB(red: grey, green: grey, blue: grey)
        }
        return cube + ramp
    }()

    public static let graphite = TerminalPalette(
        ansi: [
            0x0C0B09, 0xBB7365, 0x8FB593, 0xAB7A07, 0x7EA6CF, 0xC28FB0, 0x65AFB7, 0xD5D0C8,
            0x78736C, 0xCF8576, 0xA1C8A6, 0xCD7D09, 0x90B8E3, 0xD6A2C3, 0x78C3CA, 0xECE7E0,
        ].map(SRGB.init(hex:)),
        selection: SRGB(hex: 0x383530),
        cursor: ColorTokens.graphite.text,
        cursorText: ColorTokens.graphite.surface
    )

    public static let day = TerminalPalette(
        ansi: [
            0xE8E1D7, 0x7A3528, 0x497850, 0x8A6419, 0x416F9E, 0x8E567C, 0x29777E, 0x4B4741,
            0x807B73, 0x682418, 0x386640, 0x755411, 0x305E8B, 0x7C456B, 0x10656D, 0x38342F,
        ].map(SRGB.init(hex:)),
        selection: SRGB(hex: 0xD4CDC2),
        cursor: ColorTokens.day.text,
        cursorText: ColorTokens.day.surface
    )
}

extension Appearance {
    public var terminal: TerminalPalette {
        switch self {
        case .graphite: .graphite
        case .day: .day
        }
    }
}
