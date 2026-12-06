import PliDesign
import PliProtocol
import PliTerminal
@testable import PliUI
import Testing

@MainActor @Suite struct TerminalAppearanceTests {
    private func color(_ value: SRGB) -> TerminalColors.Color {
        TerminalColors.Color(red: value.red, green: value.green, blue: value.blue)
    }

    @Test(arguments: Appearance.allCases)
    func theColorsAHelperGetsAreTheAppearancesTerminalPalette(_ appearance: Appearance) {
        let colors = appearance.terminalColors
        #expect(colors.scheme == (appearance == .graphite ? .dark : .light))
        #expect(colors.foreground == color(appearance.colors.text))
        #expect(colors.background == color(appearance.colors.surface))
        #expect(colors.cursor == color(appearance.terminal.cursor))
        #expect(colors.selection == color(appearance.terminal.selection))
        #expect(colors.palette == appearance.terminal.ansi.map(color))
    }

    @Test func graphiteAndDayDifferInEveryColorThatAnswersAQuery() {
        let graphite = Appearance.graphite.terminalColors, day = Appearance.day.terminalColors
        #expect(graphite != day)
        #expect(graphite.foreground != day.foreground)
        #expect(graphite.background != day.background)
        #expect(graphite.scheme != day.scheme)
    }
}
