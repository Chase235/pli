import PliDesign
import PliProtocol

extension Appearance {
    /// What a helper is told for its color answers (SPEC 8.6): the frame's `text` and `surface` as the default
    /// foreground and background, the palette's cursor and selection, and its sixteen ANSI colors.
    var terminalColors: TerminalColors {
        func color(_ value: SRGB) -> TerminalColors.Color {
            TerminalColors.Color(red: value.red, green: value.green, blue: value.blue)
        }
        guard let colors = TerminalColors(
            scheme: isDark ? .dark : .light, foreground: color(self.colors.text), background: color(self.colors.surface),
            cursor: color(terminal.cursor), selection: color(terminal.selection), palette: terminal.ansi.map(color))
        else { preconditionFailure("a palette holds \(TerminalColors.paletteCount) ANSI colors") }
        return colors
    }
}
