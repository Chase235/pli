import PliRender
import PliTerminal
import Testing

private let hideCursor = "\u{1b}[?25l"

@Suite struct TextPixelTests {
    @Test(arguments: [1.0, 2.0])
    func anEmptyLeafIsTheDefaultBackground(scale: Double) throws {
        let f = try Fixture(scale: scale)
        let p = try f.draw(hideCursor)
        #expect(p.all(in: (0, 0, p.width, p.height)) { $0 == pliBackground })
    }

    @Test(arguments: [1.0, 2.0])
    func inkStaysInsideItsCell(scale: Double) throws {
        let f = try Fixture(columns: 20, rows: 6, scale: scale)
        let sample = Array("W%M|g_({@jQy$&8Hpq")
        var text = hideCursor
        for row in [0, 2, 4] {
            text += "\u{1b}[\(row + 1);1H"
            for index in 0..<10 {
                text += index.isMultiple(of: 2) ? String(sample[(index + row * 3) % sample.count]) : " "
            }
        }
        let p = try f.draw(text, name: "ink-\(Int(scale))x")
        for row in 0..<6 {
            for column in 0..<20 {
                let inked = row.isMultiple(of: 2) && column < 10 && column.isMultiple(of: 2)
                if inked { continue }
                #expect(p.all(in: f.cell(column, row)) { $0 == pliBackground }, "ink in empty cell \(column),\(row)")
            }
        }
        #expect(p.all(in: (0, 0, p.width, f.padding)) { $0 == pliBackground }, "ink above the grid")
        #expect(p.all(in: (0, 0, f.padding, p.height)) { $0 == pliBackground }, "ink left of the grid")
        var inkedCells = 0
        for column in stride(from: 0, to: 10, by: 2) where p.count(in: f.cell(column, 0), { $0 != pliBackground }) > 0 {
            inkedCells += 1
        }
        #expect(inkedCells == 5)
    }

    @Test func fullCoverageStemsUseTheExactForeground() throws {
        let f = try Fixture(scale: 2)
        let p = try f.draw(hideCursor + "HHHH", name: "stems")
        #expect(p.count(in: f.cell(0, 0, span: 4)) { $0 == pliForeground } > 20)
        #expect(p.all(in: f.cell(0, 0, span: 4)) { $0.isGray })
    }

    @Test(arguments: [1.0, 2.0])
    func backgroundsFillTheirCellsExactly(scale: Double) throws {
        let f = try Fixture(scale: scale)
        let p = try f.draw(hideCursor + "a\u{1b}[48;2;10;200;30mbc\u{1b}[0md", name: "bg-\(Int(scale))x")
        let green = RGB(red: 10, green: 200, blue: 30)
        let filled = f.cell(1, 0, span: 2)
        #expect(p.count(in: filled) { $0 == green } > filled.width * filled.height / 2)
        for (x, y) in [(filled.x, filled.y), (filled.x + filled.width - 1, filled.y + filled.height - 1),
                       (filled.x, filled.y + filled.height - 1), (filled.x + filled.width - 1, filled.y)] {
            #expect(p[x, y] == green, "corner \(x),\(y)")
        }
        #expect(p[filled.x - 1, filled.y + 1] != green)
        #expect(p[filled.x + filled.width, filled.y + 1] != green)
        #expect(p[filled.x + 1, filled.y - 1] == pliBackground)
        #expect(p[filled.x + 1, filled.y + filled.height] == pliBackground)
    }

    @Test func erasedCellsKeepTheirBackground() throws {
        let f = try Fixture(scale: 1)
        let p = try f.draw(hideCursor + "\u{1b}[2;1H\u{1b}[48;2;200;0;0m\u{1b}[K\u{1b}[0m")
        let red = RGB(red: 200, green: 0, blue: 0)
        #expect(p.all(in: f.cell(0, 1, span: 20)) { $0 == red })
        #expect(p.all(in: f.cell(0, 0, span: 20)) { $0 == pliBackground })
    }

    @Test func selectionFillsWithTheSelectionColorAndKeepsTheText() throws {
        let f = try Fixture(scale: 2)
        f.terminal.write(hideCursor + "select me")
        try f.terminal.select(from: GridPoint(column: 0, row: 0), to: GridPoint(column: 5, row: 0))
        let p = try f.draw(name: "selection")
        let selection = RGB(hex: 0x3A3A3A)
        let selected = f.cell(0, 0, span: 6)
        #expect(p.count(in: selected) { $0 == selection } > selected.width * selected.height / 2)
        #expect(p.count(in: selected) { $0 == pliForeground } > 0)
        #expect(p.all(in: f.cell(7, 0, span: 2)) { $0 != selection })
    }

    @Test func inverseSwapsForegroundAndBackground() throws {
        let f = try Fixture(scale: 2)
        let p = try f.draw(hideCursor + "\u{1b}[7m \u{1b}[0m")
        #expect(p.all(in: f.cell(0, 0)) { $0 == pliForeground })
        #expect(p.all(in: f.cell(1, 0)) { $0 == pliBackground })
    }

    @Test func faintTextIsDimmerThanNormalText() throws {
        let f = try Fixture(scale: 2)
        let p = try f.draw(hideCursor + "H\u{1b}[2mH\u{1b}[0m")
        let normal = (0..<f.cell(0, 0).width).map { p[f.cell(0, 0).x + $0, f.cell(0, 0).y + 15].red }.max() ?? 0
        let faint = (0..<f.cell(1, 0).width).map { p[f.cell(1, 0).x + $0, f.cell(1, 0).y + 15].red }.max() ?? 0
        #expect(normal == pliForeground.red)
        #expect(faint > pliBackground.red && faint < normal - 50)
    }

    @Test func invisibleTextDrawsNothing() throws {
        let f = try Fixture(scale: 2)
        let p = try f.draw(hideCursor + "\u{1b}[8mHIDDEN\u{1b}[0m")
        #expect(p.all(in: f.cell(0, 0, span: 6)) { $0 == pliBackground })
    }

    @Test func boldAndItalicUseTheirOwnFaces() throws {
        let f = try Fixture(scale: 2)
        let p = try f.draw(hideCursor + "l\u{1b}[1ml\u{1b}[0m\u{1b}[3ml\u{1b}[0m", name: "faces")
        let ink = (0..<3).map { p.count(in: f.cell($0, 0)) { $0 != pliBackground } }
        #expect(ink[1] > ink[0])
        #expect(ink[2] > 0)
        let regular = f.cell(0, 0), italic = f.cell(2, 0)
        var differing = 0
        for y in 0..<regular.height {
            for x in 0..<regular.width where p[regular.x + x, regular.y + y] != p[italic.x + x, italic.y + y] {
                differing += 1
            }
        }
        #expect(differing > 20)
    }
}
