import Testing
import PliDesign

@Suite struct TerminalPaletteTests {
    static let chromatic = [1, 2, 3, 4, 5, 6, 9, 10, 11, 12, 13, 14]
    static let brightBlack = 8

    @Test(arguments: Appearance.allCases)
    func theTableHoldsAllTwoHundredFiftySixColorsWithTheSixteenFirst(_ appearance: Appearance) {
        let palette = appearance.terminal
        let table = palette.table()
        #expect(palette.ansi.count == 16)
        #expect(table.count == 256)
        #expect(Array(table.prefix(16)) == palette.ansi)
    }

    /// Values from xterm's own 256-color table, so the cube and the ramp are checked against more than their formula.
    @Test func sixteenAndUpAreXtermsCubeAndGreyRamp() {
        let xterm: [Int: UInt32] = [
            16: 0x000000, 17: 0x00005F, 21: 0x0000FF, 22: 0x005F00, 46: 0x00FF00, 52: 0x5F0000, 59: 0x5F5F5F,
            88: 0x870000, 124: 0xAF0000, 160: 0xD70000, 196: 0xFF0000, 202: 0xFF5F00, 226: 0xFFFF00,
            231: 0xFFFFFF, 232: 0x080808, 233: 0x121212, 243: 0x767676, 244: 0x808080, 255: 0xEEEEEE,
        ]
        let table = TerminalPalette.graphite.table()
        for (index, hex) in xterm {
            #expect(table[index] == SRGB(hex: hex), "index \(index)")
        }
        #expect(TerminalPalette.day.table().suffix(240) == table.suffix(240))
    }

    @Test(arguments: Appearance.allCases)
    func everyChromaticColorReadsAsTextOnSurface(_ appearance: Appearance) {
        let palette = appearance.terminal
        for index in Self.chromatic {
            let ratio = WCAG.contrast(palette.ansi[index], appearance.colors.surface)
            #expect(ratio >= 4.5, "ANSI \(index) \(palette.ansi[index]) reads \(ratio) to 1")
        }
    }

    @Test(arguments: Appearance.allCases)
    func brightBlackReadsAsDimTextOnSurface(_ appearance: Appearance) {
        #expect(WCAG.contrast(appearance.terminal.ansi[Self.brightBlack], appearance.colors.surface) >= 3)
    }

    @Test(arguments: Appearance.allCases)
    func textKeepsReadingOnTheSelection(_ appearance: Appearance) {
        #expect(WCAG.contrast(appearance.colors.text, appearance.terminal.selection) >= 4.5)
    }

    @Test(arguments: Appearance.allCases)
    func theCursorIsTextWithItsGlyphInSurface(_ appearance: Appearance) {
        #expect(appearance.terminal.cursor == appearance.colors.text)
        #expect(appearance.terminal.cursorText == appearance.colors.surface)
    }

    @Test func theCubeAndRampAreThePartOfTheTableEveryPaletteShares() {
        #expect(TerminalPalette.cubeAndRamp.count == 240)
        for appearance in Appearance.allCases {
            #expect(Array(appearance.terminal.table().dropFirst(16)) == TerminalPalette.cubeAndRamp)
        }
    }

    @Test func graphiteIsDarkAndDayIsLight() {
        #expect(Appearance.graphite.isDark)
        #expect(!Appearance.day.isDark)
    }
}
