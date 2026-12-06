import Testing
@testable import PliTerminal

private func numbered(_ count: Int, columns: Int = 20, rows: Int = 4) throws -> Terminal {
    let terminal = try makeTerminal(columns: columns, rows: rows)
    for index in 0..<count { terminal.write("line \(index)\r\n") }
    return terminal
}

@Suite struct LastLinesTests {
    @Test func lastLinesReachIntoHistoryAndSkipTrailingBlankRows() throws {
        let terminal = try numbered(10)
        #expect(try terminal.lastLines(3) == "line 7\nline 8\nline 9")
        #expect(try terminal.lastLines(1) == "line 9")
        #expect(try terminal.lastLines(0) == "")
        #expect(try terminal.lastLines(100) == (0..<10).map { "line \($0)" }.joined(separator: "\n"))
    }

    @Test func lastLinesKeepBlankRowsBetweenText() throws {
        let terminal = try makeTerminal()
        terminal.write("a\r\n\r\nb")
        #expect(try terminal.lastLines(3) == "a\n\nb")
        #expect(try terminal.lastLines(2) == "\nb")
    }

    @Test func lastLinesOnTheAlternateScreenEndAtItsLastText() throws {
        let terminal = try numbered(10)
        terminal.write("\u{1b}[?1049h\u{1b}[Htop\r\nmiddle\u{1b}[1;1H")
        #expect(try terminal.lastLines(1) == "middle")
        #expect(try terminal.lastLines(5) == "top\nmiddle")
    }

    @Test func lastLinesSkipMoreBlankRowsThanTheScreenHolds() throws {
        let terminal = try makeTerminal()
        terminal.write("first\r\nlast text" + String(repeating: "\r\n", count: 7))
        #expect(try terminal.lastLines(1) == "last text")
        #expect(try terminal.lastLines(2) == "first\nlast text")
        #expect(try terminal.lastLines(3) == "first\nlast text")
        terminal.write("tail" + String(repeating: "\r\n", count: 300))
        #expect(try terminal.lastLines(1) == "tail")
        #expect(try terminal.lastLines(.max) == "first\nlast text" + String(repeating: "\n", count: 7) + "tail")
    }

    @Test func lastLinesOfAnEmptyTerminalIsEmpty() throws {
        #expect(try makeTerminal().lastLines(5) == "")
    }

    @Test func negativeCountIsRejected() throws {
        let terminal = try makeTerminal()
        #expect(throws: TerminalError.invalidArgument("count")) { _ = try terminal.lastLines(-1) }
    }
}

@Suite struct SelectionTests {
    @Test func selectingBetweenTwoPointsCopiesTheText() throws {
        let terminal = try makeTerminal()
        terminal.write("alpha beta\r\ngamma delta")
        #expect(!terminal.hasSelection)
        #expect(try terminal.selectionText() == nil)
        try terminal.select(from: GridPoint(column: 6, row: 0), to: GridPoint(column: 4, row: 1))
        #expect(terminal.hasSelection)
        #expect(try terminal.selectionText() == "beta\ngamma")
    }

    @Test func endsMayComeInEitherOrder() throws {
        let terminal = try makeTerminal()
        terminal.write("alpha beta\r\ngamma delta")
        try terminal.select(from: GridPoint(column: 4, row: 1), to: GridPoint(column: 6, row: 0))
        #expect(try terminal.selectionText() == "beta\ngamma")
    }

    @Test func rectangularSelectionTakesABlock() throws {
        let terminal = try makeTerminal()
        terminal.write("abcdef\r\nghijkl\r\nmnopqr")
        try terminal.select(from: GridPoint(column: 1, row: 0), to: GridPoint(column: 2, row: 2), rectangle: true)
        #expect(try terminal.selectionText() == "bc\nhi\nno")
    }

    @Test func softWrappedLinesJoinWhenCopied() throws {
        let terminal = try makeTerminal(columns: 10, rows: 4)
        terminal.write("0123456789abcdef")
        try terminal.select(from: GridPoint(column: 0, row: 0), to: GridPoint(column: 5, row: 1))
        #expect(try terminal.selectionText() == "0123456789abcdef")
    }

    @Test func selectWordLineAndAll() throws {
        let terminal = try makeTerminal()
        terminal.write("word0 foo bar\r\nsecond line")
        #expect(try terminal.selectWord(at: GridPoint(column: 7, row: 0)))
        #expect(try terminal.selectionText() == "foo")
        #expect(try terminal.selectLine(at: GridPoint(column: 2, row: 1)))
        #expect(try terminal.selectionText() == "second line")
        #expect(try terminal.selectAll())
        #expect(try terminal.selectionText() == "word0 foo bar\nsecond line")
    }

    @Test func selectingNothingLeavesTheSelectionAlone() throws {
        let terminal = try makeTerminal()
        terminal.write("word")
        #expect(try terminal.selectWord(at: GridPoint(column: 1, row: 0)))
        #expect(try !terminal.selectWord(at: GridPoint(column: 15, row: 3)))
        #expect(try !terminal.selectLine(at: GridPoint(column: 15, row: 3)))
        #expect(try terminal.selectionText() == "word")
        let empty = try makeTerminal()
        #expect(try !empty.selectAll())
        #expect(!empty.hasSelection)
    }

    @Test func clearingRemovesTheSelection() throws {
        let terminal = try makeTerminal()
        terminal.write("word")
        try terminal.selectAll()
        terminal.clearSelection()
        #expect(!terminal.hasSelection)
        #expect(try terminal.selectionText() == nil)
    }

    @Test(arguments: [
        GridPoint(column: -1, row: 0), GridPoint(column: 20, row: 0),
        GridPoint(column: 0, row: -1), GridPoint(column: 0, row: 4),
    ])
    func pointsOutsideTheViewportAreRejected(_ point: GridPoint) throws {
        let terminal = try makeTerminal()
        let inside = GridPoint(column: 0, row: 0)
        #expect(throws: TerminalError.invalidArgument("point")) { try terminal.select(from: point, to: inside) }
        #expect(throws: TerminalError.invalidArgument("point")) { try terminal.select(from: inside, to: point) }
        #expect(throws: TerminalError.invalidArgument("point")) { try terminal.selectWord(at: point) }
        #expect(throws: TerminalError.invalidArgument("point")) { try terminal.selectLine(at: point) }
        #expect(!terminal.hasSelection)
    }

    @Test func selectionPointsFollowTheScrolledViewport() throws {
        let terminal = try numbered(10)
        try terminal.scrollViewport(.top)
        #expect(try terminal.selectLine(at: GridPoint(column: 0, row: 0)))
        #expect(try terminal.selectionText() == "line 0")
        try terminal.scrollViewport(.bottom)
        #expect(try terminal.selectionText() == "line 0")
    }
}

@Suite struct ViewportTests {
    @Test func scrollbarTracksTheViewport() throws {
        let terminal = try numbered(10)
        #expect(terminal.scrollbar == Scrollbar(total: 11, offset: 7, visible: 4))
        #expect(terminal.isViewportAtBottom)

        try terminal.scrollViewport(.top)
        #expect(terminal.scrollbar.offset == 0)
        #expect(!terminal.isViewportAtBottom)

        try terminal.scrollViewport(.rows(2))
        #expect(terminal.scrollbar.offset == 2)
        try terminal.scrollViewport(.rows(-100))
        #expect(terminal.scrollbar.offset == 0)
        try terminal.scrollViewport(.row(5))
        #expect(terminal.scrollbar.offset == 5)
        try terminal.scrollViewport(.row(1_000))
        #expect(terminal.scrollbar.offset == 7)
        #expect(terminal.isViewportAtBottom)

        try terminal.scrollViewport(.top)
        try terminal.scrollViewport(.bottom)
        #expect(terminal.scrollbar.offset == 7)
    }

    @Test func scrollingKeepsTheActiveAreaText() throws {
        let terminal = try numbered(10)
        let active = try terminal.screenText()
        try terminal.scrollViewport(.top)
        #expect(try terminal.screenText() == active)
    }

    @Test func negativeAbsoluteRowIsRejected() throws {
        let terminal = try numbered(10)
        #expect(throws: TerminalError.invalidArgument("row")) { try terminal.scrollViewport(.row(-1)) }
        #expect(terminal.isViewportAtBottom)
    }

    @Test func promptJumpsNeedShellIntegration() throws {
        let terminal = try makeTerminal(columns: 20, rows: 3)
        for index in 0..<4 {
            terminal.write("\u{1b}]133;A\u{07}$ cmd\(index)\r\n\u{1b}]133;C\u{07}out\r\nout\r\n")
        }
        try terminal.scrollViewport(.prompts(-1))
        #expect(!terminal.isViewportAtBottom)
        #expect(try terminal.selectLine(at: GridPoint(column: 0, row: 0)))
        #expect(try terminal.selectionText() == "$ cmd3")
    }
}
