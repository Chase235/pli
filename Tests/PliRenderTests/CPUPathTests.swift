import CoreGraphics
import IOSurface
import Metal
@testable import PliRender
import PliTerminal
import Testing

private let esc = "\u{1b}"

/// Every kind of instance the renderer draws: faces, colors, decorations, sprites, fallback,
/// emoji, wide and combining cells, and a selection. Decorations cross glyph ink, so two partly
/// covered instances can land on one pixel.
let scene: String = {
    var s = "\(esc)[H"
    s += "The quick brown fox 0123 !@#$%^&*()_+{}|<>?~`\r\n"
    s += "\(esc)[1mbold \(esc)[0m\(esc)[3mitalic \(esc)[1mboth\(esc)[0m \(esc)[2mfaint\(esc)[0m \(esc)[7minverse\(esc)[0m "
    s += "\(esc)[8mhidden\(esc)[0m \(esc)[9mstruck\(esc)[0m \(esc)[53mover\(esc)[0m\r\n"
    s += "\(esc)[4munder\(esc)[0m \(esc)[4:2mdouble\(esc)[0m \(esc)[4:3mcurly\(esc)[0m \(esc)[4:4mdotted\(esc)[0m "
    s += "\(esc)[4:5mdashed\(esc)[0m \(esc)[4;58;2;250;40;40mred line\(esc)[0m\r\n"
    s += "\(esc)[31mred\(esc)[92mgreen\(esc)[38;5;208morange\(esc)[38;2;12;200;250mtrue\(esc)[0m "
    s += "\(esc)[41m bg \(esc)[48;5;27m 256 \(esc)[48;2;250;200;20;38;2;20;20;20m true \(esc)[0m "
    s += "\(esc)[2;38;2;250;250;0mfaint yellow\(esc)[0m\r\n"
    s += "\u{2500}\u{2502}\u{250C}\u{2510}\u{2514}\u{2518}\u{251C}\u{2524}\u{252C}\u{2534}\u{253C}\u{256D}\u{256E}\u{256F}\u{2570}"
    s += " \u{2588}\u{2593}\u{2592}\u{2591}\u{2580}\u{2584} \u{E0B0}\u{E0B2} \u{2550}\u{2551}\u{2554}\u{2557}\r\n"
    s += "\u{1F642} \u{2733}\u{FE0F} \u{231A} \u{6C34}\u{4E13} \u{273B}\u{2736}\u{2733}\u{2722}\u{00B7}\u{23FA}\u{25CF}\u{2726} "
    s += "\u{280B}\u{2819}\u{2839} \u{2764}\u{FE0F}\u{2764} \u{AC00}\r\n"
    s += "e\u{0301} a\u{0308}\u{0323} \(esc)[2m\u{1F642}\(esc)[0m \(esc)[1m\u{2733}\u{6C34}\(esc)[0m \(esc)[44m\u{1F642}\u{6C34}\(esc)[0m\r\n"
    s += "select across this row and wrap \u{6C34}\u{6C34} here\r\n"
    s += "\(esc)[44mblue row with a cursor in it\(esc)[0m"
    return s
}()

/// Each path rounds every blend to 8 bits, the GPU from half precision, so the two differ by at
/// most one step for each partly covered instance that lands on a pixel.
func parityBound(layers: Int) -> Int { layers }

func maxDifference(_ a: Pixels, _ b: Pixels) -> (maximum: Int, differing: Int) {
    var maximum = 0, differing = 0
    for y in 0..<a.height {
        for x in 0..<a.width {
            let d = a[x, y].distance(to: b[x, y])
            if d > 0 { differing += 1 }
            maximum = max(maximum, d)
        }
    }
    return (maximum, differing)
}

/// Two leaves on one renderer, each with its own terminal fed the same bytes, one drawing every
/// frame on the GPU and one with the default limit or every frame on the CPU.
struct LeafPair {
    let gpu: Fixture
    let other: Fixture

    init(columns: Int = 60, rows: Int = 9, scale: Double, cpuRowLimit: Int = .max) throws {
        let renderer = try Renderer()
        gpu = try Fixture(columns: columns, rows: rows, scale: scale, renderer: renderer)
        other = try Fixture(columns: columns, rows: rows, scale: scale, renderer: renderer)
        gpu.leaf.cpuRowLimit = 0
        other.leaf.cpuRowLimit = cpuRowLimit
        if cpuRowLimit == .max { other.leaf.cpuWorkLimit = .max }
    }

    func write(_ text: String) {
        gpu.terminal.write(text)
        other.terminal.write(text)
    }

    func select(_ from: GridPoint, _ to: GridPoint) throws {
        try gpu.terminal.select(from: from, to: to)
        try other.terminal.select(from: from, to: to)
    }

    @discardableResult
    func render() throws -> (gpu: Pixels, other: Pixels) {
        _ = try gpu.leaf.renderSettled()
        _ = try other.leaf.renderSettled()
        return (try gpu.pixels(), try other.pixels())
    }
}

@Suite struct CPUPathTests {
    enum Cursor: String, CaseIterable {
        case block, bar, underline, hollow
    }

    @Test(arguments: [1.0, 2.0], Cursor.allCases)
    func bothPathsDrawTheSamePixels(scale: Double, cursor: Cursor) throws {
        let pair = try LeafPair(scale: scale)
        let shape = ["block": 2, "bar": 6, "underline": 4, "hollow": 2][cursor.rawValue] ?? 2
        pair.write(scene + "\(esc)[\(shape) q\(esc)[9;12H")
        if cursor == .hollow {
            pair.gpu.leaf.isActive = false
            pair.other.leaf.isActive = false
        }
        try pair.select(GridPoint(column: 3, row: 7), GridPoint(column: 40, row: 7))
        let (gpu, cpu) = try pair.render()
        #expect(!pair.gpu.leaf.lastFrame.drewOnCPU)
        #expect(pair.other.leaf.lastFrame.drewOnCPU)
        #expect(pair.other.leaf.lastFrame.rowsDrawn == 9)
        if let image = try pair.gpu.leaf.capture() { savePNG(image, "paths-gpu-\(cursor.rawValue)-\(Int(scale))x") }
        if let image = try pair.other.leaf.capture() { savePNG(image, "paths-cpu-\(cursor.rawValue)-\(Int(scale))x") }
        let difference = maxDifference(gpu, cpu)
        #expect(difference.maximum <= parityBound(layers: 2), "\(difference.differing) pixels differ, by up to \(difference.maximum)")
        #expect(gpu.count(in: (0, 0, gpu.width, gpu.height)) { $0 != pliBackground } > gpu.width * gpu.height / 20)
    }

    @Test(arguments: [1.0, 2.0])
    func eachSurfaceRedrawsWhatItMissed(scale: Double) throws {
        let pair = try LeafPair(columns: 50, rows: 20, scale: scale, cpuRowLimit: 8)
        pair.write(scene)
        try pair.render()
        #expect(!pair.other.leaf.lastFrame.drewOnCPU, "a whole screen draws on the GPU")
        let steps = [
            "\(esc)[3;5Hx", "\(esc)[12;1H\(esc)[1mspinner \u{273B}", "\(esc)[12;9H\u{2736}", "\(esc)[12;9H\u{2733}",
            "\(esc)[1;1H\(esc)[44mA\(esc)[0m\(esc)[20;1Hlast row", "\(esc)[5;5H", "\(esc)[6;6H\(esc)[6 q", "\(esc)[2 q",
            "\(esc)[15;1H\(esc)[2K\u{1F642}\u{6C34}", "\(esc)[15;10H\(esc)[K",
        ]
        var cpuFrames = 0
        for (index, step) in steps.enumerated() {
            pair.write(step)
            let (gpu, other) = try pair.render()
            if pair.other.leaf.lastFrame.drewOnCPU { cpuFrames += 1 }
            let difference = maxDifference(gpu, other)
            #expect(difference.maximum <= parityBound(layers: 2), "step \(index): \(difference.differing) pixels differ by up to \(difference.maximum)")
        }
        #expect(cpuFrames >= steps.count - 1)
    }

    @Test func aDamagedRowRedrawsTheWholeWidthOfItsBand() throws {
        let pair = try LeafPair(columns: 12, rows: 12, scale: 1, cpuRowLimit: 8)
        // An italic glyph at the last column inks the padding, which a band redraw must clear.
        pair.write("\(esc)[?25l\(esc)[3;12H\(esc)[3mW\(esc)[0m")
        try pair.render()
        pair.write("\(esc)[3;12H ")
        try pair.render()
        pair.write("\(esc)[3;12H ")
        let (gpu, other) = try pair.render()
        #expect(maxDifference(gpu, other).maximum <= parityBound(layers: 1))
    }

    /// At 1x a dotted underline and a glyph each cover some pixels partly, so two blends land
    /// on one pixel and each path rounds both.
    @Test(arguments: [1.0, 2.0])
    func stackedCoverageStaysWithinOneStepPerLayer(scale: Double) throws {
        var worst = (difference: 0, scene: "")
        for fg in [(18, 22, 58), (55, 121, 185), (37, 118, 160), (17, 17, 17), (200, 40, 40)] {
            for bg in ["41", "44", "48;2;221;206;202", "49"] {
                for decoration in ["4:4", "4", "4:3", "9"] {
                    let scene = "\(esc)[\(decoration);\(bg);38;2;\(fg.0);\(fg.1);\(fg.2)m@gyQ&\u{0915}\u{4E13}j_p"
                    let pair = try LeafPair(columns: 12, rows: 1, scale: scale)
                    pair.write("\(esc)[?25l" + scene)
                    let (gpu, cpu) = try pair.render()
                    let difference = maxDifference(gpu, cpu).maximum
                    if difference > worst.difference { worst = (difference, scene) }
                }
            }
        }
        #expect(worst.difference <= parityBound(layers: 2), "the paths differ by \(worst.difference) for \(worst.scene.debugDescription)")
    }

    @Test func aBigDamageDrawsOnTheGPU() throws {
        let f = try Fixture(columns: 30, rows: 12, scale: 2)
        f.terminal.write("\(esc)[?25l")
        _ = try f.leaf.renderSettled()
        f.terminal.write("\(esc)[1;1H0")
        _ = try f.leaf.renderSettled()
        #expect(!f.leaf.lastFrame.drewOnCPU, "the second surface starts empty and draws whole")
        // Each surface also redraws the rows the other drew last: 1, then 1 and 8, then 8 and 9.
        for count in [1, 8, 9] {
            for row in 0..<count { f.terminal.write("\(esc)[\(row + 1);1H\(count)") }
            _ = try f.leaf.renderSettled()
            #expect(f.leaf.lastFrame.drewOnCPU == (count <= 8), "\(count) rows")
        }
    }

    /// A frame with no rows to draw, such as a focus change with the cursor hidden, still goes
    /// to the GPU when the limit is 0.
    @Test func aLimitOfZeroDrawsEveryFrameOnTheGPU() throws {
        let f = try Fixture(columns: 20, rows: 6)
        f.leaf.cpuRowLimit = 0
        f.terminal.write("\(esc)[?25lhello")
        _ = try f.leaf.renderSettled()
        for _ in 0..<4 {
            f.leaf.isActive.toggle()
            #expect(try f.leaf.renderSettled() == .presented)
            #expect(!f.leaf.lastFrame.drewOnCPU)
            #expect(f.leaf.lastFrame.rowsDrawn == 6)
            #expect(f.leaf.presentedCommandBuffer != nil)
        }
    }

    @Test func aCPUFrameNeverTouchesTheGPU() throws {
        let f = try Fixture(columns: 30, rows: 6, scale: 2)
        f.terminal.write("\(esc)[?25lone")
        _ = try f.leaf.renderSettled()
        f.terminal.write("two")
        #expect(try f.leaf.renderSettled() == .presented)
        #expect(f.leaf.lastFrame.drewOnCPU)
        #expect(f.leaf.presentedCommandBuffer == nil)
    }
}

/// Rows cost the CPU path by their pixels and colors, not only by their count.
@Suite struct CPUWorkTests {
    @Test(arguments: HeavyRows.allCases)
    func eightRowsDrawWhereTheirWorkSendsThem(rows content: HeavyRows) throws {
        let f = try laptopLeaf()
        for index in 0..<3 {
            for row in 0..<8 { f.terminal.write("\(esc)[\(30 + row);1H" + content.line(frame: index, row: row)) }
            _ = try f.leaf.renderSettled()
        }
        #expect(f.leaf.lastFrame.drewOnCPU == (content == .diff), "\(content)")
    }

    @Test func eightRowsCyclingSeventeenColorsStayOnTheCPU() throws {
        let f = try laptopLeaf()
        for index in 0..<3 {
            for row in 0..<8 {
                var text = "\(esc)[\(30 + row);1H"
                for column in 0..<laptopGrid.columns {
                    let c = (column + row) % 17
                    text += "\(esc)[38;2;\(100 + c * 9);\(200 - c * 5);\(50 + c * 3)m" + (index % 2 == 0 ? "a" : "b")
                }
                f.terminal.write(text + "\(esc)[0m")
            }
            _ = try f.leaf.renderSettled()
        }
        #expect(f.leaf.lastFrame.drewOnCPU)
    }

    /// Claude Code's spinner shimmers its words with a new color in every cell.
    @Test func aShimmeringSpinnerRowStaysOnTheCPU() throws {
        let f = try laptopLeaf()
        for index in 0..<3 {
            var text = "\(esc)[40;1H\(esc)[38;2;215;119;87m\u{273B}\(esc)[0m "
            for (offset, character) in "Thinking\u{2026} (esc to interrupt)".enumerated() {
                let t = (offset * 9 + index * 13) % 120
                text += "\(esc)[38;2;\(135 + t);\(80 + t / 2);\(60 + t / 3)m" + String(character)
            }
            f.terminal.write(text + "\(esc)[0m")
            _ = try f.leaf.renderSettled()
        }
        #expect(f.leaf.lastFrame.drewOnCPU)
        #expect(f.leaf.lastFrame.rowsDrawn == 1)
    }
}

@Suite struct BlendTableTests {
    /// Sixteen tables replaced in turn made every glyph of a seventeenth color rebuild one.
    @Test func seventeenColorsKeepTheirTables() {
        let tables = BlendTables()
        func lookUp(_ index: Int) -> UnsafePointer<UInt32> {
            UnsafePointer(tables.table(
                r: UInt32(100 + index * 9), g: UInt32(200 - index * 5), b: UInt32(50 + index * 3), a: 255,
                over: 0xFF11_1111))
        }
        let first = (0..<17).map(lookUp)
        #expect((0..<17).map(lookUp) == first)
    }

    /// A new color in every cell, over the field and over backgrounds of its own.
    @Test(arguments: [1.0, 2.0])
    func aNewColorInEveryCellDrawsLikeTheGPU(scale: Double) throws {
        let pair = try LeafPair(columns: 64, rows: 3, scale: scale)
        var text = "\(esc)[?25l"
        for row in 0..<3 {
            text += "\(esc)[\(row + 1);1H"
            for column in 0..<64 {
                let t = (column * 4 + row * 7) % 256
                text += "\(esc)[38;2;\(t);\(255 - t);\((t * 7) % 256)m"
                if row == 1 { text += "\(esc)[48;2;\(t / 2);\(40 + t / 4);\(90 - t / 3)m" }
                text += column % 2 == 0 ? "W" : "g"
            }
            text += "\(esc)[0m"
        }
        pair.write(text)
        let (gpu, cpu) = try pair.render()
        #expect(pair.other.leaf.lastFrame.drewOnCPU)
        #expect(maxDifference(gpu, cpu).maximum <= parityBound(layers: 1))
    }

    @Test func aNewTableStartsEmptyAndKeepsWhatIsFilledIn() {
        let tables = BlendTables()
        let table = tables.table(r: 0xD9, g: 0x40, b: 0x20, a: 128, over: 0xFF11_1111)
        #expect((0..<256).allSatisfy { table[$0] == 0 })
        table[7] = 0xFF12_3456
        #expect(tables.table(r: 0xD9, g: 0x40, b: 0x20, a: 128, over: 0xFF22_2222) != table)
        #expect(tables.table(r: 0xD9, g: 0x40, b: 0x20, a: 128, over: 0xFF11_1111) == table)
        #expect(table[7] == 0xFF12_3456)
    }

    /// A key carries the destination's opaque alpha, so white on white is never an empty slot.
    @Test func whiteOnWhiteHasATableOfItsOwn() {
        let tables = BlendTables()
        let white = tables.table(r: 255, g: 255, b: 255, a: 255, over: 0xFFFF_FFFF)
        let clear = tables.table(r: 0, g: 0, b: 0, a: 0, over: 0)
        #expect(white != clear)
        #expect(tables.table(r: 255, g: 255, b: 255, a: 255, over: 0xFFFF_FFFF) == white)
    }

    @Test func aReplacedTableComesBackEmpty() {
        let tables = BlendTables()
        for _ in 0..<3 {
            for index in 0..<200 {
                let table = tables.table(r: UInt32(index & 0xFF), g: UInt32(index >> 8), b: 7, a: 255, over: 0xFF11_1111)
                let marker = 0xFF00_0000 | UInt32(index)
                #expect(table[0] == 0 || table[0] == marker)
                table[0] = marker
            }
        }
    }
}
