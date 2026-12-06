import GhosttyVt
import PliRender
import PliTerminal
import Testing

private let hideCursor = "\u{1b}[?25l"
private let fullBlock = "\u{2588}"

private func defaultPalette() -> [RGB] {
    var palette = [GhosttyColorRgb](repeating: GhosttyColorRgb(), count: 256)
    palette.withUnsafeMutableBufferPointer { ghostty_color_palette_default($0.baseAddress) }
    return palette.map { RGB(red: $0.r, green: $0.g, blue: $0.b) }
}

@Suite struct ColorTests {
    @Test func sixteenColorsComeFromThePalette() throws {
        let f = try Fixture(scale: 1)
        let palette = defaultPalette()
        let p = try f.draw(hideCursor + "\u{1b}[31m\(fullBlock)\u{1b}[92m\(fullBlock)\u{1b}[44m \u{1b}[0m")
        #expect(p.all(in: f.cell(0, 0)) { $0 == palette[1] })
        #expect(p.all(in: f.cell(1, 0)) { $0 == palette[10] })
        #expect(p.all(in: f.cell(2, 0)) { $0 == palette[4] })
    }

    @Test func twoHundredFiftySixColorsComeFromThePalette() throws {
        let f = try Fixture(scale: 1)
        let palette = defaultPalette()
        let p = try f.draw(hideCursor + "\u{1b}[38;5;196m\(fullBlock)\u{1b}[38;5;244m\(fullBlock)\u{1b}[48;5;27m \u{1b}[0m")
        #expect(p.all(in: f.cell(0, 0)) { $0 == palette[196] })
        #expect(p.all(in: f.cell(1, 0)) { $0 == palette[244] })
        #expect(p.all(in: f.cell(2, 0)) { $0 == palette[27] })
    }

    @Test func trueColorIsExact() throws {
        let f = try Fixture(scale: 2)
        let p = try f.draw(hideCursor + "\u{1b}[38;2;12;34;56m\(fullBlock)\u{1b}[48;2;250;128;3m \u{1b}[0m")
        #expect(p.all(in: f.cell(0, 0)) { $0 == RGB(red: 12, green: 34, blue: 56) })
        #expect(p.all(in: f.cell(1, 0)) { $0 == RGB(red: 250, green: 128, blue: 3) })
    }

    @Test func paletteChangesRedrawEveryCell() throws {
        let f = try Fixture(scale: 1)
        _ = try f.draw(hideCursor + "\u{1b}[31m\(fullBlock)\u{1b}[0m")
        let p = try f.draw("\u{1b}]4;1;rgb:00/ff/00\u{1b}\\")
        #expect(p.all(in: f.cell(0, 0)) { $0 == RGB(red: 0, green: 255, blue: 0) })
    }

    @Test func reverseVideoSwapsTheDefaultColorsOnly() throws {
        let f = try Fixture(scale: 1)
        let palette = defaultPalette()
        _ = try f.draw(hideCursor + "H\u{1b}[44m \u{1b}[0m\u{1b}[7m \u{1b}[0m")
        let p = try f.draw("\u{1b}[?5h", name: "reverse-video")
        #expect(f.leaf.lastFrame.fullRebuild)
        #expect(p.all(in: f.cell(10, 2)) { $0 == pliForeground })
        #expect(p.count(in: f.cell(0, 0)) { $0 == pliBackground } > 0)
        #expect(p.all(in: f.cell(1, 0)) { $0 == palette[4] })
        #expect(p.all(in: f.cell(2, 0)) { $0 == pliBackground })
        let back = try f.draw("\u{1b}[?5l")
        #expect(back.all(in: f.cell(10, 2)) { $0 == pliBackground })
        #expect(back.all(in: f.cell(2, 0)) { $0 == pliForeground })
    }

    @Test func reverseVideoKeepsAProgramsOwnColorsSwapped() throws {
        let f = try Fixture(scale: 1)
        let p = try f.draw(hideCursor + "\u{1b}]11;rgb:20/30/40\u{1b}\\\u{1b}[?5h")
        #expect(p.all(in: f.cell(5, 3)) { $0 == pliForeground })
        let back = try f.draw("\u{1b}[?5l")
        #expect(back.all(in: f.cell(5, 3)) { $0 == RGB(red: 0x20, green: 0x30, blue: 0x40) })
    }

    @Test func programBackgroundOverridesTheTheme() throws {
        let f = try Fixture(scale: 1)
        _ = try f.draw(hideCursor + "x")
        let p = try f.draw("\u{1b}]11;rgb:20/30/40\u{1b}\\")
        #expect(p[0, 0] == RGB(red: 0x20, green: 0x30, blue: 0x40))
        #expect(p.all(in: f.cell(5, 3)) { $0 == RGB(red: 0x20, green: 0x30, blue: 0x40) })
    }
}

@Suite struct CursorTests {
    @Test(arguments: [1.0, 2.0])
    func blockCursorFillsTheCell(scale: Double) throws {
        let f = try Fixture(scale: scale)
        let p = try f.draw("\u{1b}[2;3H", name: "cursor-block-\(Int(scale))x")
        #expect(p.all(in: f.cell(2, 1)) { $0 == pliForeground })
        #expect(p.all(in: f.cell(1, 1)) { $0 == pliBackground })
        #expect(p.all(in: f.cell(3, 1)) { $0 == pliBackground })
    }

    @Test func blockCursorShowsTheTextUnderItInTheBackgroundColor() throws {
        let f = try Fixture(scale: 2)
        let p = try f.draw("H\u{1b}[1;1H")
        let cell = f.cell(0, 0)
        #expect(p.count(in: cell) { $0 == pliForeground } > cell.width * cell.height / 2)
        #expect(p.count(in: cell) { $0 == pliBackground } > 10)
    }

    @Test(arguments: [1.0, 2.0])
    func barCursorIsAThinStripAtTheLeftEdge(scale: Double) throws {
        let f = try Fixture(scale: scale)
        let p = try f.draw("\u{1b}[6 q\u{1b}[2;3H", name: "cursor-bar-\(Int(scale))x")
        let cell = f.cell(2, 1), t = f.metrics.cursorThickness
        #expect(p.all(in: (cell.x, cell.y, t, cell.height)) { $0 == pliForeground })
        #expect(p.all(in: (cell.x + t, cell.y, cell.width - t, cell.height)) { $0 == pliBackground })
    }

    @Test(arguments: [1.0, 2.0])
    func underlineCursorSitsAtTheUnderline(scale: Double) throws {
        let f = try Fixture(scale: scale)
        let p = try f.draw("\u{1b}[4 q\u{1b}[2;3H", name: "cursor-underline-\(Int(scale))x")
        let cell = f.cell(2, 1), m = f.metrics
        let lit = (0..<cell.height).filter { y in (0..<cell.width).allSatisfy { p[cell.x + $0, cell.y + y] == pliForeground } }
        #expect(!lit.isEmpty)
        #expect(lit.allSatisfy { $0 > m.height / 2 })
        #expect(p.count(in: cell) { $0 == pliForeground } == lit.count * cell.width)
    }

    @Test(arguments: [1.0, 2.0])
    func inactiveLeavesDrawAHollowBlock(scale: Double) throws {
        let f = try Fixture(scale: scale)
        f.leaf.isActive = false
        let p = try f.draw("\u{1b}[2;3H", name: "cursor-hollow-\(Int(scale))x")
        let cell = f.cell(2, 1), t = f.metrics.cursorThickness
        #expect(p.all(in: (cell.x, cell.y, cell.width, t)) { $0 == pliForeground })
        #expect(p.all(in: (cell.x, cell.y + cell.height - t, cell.width, t)) { $0 == pliForeground })
        #expect(p.all(in: (cell.x, cell.y, t, cell.height)) { $0 == pliForeground })
        #expect(p.all(in: (cell.x + cell.width - t, cell.y, t, cell.height)) { $0 == pliForeground })
        #expect(p.all(in: (cell.x + t, cell.y + t, cell.width - 2 * t, cell.height - 2 * t)) { $0 == pliBackground })
    }

    @Test func hiddenCursorDrawsNothing() throws {
        let f = try Fixture(scale: 2)
        let p = try f.draw("\u{1b}[?25l\u{1b}[2;3H")
        #expect(p.all(in: (0, 0, p.width, p.height)) { $0 == pliBackground })
    }

    @Test func cursorOnAWideCharacterCoversBothCells() throws {
        let f = try Fixture(scale: 2)
        let p = try f.draw("\u{6C34}\u{1b}[1;1H")
        #expect(p.count(in: f.cell(0, 0, span: 2)) { $0 == pliForeground } > f.metrics.width * f.metrics.height)
        #expect(p[f.cell(1, 0).x + f.metrics.width - 1, f.cell(1, 0).y] == pliForeground)
    }

    @Test func cursorStyleChangesRedrawWithoutNewText() throws {
        let f = try Fixture(scale: 2)
        _ = try f.draw("\u{1b}[2;3H")
        let p = try f.draw("\u{1b}[6 q")
        #expect(f.leaf.lastFrame.drew)
        #expect(p[f.cell(2, 1).x + f.metrics.width - 1, f.cell(2, 1).y + 3] == pliBackground)
    }
}

@Suite struct WideAndEmojiTests {
    @Test(arguments: [1.0, 2.0])
    func wideCharactersSpanTwoCells(scale: Double) throws {
        let f = try Fixture(scale: scale)
        let p = try f.draw(hideCursor + "\u{6C34}x", name: "wide-\(Int(scale))x")
        #expect(p.count(in: f.cell(0, 0)) { $0 != pliBackground } > 0)
        #expect(p.count(in: f.cell(1, 0)) { $0 != pliBackground } > 0)
        #expect(p.count(in: f.cell(2, 0)) { $0 != pliBackground } > 0)
        #expect(p.all(in: f.cell(3, 0)) { $0 == pliBackground })
        #expect(p.all(in: f.cell(0, 1, span: 4)) { $0 == pliBackground })
    }

    @Test(arguments: [1.0, 2.0])
    func emojiDrawInColorInsideTheirCells(scale: Double) throws {
        let f = try Fixture(scale: scale)
        let p = try f.draw(hideCursor + "\u{1F600}", name: "emoji-\(Int(scale))x")
        let span = f.cell(0, 0, span: 2)
        #expect(p.count(in: span) { !$0.isGray } > span.width * span.height / 4)
        #expect(p.all(in: f.cell(2, 0, span: 3)) { $0 == pliBackground })
        #expect(p.all(in: f.cell(0, 1, span: 4)) { $0 == pliBackground })
        #expect(p.all(in: (0, 0, p.width, f.padding)) { $0 == pliBackground })
    }

    @Test func graphemeClustersDrawAsOneCell() throws {
        let f = try Fixture(scale: 2)
        let family = "\u{1F468}\u{200D}\u{1F469}\u{200D}\u{1F467}"
        let p = try f.draw(hideCursor + "\u{1b}[?2027he\u{301}x\(family)\u{1F1FA}\u{1F1F8}", name: "clusters")
        #expect(p.count(in: f.cell(0, 0)) { $0 != pliBackground } > 0)
        #expect(p.count(in: f.cell(1, 0)) { $0 != pliBackground } > 0)
        let familyCells = f.cell(2, 0, span: 2), flagCells = f.cell(4, 0, span: 2)
        #expect(p.count(in: familyCells) { !$0.isGray } > familyCells.width * familyCells.height / 4)
        #expect(p.count(in: flagCells) { !$0.isGray } > flagCells.width * flagCells.height / 4)
        #expect(p.all(in: f.cell(6, 0, span: 4)) { $0 == pliBackground })
    }

    @Test func missingGlyphsFallBackToAnotherFont() throws {
        let f = try Fixture(scale: 2)
        let p = try f.draw(hideCursor + "\u{0915}\u{05D0}\u{0E01}")
        for column in 0..<3 {
            #expect(p.count(in: f.cell(column, 0)) { $0 != pliBackground } > 0, "nothing drawn in cell \(column)")
        }
    }
}

@Suite struct DecorationTests {
    private func litRows(_ p: Pixels, _ cell: (x: Int, y: Int, width: Int, height: Int)) -> [Int] {
        (0..<cell.height).filter { y in (0..<cell.width).contains { p[cell.x + $0, cell.y + y] != pliBackground } }
    }

    @Test(arguments: [1.0, 2.0])
    func underlinesAndStrikethroughSitWhereTheMetricsSay(scale: Double) throws {
        let f = try Fixture(scale: scale)
        let p = try f.draw(hideCursor + "\u{1b}[4m   \u{1b}[0m \u{1b}[9m   \u{1b}[0m \u{1b}[53m   \u{1b}[0m", name: "decorations-\(Int(scale))x")
        let m = f.metrics
        let underline = f.cell(0, 0, span: 3), strike = f.cell(4, 0, span: 3), over = f.cell(8, 0, span: 3)
        #expect(litRows(p, underline) == Array(m.underlinePosition..<(m.underlinePosition + m.underlineThickness)))
        #expect(litRows(p, strike) == Array(m.strikethroughPosition..<(m.strikethroughPosition + m.strikethroughThickness)))
        #expect(litRows(p, over) == Array(0..<m.underlineThickness))
        for row in litRows(p, underline) {
            #expect((0..<underline.width).allSatisfy { p[underline.x + $0, underline.y + row] == pliForeground })
        }
    }

    @Test(arguments: [1.0, 2.0])
    func underlineStylesDiffer(scale: Double) throws {
        let f = try Fixture(scale: scale)
        let styles = ["4:2", "4:3", "4:4", "4:5"]
        let text = hideCursor + styles.enumerated().map { "\u{1b}[\($0.element)m   \u{1b}[0m " }.joined()
        let p = try f.draw(text, name: "underlines-\(Int(scale))x")
        let m = f.metrics
        var shapes: [[Bool]] = []
        for index in 0..<styles.count {
            let cell = f.cell(index * 4, 0, span: 3)
            #expect(p.count(in: cell) { $0 != pliBackground } > 0, "style \(styles[index]) drew nothing")
            #expect(p.all(in: (cell.x, cell.y, cell.width, m.height / 3)) { $0 == pliBackground })
            shapes.append((0..<(cell.width * cell.height)).map { p[cell.x + $0 % cell.width, cell.y + $0 / cell.width] != pliBackground })
        }
        #expect(Set(shapes.map { $0.description }).count == styles.count)
        let double = litRows(p, f.cell(0, 0, span: 3))
        #expect(double.count == 2 * m.underlineThickness)
        let dottedOrDashed = [f.cell(8, 0, span: 3), f.cell(12, 0, span: 3)]
        for cell in dottedOrDashed {
            let row = litRows(p, cell).first ?? 0
            let gaps = (0..<cell.width).filter { p[cell.x + $0, cell.y + row] == pliBackground }.count
            #expect(gaps > 0)
        }
    }

    @Test func underlineColorIsItsOwn() throws {
        let f = try Fixture(scale: 2)
        let p = try f.draw(hideCursor + "\u{1b}[4;58;2;255;0;0m  \u{1b}[0m")
        #expect(p.count(in: f.cell(0, 0, span: 2)) { $0 == RGB(red: 255, green: 0, blue: 0) } > 0)
        #expect(p.count(in: f.cell(0, 0, span: 2)) { $0 == pliForeground } == 0)
    }
}
