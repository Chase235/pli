import Testing
import PliDesign

/// The contrast checks are only as good as the arithmetic under them, so it answers to WCAG's own references.
@Suite struct WCAGTests {
    @Test func blackOnWhiteIsTwentyOneToOne() {
        #expect(abs(WCAG.contrast(SRGB(hex: 0x000000), SRGB(hex: 0xFFFFFF)) - 21) < 1e-9)
    }

    @Test func theSmallestGreyThatPassesOnWhiteReadsFourPointFiveFour() {
        let ratio = WCAG.contrast(SRGB(hex: 0x767676), SRGB(hex: 0xFFFFFF))
        #expect((ratio * 100).rounded() == 454)
        #expect(WCAG.contrast(SRGB(hex: 0x777777), SRGB(hex: 0xFFFFFF)) < 4.5)
    }

    @Test func orderDoesNotChangeTheRatio() {
        let (ink, paper) = (SRGB(hex: 0x38342F), SRGB(hex: 0xF6F1EA))
        #expect(WCAG.contrast(ink, paper) == WCAG.contrast(paper, ink))
    }

    @Test func aBlendMixesEachChannelAndRoundsToEightBits() {
        let mixed = blend(SRGB(red: 200, green: 101, blue: 0), opacity: 0.25, over: SRGB(red: 0, green: 0, blue: 100))
        #expect(mixed == SRGB(red: 50, green: 25, blue: 75))
        #expect(blend(SRGB(hex: 0xECE7E0), opacity: 1, over: SRGB(hex: 0x1A1917)) == SRGB(hex: 0xECE7E0))
    }
}
