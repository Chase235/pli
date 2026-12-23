import Foundation
import PliDesign
import Testing

/// Grok's palette and its plate (SPEC 11.16 and the room's round 1 mock).
@Suite struct CarbonTests {
    @Test func carbonTokensMatchTheMock() {
        func hexes(_ c: ColorTokens) -> [SRGB] {
            [c.bg, c.surface, c.surfaceRaised, c.surfaceLifted, c.rowHover, c.hairline, c.hairlineActive, c.grid,
             c.text, c.textDim, c.textFaint, c.accent, c.accentText, c.diffAdd, c.diffDel, c.limit]
        }
        let card: [UInt32] = [
            0x0A0A0A, 0x121212, 0x1E1E1E, 0x181818, 0x151515, 0x262626, 0x363636, 0x262626,
            0xE6E6E6, 0xA6A6A6, 0x808080, 0xFFFFFF, 0xFFFFFF, 0x78A641, 0xD977B1, 0xFF7A6E,
        ]
        #expect(hexes(Appearance.carbon.colors) == card.map(SRGB.init(hex:)))
        let plate = Appearance.carbonPlate.colors
        #expect([plate.bg, plate.text, plate.textDim, plate.textFaint] == [0xF7F7F7, 0x111111, 0x6B6B6B, 0x8F8F8F].map(SRGB.init(hex:)))
    }

    @Test func carbonTextReadsOnItsGrounds() {
        let colors = Appearance.carbon.colors
        #expect(APCA.lightness(text: colors.text, ground: colors.surface) >= 90)
        #expect(WCAG.contrast(colors.textDim, colors.surface) >= 4.5 && WCAG.contrast(colors.textDim, colors.surfaceRaised) >= 4.5)
        let plate = Appearance.carbonPlate.colors
        #expect(APCA.lightness(text: plate.text, ground: plate.bg) >= 75)
    }

    /// White is Carbon's only accent, so on the light plate its ink is the plate's own text.
    @Test func thePlatesAccentAndWarningReadOnIt() {
        let plate = Appearance.carbonPlate.colors
        #expect(plate.accent == plate.text && plate.accentText == plate.text)
        #expect(WCAG.contrast(plate.surface, plate.accentText) >= 4.5)
        #expect(WCAG.contrast(plate.surface, plate.limit) >= 4.5)
    }

    @Test func carbonKeepsGraphitesTerminalAndItsOwnDepth() {
        #expect(Appearance.carbon.terminal.ansi == Appearance.graphite.terminal.ansi)
        #expect(Appearance.carbon.isDark && !Appearance.carbonPlate.isDark)
        #expect(Appearance.carbon.opposite == .carbonPlate && Appearance.carbonPlate.opposite == .carbon)
    }

    @Test func carbonIsUnlisted() {
        #expect(!Appearance.allCases.contains(.carbon) && !Appearance.allCases.contains(.carbonPlate))
        #expect(Appearance.registered.contains(.carbon) && Appearance.registered.contains(.carbonPlate))
    }
}
