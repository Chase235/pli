import CoreGraphics
import Testing
import PliDesign

@Suite struct ColorTokenTests {
    /// Every ground each text token sits on. `textFaint` never sits on `surfaceRaised` or `rowHover` (SPEC 15.1), and
    /// `textDim` sits on `hairline` in a count pill whose folder row is hovered (SPEC 11.2).
    static let grounds: [(token: ColorToken, on: [ColorToken])] = [
        (.text, [.bg, .surface, .surfaceRaised, .surfaceLifted, .rowHover]),
        (.textDim, [.surface, .surfaceRaised, .surfaceLifted, .hairline, .rowHover]),
        (.diffAdd, [.surface, .surfaceRaised, .surfaceLifted]),
        (.diffDel, [.surface, .surfaceRaised, .surfaceLifted]),
        (.limit, [.surface]),
        (.textFaint, [.surface, .surfaceLifted]),
    ]

    @Test(arguments: Appearance.allCases)
    func everyTextTokenClearsFourAndAHalfOnEachOfItsGrounds(_ appearance: Appearance) {
        let colors = appearance.colors
        for (token, grounds) in Self.grounds {
            for ground in grounds {
                let ratio = WCAG.contrast(colors[token], colors[ground])
                #expect(ratio >= 4.5, "\(token) on \(ground) reads \(ratio) to 1")
            }
        }
    }

    @Test(arguments: Appearance.allCases)
    func theAccentEdgeClearsThreeToOneOnSurface(_ appearance: Appearance) {
        let colors = appearance.colors
        #expect(WCAG.contrast(colors.accent, colors.surface) >= 3)
    }

    @Test(arguments: Appearance.allCases)
    func theActiveNumberClearsFourAndAHalfOnSurfaceRaised(_ appearance: Appearance) {
        let colors = appearance.colors
        #expect(WCAG.contrast(colors.accentText, colors.surfaceRaised) >= 4.5)
    }

    /// The scrim takes the card's tone, so faded text is text blended toward the card's fill.
    @Test(arguments: Appearance.allCases)
    func fadedTextStillReadsAsText(_ appearance: Appearance) {
        let colors = appearance.colors
        let inactive = blend(colors.text, opacity: 1 - Motion.inactiveScrim(appearance), over: colors.surface)
        let lifted = blend(colors.text, opacity: 1 - Motion.liftedScrim, over: colors.surfaceLifted)
        #expect(WCAG.contrast(inactive, colors.surface) >= 4.5, "inactive \(inactive)")
        #expect(WCAG.contrast(lifted, colors.surfaceLifted) >= 4.5, "lifted \(lifted)")
    }

    /// A hovered row must read as a step toward the active row and never as the active row: its band sits between the
    /// card's fill and the raised fill, and clear of both.
    @Test(arguments: Appearance.allCases)
    func theRowHoverBandSitsBetweenSurfaceAndSurfaceRaised(_ appearance: Appearance) {
        let colors = appearance.colors
        let (low, high) = (WCAG.luminance(colors.surface), WCAG.luminance(colors.surfaceRaised))
        let band = WCAG.luminance(colors.rowHover)
        #expect(min(low, high) < band && band < max(low, high), "luminance \(band) is not between \(low) and \(high)")
        for (name, channel) in [("red", \SRGB.red), ("green", \SRGB.green), ("blue", \SRGB.blue)] {
            let ends = [colors.surface[keyPath: channel], colors.surfaceRaised[keyPath: channel]]
            let value = colors.rowHover[keyPath: channel]
            #expect(ends.min()! <= value && value <= ends.max()!, "\(name) \(value) is outside \(ends)")
        }
        #expect(WCAG.contrast(colors.rowHover, colors.surface) >= 1.03, "the band reads against the card")
        #expect(WCAG.contrast(colors.rowHover, colors.surfaceRaised) >= 1.03, "the band reads apart from the active row")
    }

    @Test(arguments: Appearance.allCases)
    func theRowHoverBandIsNearerTheMiddleThanEitherEnd(_ appearance: Appearance) {
        let colors = appearance.colors
        let ends = [WCAG.luminance(colors.surface), WCAG.luminance(colors.surfaceRaised)]
        let share = (WCAG.luminance(colors.rowHover) - ends[0]) / (ends[1] - ends[0])
        #expect((0.3...0.7).contains(share), "the band sits \(share) of the way from surface to surfaceRaised")
    }

    @Test func eachAppearanceHasItsOwnTokens() {
        #expect(Appearance.graphite.colors == ColorTokens.graphite)
        #expect(Appearance.day.colors == ColorTokens.day)
        #expect(ColorTokens.graphite != ColorTokens.day)
    }

    @Test(arguments: Appearance.allCases)
    func eachTokenNamesItsOwnColor(_ appearance: Appearance) {
        let paths: [ColorToken: KeyPath<ColorTokens, SRGB>] = [
            .bg: \.bg, .grid: \.grid, .surface: \.surface, .surfaceRaised: \.surfaceRaised,
            .surfaceLifted: \.surfaceLifted, .rowHover: \.rowHover, .hairline: \.hairline, .hairlineActive: \.hairlineActive,
            .text: \.text, .textDim: \.textDim, .textFaint: \.textFaint, .accent: \.accent,
            .accentText: \.accentText, .diffAdd: \.diffAdd, .diffDel: \.diffDel,
            .limit: \.limit,
        ]
        #expect(Set(paths.keys) == Set(ColorToken.allCases))
        let colors = appearance.colors
        for (token, path) in paths {
            #expect(colors[token] == colors[keyPath: path], "\(token)")
        }
    }
}
