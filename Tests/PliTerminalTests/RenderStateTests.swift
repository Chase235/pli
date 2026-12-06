import Testing
@testable import PliTerminal

private func cells(_ state: RenderState, row: Int) throws -> [RenderCell] {
    var found: [RenderCell] = []
    try state.forEachRow { visited in
        if visited.y == row { visited.forEachCell { found.append($0) } }
    }
    return found
}

private func dirtyRows(_ state: RenderState) throws -> [Int] {
    var rows: [Int] = []
    try state.forEachRow(dirtyOnly: true) { rows.append($0.y) }
    return rows
}

@Suite struct RenderStateTests {
    @Test func colorsAndStylesReachTheRenderState() throws {
        let terminal = try makeTerminal()
        terminal.write("\u{1b}[1;31mR\u{1b}[0m\u{1b}[48;2;1;2;3mB\u{1b}[0m\u{1b}[3;4:3;58;5;196mU\u{1b}[0m")
        terminal.write("\u{1b}[38;2;9;8;7;9mS\u{1b}[0m\u{1b}[7;2mI\u{1b}[0mp")
        let state = try RenderState()
        try state.update(from: terminal)
        let row = try cells(state, row: 0)
        #expect(row.count == 20)

        #expect(row[0].codepoint == UInt32(("R" as Unicode.Scalar).value))
        #expect(row[0].style.isBold)
        #expect(row[0].style.foreground == .palette(1))
        #expect(row[0].foreground == state.paletteColor(1))
        #expect(row[0].background == nil)

        #expect(row[1].style.background == .rgb(RGB(red: 1, green: 2, blue: 3)))
        #expect(row[1].background == RGB(red: 1, green: 2, blue: 3))
        #expect(row[1].foreground == nil)

        #expect(row[2].style.isItalic)
        #expect(row[2].style.underline == .curly)
        #expect(row[2].style.underlineColor == .palette(196))

        #expect(row[3].foreground == RGB(red: 9, green: 8, blue: 7))
        #expect(row[3].style.isStrikethrough)

        #expect(row[4].style.isInverse)
        #expect(row[4].style.isFaint)

        #expect(row[5].style == .plain)
        #expect(row[5].foreground == nil)
        #expect(row[6].codepoint == 0)
        #expect(row[6].graphemeCount == 0)
    }

    @Test func defaultColorsAndPaletteComeFromTheTerminal() throws {
        let terminal = try makeTerminal()
        let field = RGB(red: 0x11, green: 0x11, blue: 0x11)
        let text = RGB(red: 0xD9, green: 0xD9, blue: 0xD9)
        try terminal.setDefaultColors(foreground: text, background: field, cursor: nil)
        var palette = (0..<256).map { RGB(red: UInt8($0), green: 0, blue: 0) }
        palette[1] = RGB(red: 0xC0, green: 0x40, blue: 0x40)
        try terminal.setPalette(palette)
        let state = try RenderState()
        try state.update(from: terminal)
        #expect(state.colors == RenderColors(background: field, foreground: text, cursor: nil))
        #expect(state.paletteColor(1) == RGB(red: 0xC0, green: 0x40, blue: 0x40))
        #expect(state.paletteColor(255) == RGB(red: 255, green: 0, blue: 0))
        try terminal.setDefaultColors(foreground: text, background: field, cursor: RGB(red: 1, green: 1, blue: 1))
        try state.update(from: terminal)
        #expect(state.colors.cursor == RGB(red: 1, green: 1, blue: 1))
    }

    @Test func wideCellsAndGraphemeClusters() throws {
        let terminal = try makeTerminal()
        terminal.write("e\u{301}x\u{1F600}")
        let state = try RenderState()
        try state.update(from: terminal)
        let row = try cells(state, row: 0)
        #expect(row[0].graphemeCount == 2)
        #expect(row[1].graphemeCount == 1)
        #expect(row[2].width == .wide)
        #expect(row[2].codepoint == 0x1F600)
        #expect(row[3].width == .spacerTail)
        #expect(row[0].width == .narrow)

        var clusters: [[UInt32]] = []
        try state.forEachRow { visited in
            guard visited.y == 0 else { return }
            var buffer: [UInt32] = []
            visited.forEachCell { cell in
                guard cell.graphemeCount > 1 else { return }
                #expect(visited.graphemes(atColumn: cell.column, into: &buffer) == 2)
                clusters.append(buffer)
            }
            #expect(visited.graphemes(atColumn: 1, into: &buffer) == 1)
            #expect(buffer == [0x78])
            #expect(visited.graphemes(atColumn: 25, into: &buffer) == 0)
            #expect(visited.graphemes(atColumn: -1, into: &buffer) == 0)
        }
        #expect(clusters == [[0x65, 0x301]])
    }

    @Test func graphemeReadsReuseTheCallersBuffer() throws {
        let terminal = try makeTerminal()
        terminal.write("e\u{301}\u{302}a\u{301}")
        let state = try RenderState()
        try state.update(from: terminal)
        var buffer: [UInt32] = []
        buffer.reserveCapacity(64)
        let storage = buffer.withUnsafeBufferPointer { $0.baseAddress }
        var reads = 0
        try state.forEachRow { row in
            guard row.y == 0 else { return }
            for (column, expected) in [(0, [0x65, 0x301, 0x302]), (1, [0x61, 0x301]), (0, [0x65, 0x301, 0x302])] {
                #expect(row.graphemes(atColumn: column, into: &buffer) == expected.count)
                #expect(buffer == expected.map(UInt32.init))
                #expect(buffer.capacity >= 64)
                #expect(buffer.withUnsafeBufferPointer { $0.baseAddress } == storage)
                reads += 1
            }
        }
        #expect(reads == 3)
    }

    @Test func dirtyRowsAccumulateUntilCleaned() throws {
        let terminal = try makeTerminal()
        let state = try RenderState()
        #expect(try state.update(from: terminal) == .full)
        #expect(try dirtyRows(state) == [0, 1, 2, 3])
        state.markClean()
        #expect(try state.update(from: terminal) == .clean)
        #expect(try dirtyRows(state).isEmpty)

        terminal.write("z")
        #expect(try state.update(from: terminal) == .partial)
        #expect(try dirtyRows(state) == [0])
        terminal.write("\u{1b}[3;1Hy")
        try state.update(from: terminal)
        #expect(state.dirty == .partial)
        #expect(try dirtyRows(state).contains(0))
        #expect(try dirtyRows(state).contains(2))
        state.markClean()
        try state.update(from: terminal)
        #expect(try dirtyRows(state).isEmpty)
    }

    @Test func resizeRedrawsEverything() throws {
        let terminal = try makeTerminal()
        let state = try RenderState()
        try state.update(from: terminal)
        state.markClean()
        try terminal.resize(columns: 30, rows: 6, cellWidthPixels: 8, cellHeightPixels: 16)
        #expect(try state.update(from: terminal) == .full)
        #expect(state.columns == 30)
        #expect(state.rows == 6)
        #expect(try dirtyRows(state) == Array(0..<6))
    }

    @Test func everyRowIsVisitedInOrder() throws {
        let terminal = try makeTerminal(columns: 10, rows: 5)
        let state = try RenderState()
        try state.update(from: terminal)
        var rows: [Int] = []
        try state.forEachRow { rows.append($0.y) }
        #expect(rows == [0, 1, 2, 3, 4])
    }

    @Test func cursorStateFollowsTheProgram() throws {
        let terminal = try makeTerminal()
        terminal.write("ab\r\ncd")
        let state = try RenderState()
        try state.update(from: terminal)
        #expect(state.cursor.column == 2)
        #expect(state.cursor.row == 1)
        #expect(state.cursor.isVisible)
        #expect(state.cursor.style == .block)

        terminal.write("\u{1b}[5 q\u{1b}[?25l")
        try state.update(from: terminal)
        #expect(state.cursor.style == .bar)
        #expect(!state.cursor.isVisible)

        for index in 0..<10 { terminal.write("\r\nline \(index)") }
        try terminal.scrollViewport(.top)
        try state.update(from: terminal)
        #expect(state.cursor.column == nil)
        #expect(state.cursor.row == nil)
    }

    @Test(arguments: ["\u{1b}[?25l", "\u{1b}[6 q", "\u{1b}[4 q", "\u{1b}]12;rgb:ff/00/00\u{07}", "\u{1b}[?12h"])
    func aCursorChangeAloneStartsAFrame(_ input: String) throws {
        let terminal = try makeTerminal()
        terminal.write("$ ")
        let state = try RenderState()
        try state.update(from: terminal)
        state.markClean()
        let before = (state.cursor, state.colors.cursor)
        terminal.write(input)
        #expect(try state.update(from: terminal) == .partial)
        #expect(state.cursor != before.0 || state.colors.cursor != before.1)
        #expect(try dirtyRows(state).isEmpty)
        #expect(try state.update(from: terminal) == .partial)
        state.markClean()
        #expect(try state.update(from: terminal) == .clean)
    }

    @Test(arguments: ["\u{1b}]10;rgb:12/34/56\u{07}", "\u{1b}]11;rgb:12/34/56\u{07}"])
    func aDefaultColorChangeRedrawsEveryRow(_ input: String) throws {
        let terminal = try makeTerminal()
        try terminal.setDefaultColors(
            foreground: RGB(red: 0xD9, green: 0xD9, blue: 0xD9), background: RGB(red: 0x11, green: 0x11, blue: 0x11), cursor: nil)
        let state = try RenderState()
        try state.update(from: terminal)
        state.markClean()
        terminal.write(input)
        #expect(try state.update(from: terminal) == .full)
        #expect(try dirtyRows(state) == [0, 1, 2, 3])
        var flagged = 0
        try state.forEachRow { if $0.isDirty { flagged += 1 } }
        #expect(flagged == 4)
        state.markClean()
        #expect(try state.update(from: terminal) == .clean)
    }

    @Test func selectionShowsOnRowsAndCells() throws {
        let terminal = try makeTerminal()
        terminal.write("alpha beta\r\ngamma")
        try terminal.select(from: GridPoint(column: 6, row: 0), to: GridPoint(column: 1, row: 1))
        let state = try RenderState()
        try state.update(from: terminal)
        var ranges: [Int: ClosedRange<Int>] = [:]
        var selected: [Int: [Int]] = [:]
        try state.forEachRow { row in
            if let range = row.selection { ranges[row.y] = range }
            row.forEachCell { cell in
                if cell.isSelected { selected[row.y, default: []].append(cell.column) }
            }
        }
        #expect(ranges[0] == 6...19)
        #expect(ranges[1] == 0...1)
        #expect(ranges[2] == nil)
        #expect(selected[1] == [0, 1])
    }

    @Test func updatingWhileIteratingIsRefused() throws {
        let terminal = try makeTerminal()
        let state = try RenderState()
        try state.update(from: terminal)
        var visited = 0
        try state.forEachRow { _ in
            visited += 1
            #expect(throws: TerminalError.iterationInProgress) { try state.update(from: terminal) }
            #expect(throws: TerminalError.iterationInProgress) { try state.forEachRow { _ in } }
        }
        #expect(visited == 4)
        try state.update(from: terminal)
    }

    @Test func rowsKeptPastTheirVisitReadNothing() throws {
        let terminal = try makeTerminal()
        terminal.write("kept")
        let state = try RenderState()
        try state.update(from: terminal)
        var kept: [RenderRow] = []
        try state.forEachRow { kept.append($0) }
        var count = 0
        kept[0].forEachCell { _ in count += 1 }
        var buffer: [UInt32] = []
        #expect(count == 0)
        #expect(kept[0].graphemes(atColumn: 0, into: &buffer) == 0)
        #expect(kept[0].cell(atColumn: 0) == nil)
        try state.forEachRow { row in
            if row.y == 1 { #expect(kept[0].cell(atColumn: 0) == nil) }
            if row.y == 0 { #expect(row.cell(atColumn: 0)?.codepoint == 0x6B) }
        }
    }

    @Test func oneRenderStateCanFollowAnotherTerminal() throws {
        let first = try makeTerminal()
        let second = try makeTerminal(columns: 12, rows: 3)
        first.write("first")
        second.write("second")
        let state = try RenderState()
        try state.update(from: first)
        state.markClean()
        #expect(try state.update(from: second) == .full)
        #expect(state.columns == 12)
        #expect(try cells(state, row: 0).prefix(6).map(\.codepoint) == "second".unicodeScalars.map(\.value))
    }

    @Test func cellsCanBeBuiltWithoutATerminal() throws {
        let terminal = try makeTerminal()
        terminal.write("q")
        let state = try RenderState()
        try state.update(from: terminal)
        let read = try #require(try cells(state, row: 0).first)
        #expect(read == RenderCell(column: 0, codepoint: 0x71, graphemeCount: 1))
    }

    @Test func stateOutlivesItsTerminal() throws {
        let state = try RenderState()
        do {
            let terminal = try makeTerminal()
            terminal.write("gone")
            try state.update(from: terminal)
        }
        #expect(try cells(state, row: 0).first?.codepoint == 0x67)
    }
}
