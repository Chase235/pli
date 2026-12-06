import CoreGraphics
import PliDesign
import Testing

@Suite struct CommandPaletteDesignTests {
    @Test func theRowsAreEightPointsPaddedAndFourApart() {
        typealias P = Metrics.CommandPalette
        #expect(P.rowPadding == 8 && P.rowGap == 4 && P.fieldHeight == 48 && P.maxWidth == 500 && P.top == 0.05)
        #expect(P.rowHeight == 2 * P.rowPadding + P.rowTextHeight)
        #expect(P.rowPitch == P.rowHeight + P.rowGap)
    }

    @Test func theFieldIsSetInTheDisplaySize() {
        #expect(Typography.paletteField == Typography.display)
    }

    /// Everything on the selected row takes `text`, and the row has to read as a row against the card it lies on.
    @Test(arguments: Appearance.allCases)
    func theSelectedRowHoldsTextAndStaysVisible(_ appearance: Appearance) {
        let colors = appearance.colors
        let fill = colors[appearance.paletteSelection]
        let card = colors[appearance.depth.overlayFill]
        #expect(WCAG.contrast(colors.text, fill) >= 4.5)
        #expect(WCAG.contrast(colors.textDim, card) >= 4.5, "the rows that are not selected")
        #expect(WCAG.contrast(fill, card) >= 1.3, "\(appearance)")
    }
}
