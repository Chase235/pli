import CoreText
@testable import PliRender
import PliTerminal
import Testing

private let hideCursor = "\u{1b}[?25l"

/// SGR 1 draws SF Mono Bold, never the Semibold the bold trait returns, and SGR 3 draws its
/// italic. Every style keeps the regular face's cell.
@Suite struct StyleFaceTests {
    @Test(arguments: [1.0, 2.0])
    func eachStyleIsSFMonosOwnFaceAtTheCellAdvance(scale: Double) throws {
        let renderer = try Renderer()
        let set = try renderer.fontSet(pointSize: 13, scale: scale)
        let names = (0..<FontSet.styles).map { set.face(codepoint: 0x41, style: $0, presentation: .text)?.name }
        #expect(names == [
            ".AppleSystemUIFontMonospaced-Regular", ".AppleSystemUIFontMonospaced-Bold",
            ".AppleSystemUIFontMonospaced-RegularItalic", ".AppleSystemUIFontMonospaced-BoldItalic",
        ])
        for style in 0..<FontSet.styles {
            let advance = FaceMetrics.widestAsciiAdvance(set.primaryFont(style: style))
            #expect(Int(advance.rounded()) == set.metrics.width, "style \(style) advance \(advance)")
        }
    }

    @Test(arguments: [1.0, 2.0])
    func boldInkIsHeavierAndStaysInsideItsCell(scale: Double) throws {
        let sample = Array("W%M@gQy&8Hm#")
        let f = try Fixture(columns: 2 * sample.count, rows: 5, scale: scale)
        var text = hideCursor
        for (row, sgr) in [(1, "\u{1b}[0m"), (3, "\u{1b}[1m")] {
            text += "\u{1b}[\(row + 1);1H" + sgr
            for character in sample { text += String(character) + " " }
        }
        let p = try f.draw(text + "\u{1b}[0m", name: "bold-\(Int(scale))x")
        func ink(_ column: Int, _ row: Int) -> Int {
            var total = 0
            let cell = f.cell(column, row)
            for y in cell.y..<(cell.y + cell.height) {
                for x in cell.x..<(cell.x + cell.width) { total += Int(p[x, y].red) - Int(pliBackground.red) }
            }
            return total
        }
        for (index, character) in sample.enumerated() {
            let column = 2 * index
            #expect(ink(column, 3) > ink(column, 1), "bold \(character) is not heavier")
            #expect(p.all(in: f.cell(column + 1, 3)) { $0 == pliBackground }, "bold \(character) spilled right")
            #expect(column == 0 || p.all(in: f.cell(column - 1, 3)) { $0 == pliBackground }, "bold \(character) spilled left")
        }
        #expect(p.all(in: f.cell(0, 2, span: 2 * sample.count)) { $0 == pliBackground }, "bold ink spilled up")
        #expect(p.all(in: f.cell(0, 4, span: 2 * sample.count)) { $0 == pliBackground }, "bold ink spilled down")
    }
}
