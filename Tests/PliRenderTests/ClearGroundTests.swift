import CoreGraphics
import PliDesign
@testable import PliRender
import PliTerminal
import Testing

private let esc = "\u{1b}"

/// One premultiplied pixel, as the surface holds it.
private struct RGBA: Equatable, CustomStringConvertible {
    var red: Int
    var green: Int
    var blue: Int
    var alpha: Int

    var description: String { "(\(red), \(green), \(blue), \(alpha))" }

    /// This pixel laid over an opaque ground, as Core Animation lays the surface over the card.
    func over(_ ground: RGB) -> RGB {
        func channel(_ source: Int, _ under: UInt8) -> UInt8 {
            UInt8(clamping: source + (Int(under) * (255 - alpha) + 127) / 255)
        }
        return RGB(red: channel(red, ground.red), green: channel(green, ground.green), blue: channel(blue, ground.blue))
    }
}

/// A capture's pixels with their alpha, read without color conversion or blending.
private struct ClearPixels {
    let width: Int
    let height: Int
    private let bytes: [UInt8]

    init(_ image: CGImage) throws {
        width = image.width
        height = image.height
        var data = [UInt8](repeating: 0, count: width * height * 4)
        let info = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        let drawn = data.withUnsafeMutableBytes { raw -> Bool in
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let context = CGContext(
                    data: raw.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8,
                    bytesPerRow: image.width * 4, space: space, bitmapInfo: info)
            else { return false }
            context.setBlendMode(.copy)
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            return true
        }
        guard drawn else { throw TestError(description: "decode") }
        bytes = data
    }

    subscript(x: Int, y: Int) -> RGBA {
        let i = (y * width + x) * 4
        return RGBA(red: Int(bytes[i]), green: Int(bytes[i + 1]), blue: Int(bytes[i + 2]), alpha: Int(bytes[i + 3]))
    }
}

extension RGB {
    fileprivate init(_ color: SRGB) {
        self.init(red: color.red, green: color.green, blue: color.blue)
    }
}

/// The opaque twin of a clear theme, which paints the same ground the card would show.
private func opaque(_ theme: RenderTheme) -> RenderTheme {
    var copy = theme
    copy.clearsBackground = false
    return copy
}

/// Two leaves on one renderer, fed the same bytes, one on a clear ground and one on its opaque twin, both on the same
/// drawing path.
private struct GroundPair {
    let clear: LeafRenderer
    let solid: LeafRenderer
    let terminals: (clear: Terminal, solid: Terminal)
    let metrics: CellMetrics
    let padding: Int

    init(_ appearance: Appearance, columns: Int = 60, rows: Int = 9, scale: Double, cpuRowLimit: Int) throws {
        let renderer = try Renderer()
        let metrics = try CellMetrics(pointSize: 13, scale: scale)
        let theme = RenderTheme(appearance)
        let padding = 4
        func leaf(_ theme: RenderTheme) throws -> LeafRenderer {
            let leaf = try LeafRenderer(
                renderer: renderer, pointSize: 13, scale: scale, width: columns * metrics.width + 2 * padding,
                height: rows * metrics.height + 2 * padding, padding: padding, theme: theme)
            leaf.cpuRowLimit = cpuRowLimit
            if cpuRowLimit == .max { leaf.cpuWorkLimit = .max }
            return leaf
        }
        clear = try leaf(theme)
        solid = try leaf(opaque(theme))
        terminals = (
            try Terminal(columns: columns, rows: rows, scrollbackLimitBytes: 0),
            try Terminal(columns: columns, rows: rows, scrollbackLimitBytes: 0)
        )
        try clear.attach(terminals.clear)
        try solid.attach(terminals.solid)
        self.metrics = metrics
        self.padding = padding
    }

    func write(_ text: String) {
        terminals.clear.write(text)
        terminals.solid.write(text)
    }

    func select(_ from: GridPoint, _ to: GridPoint) throws {
        try terminals.clear.select(from: from, to: to)
        try terminals.solid.select(from: from, to: to)
    }

    func render() throws -> (clear: ClearPixels, solid: Pixels) {
        _ = try clear.renderSettled()
        _ = try solid.renderSettled()
        return (try ClearPixels(try #require(try clear.capture())), try Pixels(try #require(try solid.capture())))
    }

    /// The largest step between the clear frame laid over `ground` and the opaque one, and how many pixels differ.
    func difference(over ground: RGB) throws -> (maximum: Int, differing: Int, clearPixels: Int) {
        let (layered, solid) = try render()
        var maximum = 0, differing = 0, clearPixels = 0
        for y in 0..<solid.height {
            for x in 0..<solid.width {
                let pixel = layered[x, y]
                if pixel.alpha == 0 { clearPixels += 1 }
                let step = pixel.over(ground).distance(to: solid[x, y])
                if step > 0 { differing += 1 }
                maximum = max(maximum, step)
            }
        }
        return (maximum, differing, clearPixels)
    }
}

enum DrawingPath: String, CaseIterable, Sendable {
    case cpu, gpu

    var rowLimit: Int { self == .cpu ? .max : 0 }
}

@Suite struct ClearGroundTests {
    @Test(arguments: Appearance.allCases)
    func anAppearancesThemeIsTheDesignLibrarysColors(_ appearance: Appearance) throws {
        let theme = RenderTheme(appearance)
        let colors = appearance.colors, terminal = appearance.terminal
        #expect(theme.background == RGB(colors.surface))
        #expect(theme.foreground == RGB(colors.text))
        #expect(theme.selection == RGB(terminal.selection))
        #expect(theme.cursor == RGB(terminal.cursor))
        #expect(theme.background == RGB(terminal.cursorText), "the glyph under a block cursor takes the default background")
        #expect(theme.palette == terminal.table().map(RGB.init))
        #expect(theme.clearsBackground)
    }

    @Test(arguments: DrawingPath.allCases)
    func aClearThemeLeavesTheDefaultBackgroundTransparent(_ path: DrawingPath) throws {
        let pair = try GroundPair(.graphite, columns: 12, rows: 3, scale: 2, cpuRowLimit: path.rowLimit)
        pair.write("ab\(esc)[?25l")
        let (clear, _) = try pair.render()
        #expect(pair.clear.lastFrame.drewOnCPU == (path == .cpu))
        #expect(clear[1, 1] == RGBA(red: 0, green: 0, blue: 0, alpha: 0), "padding")
        let empty = (x: pair.padding + 8 * pair.metrics.width + 2, y: pair.padding + 2 * pair.metrics.height + 2)
        #expect(clear[empty.x, empty.y].alpha == 0, "an empty cell")
        var inked = 0
        for y in pair.padding..<(pair.padding + pair.metrics.height) {
            for x in pair.padding..<(pair.padding + 2 * pair.metrics.width) where clear[x, y].alpha > 0 { inked += 1 }
        }
        #expect(inked > 10, "the glyphs carry their own coverage")
    }

    @Test(arguments: Appearance.allCases, DrawingPath.allCases)
    func aClearFrameOverItsCardIsTheOpaqueFrame(_ appearance: Appearance, _ path: DrawingPath) throws {
        for scale in [1.0, 2.0] {
            let pair = try GroundPair(appearance, scale: scale, cpuRowLimit: path.rowLimit)
            pair.write(scene + "\(esc)[2 q\(esc)[9;12H")
            try pair.select(GridPoint(column: 3, row: 7), GridPoint(column: 40, row: 7))
            let result = try pair.difference(over: RGB(appearance.colors.surface))
            #expect(pair.clear.lastFrame.drewOnCPU == (path == .cpu))
            #expect(result.clearPixels > 1000, "the ground stays clear")
            #expect(result.maximum <= 2, "\(scale)x: \(result.differing) pixels differ by up to \(result.maximum)")
        }
    }

    @Test(arguments: [true, false])
    func anInactiveCursorAndAFaintRowMatchToo(_ active: Bool) throws {
        let pair = try GroundPair(.day, columns: 30, rows: 4, scale: 2, cpuRowLimit: DrawingPath.cpu.rowLimit)
        pair.clear.isActive = active
        pair.solid.isActive = active
        pair.write("\(esc)[2mfaint text and \(esc)[22m\(esc)[4munderline\(esc)[0m\r\n\u{1F642} box \u{2500}\u{2502}\(esc)[2;3H")
        let result = try pair.difference(over: RGB(Appearance.day.colors.surface))
        #expect(result.maximum <= 2, "\(result.differing) pixels differ by up to \(result.maximum)")
    }

    @Test(arguments: Appearance.allCases)
    func smallRedrawsClearTheBandsTheyRedraw(_ appearance: Appearance) throws {
        let pair = try GroundPair(appearance, columns: 40, rows: 12, scale: 2, cpuRowLimit: 8)
        pair.write(scene)
        _ = try pair.render()
        let steps = [
            "\(esc)[3;5H\(esc)[K", "\(esc)[5;1H\(esc)[2K", "\(esc)[6;1Hshort", "\(esc)[1;1H\(esc)[44mA\(esc)[0m",
            "\(esc)[8;3H\u{273B}", "\(esc)[8;3H ", "\(esc)[9;1H\(esc)[2K\(esc)[2 q",
        ]
        var smallFrames = 0
        for (index, step) in steps.enumerated() {
            pair.write(step)
            let result = try pair.difference(over: RGB(appearance.colors.surface))
            if pair.clear.lastFrame.drewOnCPU, pair.clear.lastFrame.rowsDrawn < 12 { smallFrames += 1 }
            #expect(result.maximum <= 2, "step \(index): \(result.differing) pixels differ by up to \(result.maximum)")
        }
        #expect(smallFrames >= steps.count - 1, "the steps redraw a few bands on the CPU")
    }

    /// A clear pixel and an opaque black one once shared a key in the CPU path's blend tables.
    @Test(arguments: ["\(esc)[48;2;0;0;0mAB\(esc)[0mAB", "AB\(esc)[48;2;0;0;0mAB\(esc)[0m"])
    func clearAndOpaqueBlackKeepBlendTablesOfTheirOwn(_ text: String) throws {
        let pair = try GroundPair(.graphite, columns: 10, rows: 2, scale: 2, cpuRowLimit: DrawingPath.cpu.rowLimit)
        pair.write(text + "\(esc)[?25l")
        let result = try pair.difference(over: RGB(Appearance.graphite.colors.surface))
        #expect(pair.clear.lastFrame.drewOnCPU)
        #expect(result.maximum <= 2, "\(result.differing) pixels differ by up to \(result.maximum)")
    }

    @Test(arguments: DrawingPath.allCases)
    func aBackgroundTheProgramSetsDrawsOpaque(_ path: DrawingPath) throws {
        let pair = try GroundPair(.graphite, columns: 10, rows: 2, scale: 2, cpuRowLimit: path.rowLimit)
        pair.write("\(esc)]11;rgb:20/40/60\(esc)\\x\(esc)[?25l")
        let (clear, _) = try pair.render()
        #expect(clear[1, 1] == RGBA(red: 0x20, green: 0x40, blue: 0x60, alpha: 255))
        #expect(pair.clear.layer.isOpaque)
        #expect(pair.clear.layer.backgroundColor == RGB(red: 0x20, green: 0x40, blue: 0x60).layerColor)
        pair.write("\(esc)]111\(esc)\\")
        let (again, _) = try pair.render()
        #expect(again[1, 1].alpha == 0, "resetting the color clears the ground again")
        #expect(!pair.clear.layer.isOpaque)
        #expect(pair.clear.layer.backgroundColor == nil)
    }

    @Test func theLayerIsClearOnlyWithAClearTheme() throws {
        let pair = try GroundPair(.day, columns: 4, rows: 1, scale: 2, cpuRowLimit: 8)
        #expect(!pair.clear.layer.isOpaque)
        #expect(pair.clear.layer.backgroundColor == nil)
        #expect(pair.solid.layer.isOpaque)
        #expect(pair.solid.layer.backgroundColor == RGB(Appearance.day.colors.surface).layerColor)
    }

    @Test func aNewAppearanceRecolorsTheGroundThePaletteAndTheText() throws {
        let renderer = try Renderer()
        let metrics = try CellMetrics(pointSize: 13, scale: 2)
        let leaf = try LeafRenderer(
            renderer: renderer, pointSize: 13, scale: 2, width: 6 * metrics.width, height: metrics.height, theme: .pli)
        let terminal = try Terminal(columns: 6, rows: 1, scrollbackLimitBytes: 0)
        try leaf.attach(terminal)
        terminal.write("\(esc)[31m\u{2588}\(esc)[0m\u{2588}\(esc)[?25l")
        let center = (x: metrics.width / 2, y: metrics.height / 2)
        for appearance in Appearance.allCases {
            try leaf.setTheme(RenderTheme(appearance))
            #expect(try leaf.renderSettled() == .presented)
            let pixels = try ClearPixels(try #require(try leaf.capture()))
            let red = appearance.terminal.ansi[1], text = appearance.colors.text
            #expect(pixels[center.x, center.y] == RGBA(red: Int(red.red), green: Int(red.green), blue: Int(red.blue), alpha: 255))
            #expect(pixels[metrics.width + center.x, center.y] == RGBA(red: Int(text.red), green: Int(text.green), blue: Int(text.blue), alpha: 255))
            #expect(pixels[3 * metrics.width + center.x, center.y].alpha == 0)
            #expect(!leaf.layer.isOpaque)
        }
        try leaf.setTheme(.pli)
        _ = try leaf.renderSettled()
        let pixels = try ClearPixels(try #require(try leaf.capture()))
        #expect(pixels[3 * metrics.width + center.x, center.y] == RGBA(red: 0x11, green: 0x11, blue: 0x11, alpha: 255))
        #expect(leaf.layer.isOpaque)
    }
}
