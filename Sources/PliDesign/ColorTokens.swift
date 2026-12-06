/// SPEC 15.1's semantic colors. Every text token clears 4.5 to 1 on every ground it sits on.
public struct ColorTokens: Sendable, Hashable {
    public let bg: SRGB
    public let grid: SRGB
    public let surface: SRGB
    public let surfaceRaised: SRGB
    public let surfaceLifted: SRGB
    /// A hovered row's band: a step from `surface` toward `surfaceRaised`, so hover never reads as the active row.
    /// Like `surfaceRaised`, text on it takes `textDim` or stronger, since `textFaint` falls under 4.5 to 1 on Day's.
    public let rowHover: SRGB
    public let hairline: SRGB
    public let hairlineActive: SRGB
    public let text: SRGB
    public let textDim: SRGB
    /// Never on `surfaceRaised`, where it falls under 4.5 to 1. Text there takes `textDim` or stronger.
    public let textFaint: SRGB
    /// A graphic, held to 3 to 1. Day's reads only 3.14 to 1 as text on the active row, hence `accentText`.
    public let accent: SRGB
    public let accentText: SRGB
    public let diffAdd: SRGB
    public let diffDel: SRGB
    /// The usage gauges' fill and number once a weekly limit runs ahead of the week or is spent (SPEC 11.12). The
    /// terminal's bright red, so it reads as a warning and sits apart from the accent.
    public let limit: SRGB

    public subscript(token: ColorToken) -> SRGB {
        switch token {
        case .bg: bg
        case .grid: grid
        case .surface: surface
        case .surfaceRaised: surfaceRaised
        case .surfaceLifted: surfaceLifted
        case .rowHover: rowHover
        case .hairline: hairline
        case .hairlineActive: hairlineActive
        case .text: text
        case .textDim: textDim
        case .textFaint: textFaint
        case .accent: accent
        case .accentText: accentText
        case .diffAdd: diffAdd
        case .diffDel: diffDel
        case .limit: limit
        }
    }

    public static let graphite = ColorTokens(
        bg: SRGB(hex: 0x131211),
        grid: SRGB(hex: 0x2B2926),
        surface: SRGB(hex: 0x1A1917),
        surfaceRaised: SRGB(hex: 0x25231F),
        surfaceLifted: SRGB(hex: 0x22201D),
        rowHover: SRGB(hex: 0x1F1E1B),
        hairline: SRGB(hex: 0x2C2A26),
        hairlineActive: SRGB(hex: 0x3D3A35),
        text: SRGB(hex: 0xECE7E0),
        textDim: SRGB(hex: 0xA7A198),
        textFaint: SRGB(hex: 0x8C867F),
        accent: SRGB(hex: 0xD4BC82),
        accentText: SRGB(hex: 0xD4BC82),
        diffAdd: SRGB(hex: 0x8EAE8A),
        diffDel: SRGB(hex: 0xCF8F82),
        limit: SRGB(hex: 0xCF8576)
    )

    public static let day = ColorTokens(
        bg: SRGB(hex: 0xECE6DE),
        grid: SRGB(hex: 0xD2CABF),
        surface: SRGB(hex: 0xF6F1EA),
        surfaceRaised: SRGB(hex: 0xE8E1D7),
        surfaceLifted: SRGB(hex: 0xFCF9F5),
        rowHover: SRGB(hex: 0xEFE9E0),
        hairline: SRGB(hex: 0xDDD5CA),
        hairlineActive: SRGB(hex: 0xC9BFB2),
        text: SRGB(hex: 0x38342F),
        textDim: SRGB(hex: 0x59554D),
        textFaint: SRGB(hex: 0x746D65),
        accent: SRGB(hex: 0xC4623B),
        accentText: SRGB(hex: 0x87400B),
        diffAdd: SRGB(hex: 0x446F41),
        diffDel: SRGB(hex: 0x9F4D39),
        limit: SRGB(hex: 0x682418)
    )
}

/// Each case is spelled as SPEC 15.1's table names its token.
public enum ColorToken: String, Sendable, CaseIterable {
    case bg
    case grid
    case surface
    case surfaceRaised
    case surfaceLifted
    case rowHover
    case hairline
    case hairlineActive
    case text
    case textDim
    case textFaint
    case accent
    case accentText
    case diffAdd
    case diffDel
    case limit
}

extension Appearance {
    public var colors: ColorTokens {
        switch self {
        case .graphite: .graphite
        case .day: .day
        }
    }
}
