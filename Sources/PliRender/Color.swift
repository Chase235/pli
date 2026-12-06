import CoreGraphics
import PliDesign
import PliTerminal

/// The colors a leaf draws with when the program has not set its own.
public struct RenderTheme: Sendable, Hashable {
    public var background: RGB
    public var foreground: RGB
    public var selection: RGB
    public var cursor: RGB?
    public var faintOpacity: UInt8
    /// All 256 colors the terminal starts with, or nil to keep its own.
    public var palette: [RGB]?
    /// Cells on the default background draw clear, so the card behind the layer gives the frame its tone and a
    /// folder lift recolors it with no redraw (SPEC 8.2). A background the program sets for itself still draws.
    public var clearsBackground: Bool

    public init(
        background: RGB, foreground: RGB, selection: RGB, cursor: RGB? = nil, faintOpacity: UInt8 = 128,
        palette: [RGB]? = nil, clearsBackground: Bool = false
    ) {
        self.background = background
        self.foreground = foreground
        self.selection = selection
        self.cursor = cursor
        self.faintOpacity = faintOpacity
        self.palette = palette
        self.clearsBackground = clearsBackground
    }

    /// An appearance's terminal: `text` on a clear `surface`, its selection fill and cursor, and its 256 colors
    /// (SPEC 15.1). The glyph under a block cursor takes the default background, the palette's cursor text.
    public init(_ appearance: Appearance) {
        let colors = appearance.colors, terminal = appearance.terminal
        self.init(
            background: RGB(colors.surface), foreground: RGB(colors.text), selection: RGB(terminal.selection),
            cursor: RGB(terminal.cursor), palette: terminal.table().map(RGB.init), clearsBackground: true)
    }

    /// A neutral dark theme on an opaque ground, for a leaf drawn with no appearance.
    public static let pli = RenderTheme(
        background: RGB(red: 0x11, green: 0x11, blue: 0x11),
        foreground: RGB(red: 0xD9, green: 0xD9, blue: 0xD9),
        selection: RGB(red: 0x3A, green: 0x3A, blue: 0x3A))
}

extension RGB {
    init(_ color: SRGB) {
        self.init(red: color.red, green: color.green, blue: color.blue)
    }

    func packed(alpha: UInt8 = 255) -> UInt32 {
        UInt32(red) | UInt32(green) << 8 | UInt32(blue) << 16 | UInt32(alpha) << 24
    }

    var layerColor: CGColor {
        CGColor(srgbRed: CGFloat(red) / 255, green: CGFloat(green) / 255, blue: CGFloat(blue) / 255, alpha: 1)
    }
}
