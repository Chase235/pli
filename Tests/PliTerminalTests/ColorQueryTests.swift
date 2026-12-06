import Testing
@testable import PliTerminal

@Suite struct ColorQueryTests {
    private func answers(_ terminal: Terminal) -> Box {
        let box = Box()
        terminal.onWritePTY = { box.bytes.append(contentsOf: $0) }
        return box
    }

    private final class Box {
        var bytes: [UInt8] = []
        var text: String { String(decoding: bytes, as: UTF8.self) }
    }

    @Test func aTerminalWithNoSchemeLeavesASchemeQueryUnanswered() throws {
        let terminal = try makeTerminal()
        let box = answers(terminal)
        terminal.write("\u{1b}[?996n")
        #expect(box.bytes.isEmpty)
    }

    @Test func theSchemeAnswersAQueryDarkAsOneAndLightAsTwo() throws {
        let terminal = try makeTerminal()
        let box = answers(terminal)
        terminal.colorScheme = .dark
        terminal.write("\u{1b}[?996n")
        #expect(box.bytes == bytes("\u{1b}[?997;1n"))
        box.bytes.removeAll()
        terminal.colorScheme = .light
        terminal.write("\u{1b}[?996n")
        #expect(box.bytes == bytes("\u{1b}[?997;2n"))
        box.bytes.removeAll()
        terminal.colorScheme = nil
        terminal.write("\u{1b}[?996n")
        #expect(box.bytes.isEmpty)
    }

    @Test func theReportIsTheBytesTheQueryAnswersWith() {
        #expect(TerminalColorScheme.dark.report == bytes("\u{1b}[?997;1n"))
        #expect(TerminalColorScheme.light.report == bytes("\u{1b}[?997;2n"))
    }

    @Test func aProgramTurnsModeTwentyThirtyOneOnAndOff() throws {
        let terminal = try makeTerminal()
        #expect(!terminal.isEnabled(.reportColorScheme))
        terminal.write("\u{1b}[?2031h")
        #expect(terminal.isEnabled(.reportColorScheme))
        terminal.write("\u{1b}[?2031l")
        #expect(!terminal.isEnabled(.reportColorScheme))
    }

    @Test func aFullResetTurnsTheModeOff() throws {
        let terminal = try makeTerminal()
        terminal.write("\u{1b}[?2031h")
        terminal.reset()
        #expect(!terminal.isEnabled(.reportColorScheme))
    }

    @Test func theDefaultColorsAnswerOSCTenElevenAndTwelve() throws {
        let terminal = try makeTerminal()
        let box = answers(terminal)
        try terminal.setDefaultColors(
            foreground: RGB(red: 0xEC, green: 0xE7, blue: 0xE0), background: RGB(red: 0x12, green: 0x11, blue: 0x0F),
            cursor: RGB(red: 0xAB, green: 0xCD, blue: 0xEF))
        terminal.write("\u{1b}]10;?\u{07}\u{1b}]11;?\u{07}\u{1b}]12;?\u{07}")
        #expect(box.text == "\u{1b}]10;rgb:ecec/e7e7/e0e0\u{07}\u{1b}]11;rgb:1212/1111/0f0f\u{07}\u{1b}]12;rgb:abab/cdcd/efef\u{07}")
    }

    @Test func thePaletteAnswersAnOSCFourQuery() throws {
        let terminal = try makeTerminal()
        let box = answers(terminal)
        var palette = (0 ..< 256).map { RGB(red: UInt8($0), green: 0, blue: 0) }
        palette[1] = RGB(red: 0x7A, green: 0x35, blue: 0x28)
        palette[200] = RGB(red: 1, green: 2, blue: 3)
        try terminal.setPalette(palette)
        terminal.write("\u{1b}]4;1;?\u{07}\u{1b}]4;200;?\u{07}")
        #expect(box.text == "\u{1b}]4;1;rgb:7a7a/3535/2828\u{07}\u{1b}]4;200;rgb:0101/0202/0303\u{07}")
    }

    @Test func aNewPaletteChangesTheAnswerAtOnce() throws {
        let terminal = try makeTerminal()
        let box = answers(terminal)
        var palette = (0 ..< 256).map { _ in RGB(red: 0, green: 0, blue: 0) }
        try terminal.setPalette(palette)
        palette[2] = RGB(red: 0xFF, green: 0x80, blue: 0x00)
        try terminal.setPalette(palette)
        terminal.write("\u{1b}]4;2;?\u{07}")
        #expect(box.text == "\u{1b}]4;2;rgb:ffff/8080/0000\u{07}")
    }

    @Test func aProgramThatResetsItsOwnColorGetsTheHostsBack() throws {
        let terminal = try makeTerminal()
        let box = answers(terminal)
        try terminal.setDefaultColors(
            foreground: RGB(red: 1, green: 2, blue: 3), background: RGB(red: 4, green: 5, blue: 6), cursor: nil)
        terminal.write("\u{1b}]11;rgb:ff/00/00\u{07}\u{1b}]11;?\u{07}")
        #expect(box.text == "\u{1b}]11;rgb:ffff/0000/0000\u{07}")
        box.bytes.removeAll()
        terminal.write("\u{1b}]111\u{07}\u{1b}]11;?\u{07}")
        #expect(box.text == "\u{1b}]11;rgb:0404/0505/0606\u{07}")
    }

    @Test func aFullResetKeepsTheSchemeTheHostSet() throws {
        let terminal = try makeTerminal()
        let box = answers(terminal)
        terminal.colorScheme = .light
        terminal.write("\u{1b}c\u{1b}[?996n")
        #expect(box.text == "\u{1b}[?997;2n")
    }
}
