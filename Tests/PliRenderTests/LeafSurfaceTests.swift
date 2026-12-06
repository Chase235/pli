import CoreGraphics
import IOSurface
import PliRender
import PliTerminal
import QuartzCore
import Testing

// This file imports PliRender and PliTerminal together and names RGB and Terminal without a
// module prefix, as PliUI will. It compiles only while PliTerminal alone declares them.
@Suite struct LeafSurfaceTests {
    private let field: RGB = RGB(red: 0x11, green: 0x11, blue: 0x11)

    private func leaf(columns: Int = 10, rows: Int = 3, scale: Double = 2) throws -> LeafRenderer {
        let metrics = try CellMetrics(pointSize: 13, scale: scale)
        return try LeafRenderer(
            renderer: try Renderer(), pointSize: 13, scale: scale,
            width: columns * metrics.width, height: rows * metrics.height)
    }

    private func inked(_ image: CGImage) throws -> Int {
        let pixels = try Pixels(image)
        return pixels.count(in: (0, 0, pixels.width, pixels.height)) { $0 != pliBackground }
    }

    @Test func anAttachedTerminalDrawsOntoTheLayer() throws {
        let leaf = try leaf()
        let terminal = try Terminal(columns: 10, rows: 3, scrollbackLimitBytes: 0)
        try leaf.attach(terminal)
        terminal.write("\u{1b}[?25lhello")
        #expect(try leaf.renderSettled() == .presented)
        let surface = try #require(leaf.presentedSurface)
        #expect((leaf.layer.contents as AnyObject?) === surface)
        #expect(leaf.terminal === terminal)
        #expect(try leaf.renderSettled() == .unchanged)
        terminal.write("!")
        #expect(try leaf.renderSettled() == .presented)
        #expect(try inked(try #require(try leaf.capture())) > 0)
    }

    @Test func theProtocolCoversTheSeam() throws {
        let concrete = try leaf()
        let surface: any LeafSurface = concrete
        let terminal = try Terminal(columns: 10, rows: 3, scrollbackLimitBytes: 0)
        try surface.attach(terminal)
        #expect(try surface.capture() == nil)
        terminal.write("\u{1b}[?25lab")
        _ = try concrete.renderSettled()
        let first = try #require(try surface.capture())
        surface.freeze()
        terminal.write("\u{1b}[2J")
        #expect(try concrete.renderSettled() == .frozen)
        #expect(try inked(try #require(try surface.capture())) == (try inked(first)))
        surface.thaw()
        #expect(try concrete.renderSettled() == .presented)
        #expect(try inked(try #require(try surface.capture())) == 0)
        try surface.setSize(points: CGSize(width: 40, height: 20), scale: 2)
        #expect(concrete.width == 80 && concrete.height == 40)
        #expect(surface.layer.contentsScale == 2)
    }

    @Test func nothingDrawsWithoutATerminal() throws {
        let leaf = try leaf()
        #expect(try leaf.renderSettled() == .unchanged)
        #expect(leaf.presentedSurface == nil)
        #expect(leaf.layer.contents == nil)
        #expect(try leaf.capture() == nil)
    }

    @Test func detachingKeepsTheLastFrameAndStopsDrawing() throws {
        let leaf = try leaf()
        let terminal = try Terminal(columns: 10, rows: 3, scrollbackLimitBytes: 0)
        try leaf.attach(terminal)
        terminal.write("\u{1b}[?25lab")
        _ = try leaf.renderSettled()
        let shown = try #require(leaf.presentedSurface)
        leaf.detach()
        terminal.write("cd")
        #expect(try leaf.renderSettled() == .unchanged)
        #expect(leaf.terminal == nil)
        #expect((leaf.layer.contents as AnyObject?) === shown)
    }

    @Test func theLayerShowsSnapshotsAtOneToOneFromTheTopLeft() throws {
        let leaf = try leaf(scale: 2)
        #expect(leaf.layer.contentsGravity == .topLeft)
        #expect(leaf.layer.magnificationFilter == .nearest)
        #expect(leaf.layer.minificationFilter == .nearest)
        #expect(leaf.layer.masksToBounds)
        #expect(leaf.layer.isOpaque)
        #expect(leaf.layer.contentsScale == 2)
    }

    @Test func theThemeIsMadeOfPliTerminalColors() throws {
        #expect(RenderTheme.pli.background == field)
        #expect(RenderTheme.pli.foreground == RGB(red: 0xD9, green: 0xD9, blue: 0xD9))
        #expect(RenderTheme.pli.selection == RGB(red: 0x3A, green: 0x3A, blue: 0x3A))
    }

    @Test func aNewThemeRedrawsWithItsColors() throws {
        let leaf = try leaf()
        let terminal = try Terminal(columns: 10, rows: 3, scrollbackLimitBytes: 0)
        try leaf.attach(terminal)
        terminal.write("\u{1b}[?25l")
        _ = try leaf.renderSettled()
        let blue = RGB(red: 0, green: 0, blue: 200)
        try leaf.setTheme(RenderTheme(background: blue, foreground: field, selection: field))
        #expect(try leaf.renderSettled() == .presented)
        let pixels = try Pixels(try #require(try leaf.capture()))
        #expect(pixels.all(in: (0, 0, pixels.width, pixels.height)) { $0 == blue })
    }

    @Test func pointSizesAreChecked() throws {
        let leaf = try leaf()
        let sizes = [
            CGSize(width: 0, height: 10), CGSize(width: CGFloat.nan, height: 10), CGSize(width: 10, height: CGFloat.infinity),
            CGSize(width: 1e12, height: 10), CGSize(width: -5, height: 10),
        ]
        for size in sizes {
            #expect(throws: RenderError.self) { try leaf.setSize(points: size, scale: 2) }
        }
        #expect(throws: RenderError.self) { try leaf.setSize(points: CGSize(width: 40, height: 20), scale: CGFloat.nan) }
        #expect(throws: RenderError.self) { try leaf.setSize(points: CGSize(width: 40, height: 20), scale: 0) }
        #expect(leaf.width == 10 * leaf.metrics.width)
    }

    @Test func aScaleChangeRedrawsAtTheNewPixelSize() throws {
        let leaf = try leaf(scale: 2)
        let terminal = try Terminal(columns: 10, rows: 3, scrollbackLimitBytes: 0)
        try leaf.attach(terminal)
        _ = try leaf.renderSettled()
        try leaf.setSize(points: CGSize(width: 80, height: 45), scale: 1)
        #expect(leaf.metrics.scale == 1)
        #expect(leaf.width == 80 && leaf.height == 45)
        #expect(try leaf.renderSettled() == .presented)
        let surface = try #require(leaf.presentedSurface)
        #expect(IOSurfaceGetWidth(surface) == 80 && IOSurfaceGetHeight(surface) == 45)
    }
}
