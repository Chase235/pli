import Foundation

extension Appearance {
    /// Grok's palette (SPEC 11.16): a near-black neutral ground with white as its only accent. Unlisted, so
    /// no shared loop over the palettes meets it.
    public static var carbon: Appearance { Carbon.registered.dark }
    /// The light inverse the wordmark sits on in Grok.
    public static var carbonPlate: Appearance { Carbon.registered.plate }
}

enum Carbon {
    /// Both register together, since each is the other's opposite.
    static let registered: (dark: Appearance, plate: Appearance) = (
        Appearance.register("carbon", definition, listed: false),
        Appearance.register("carbonPlate", plateDefinition, listed: false)
    )

    /// The round 1 mock's grays, each the nearest of 255 steps.
    static let colors = ColorTokens(
        bg: SRGB(hex: 0x0A0A0A),
        grid: SRGB(hex: 0x262626),
        surface: SRGB(hex: 0x121212),
        surfaceRaised: SRGB(hex: 0x1E1E1E),
        surfaceLifted: SRGB(hex: 0x181818),
        rowHover: SRGB(hex: 0x151515),
        hairline: SRGB(hex: 0x262626),
        hairlineActive: SRGB(hex: 0x363636),
        text: SRGB(hex: 0xE6E6E6),
        textDim: SRGB(hex: 0xA6A6A6),
        textFaint: SRGB(hex: 0x808080),
        accent: SRGB(hex: 0xFFFFFF),
        accentText: SRGB(hex: 0xFFFFFF),
        diffAdd: SRGB(hex: 0x78A641),
        diffDel: SRGB(hex: 0xD977B1),
        limit: SRGB(hex: 0xFF7A6E)
    )

    /// The mock gives the plate's ground and text, and the fills step down from that ground. White has no light inverse,
    /// so the plate's accent is its own ink.
    static let plateColors = ColorTokens(
        bg: SRGB(hex: 0xF7F7F7),
        grid: colors.grid,
        surface: SRGB(hex: 0xF7F7F7),
        surfaceRaised: SRGB(hex: 0xEBEBEB),
        surfaceLifted: colors.surfaceLifted,
        rowHover: SRGB(hex: 0xF2F2F2),
        hairline: SRGB(hex: 0xDDDDDD),
        hairlineActive: SRGB(hex: 0xCECECE),
        text: SRGB(hex: 0x111111),
        textDim: SRGB(hex: 0x6B6B6B),
        textFaint: SRGB(hex: 0x8F8F8F),
        accent: SRGB(hex: 0x111111),
        accentText: SRGB(hex: 0x111111),
        diffAdd: colors.diffAdd,
        diffDel: colors.diffDel,
        limit: SRGB(hex: 0xA13129)
    )

    /// Grok hosts no terminal, so Carbon borrows Graphite's rather than carrying a second one.
    static let definition = AppearanceDefinition(
        isDark: true, opposite: Appearance(id: "carbonPlate"), colors: colors, terminal: Appearance.graphite.terminal,
        depth: .graphite, inactiveScrim: 0.48, scrim: Scrim(blur: 12, tint: 0.60), paletteSelection: .hairlineActive)

    static let plateDefinition = AppearanceDefinition(
        isDark: false, opposite: Appearance(id: "carbon"), colors: plateColors, terminal: Appearance.graphite.terminal,
        depth: .day, inactiveScrim: 0.30, scrim: Scrim(blur: 12, tint: 0.55), paletteSelection: .hairline)
}
