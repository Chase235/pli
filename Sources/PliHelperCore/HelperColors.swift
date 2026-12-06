import PliDesign
import PliProtocol
import PliTerminal

/// The colors a session's terminal answers with and draws from: its defaults, its 256-entry palette and the scheme
/// it reports. They come from an app's Appearance message, or from Graphite until one arrives (SPEC 8.6).
struct HelperColors: Equatable {
    var scheme: TerminalColorScheme
    var foreground: RGB
    var background: RGB
    var cursor: RGB
    var palette: [RGB]

    init(_ appearance: Appearance) {
        scheme = appearance.isDark ? .dark : .light
        foreground = RGB(appearance.colors.text)
        background = RGB(appearance.colors.surface)
        cursor = RGB(appearance.terminal.cursor)
        palette = appearance.terminal.table().map(RGB.init)
    }

    /// The sixteen colors replace ANSI 0 to 15. The rest of the table is the cube and ramp every palette shares.
    init(_ colors: TerminalColors) {
        scheme = colors.scheme == .dark ? .dark : .light
        foreground = RGB(colors.foreground)
        background = RGB(colors.background)
        cursor = RGB(colors.cursor)
        palette = colors.palette.map(RGB.init) + TerminalPalette.cubeAndRamp.map(RGB.init)
    }

    func apply(to terminal: Terminal) throws(TerminalError) {
        try terminal.setDefaultColors(foreground: foreground, background: background, cursor: cursor)
        try terminal.setPalette(palette)
        terminal.colorScheme = scheme
    }
}

private extension RGB {
    init(_ color: SRGB) {
        self.init(red: color.red, green: color.green, blue: color.blue)
    }

    init(_ color: TerminalColors.Color) {
        self.init(red: color.red, green: color.green, blue: color.blue)
    }
}
