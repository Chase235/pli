import Testing
@testable import PliTerminal

@Suite struct TerminalCoreTests {
    @Test func bytesInTextOut() throws {
        let terminal = try Terminal(columns: 20, rows: 4, scrollbackLimitBytes: 1 << 20)
        terminal.write("hello\r\nworld")
        #expect(try terminal.screenText() == "hello\nworld")
        #expect(terminal.cursor.column == 5)
        #expect(terminal.cursor.row == 1)
    }

    @Test func rawBufferWritesMatchStringWrites() throws {
        let terminal = try Terminal(columns: 20, rows: 4, scrollbackLimitBytes: 1 << 20)
        let bytes: [UInt8] = Array("abc\r\ndef".utf8)
        bytes.withUnsafeBytes { terminal.write($0) }
        #expect(try terminal.screenText() == "abc\ndef")
    }

    @Test func sequencesSplitAcrossWritesStillParse() throws {
        let terminal = try Terminal(columns: 20, rows: 4, scrollbackLimitBytes: 1 << 20)
        terminal.write("\u{1b}[3")
        terminal.write("1mred\u{1b}[0m ")
        let accent = Array("é".utf8)
        terminal.write(accent[0..<1])
        terminal.write(accent[1...])
        #expect(try terminal.screenText() == "red é")
    }

    @Test func emptyWriteChangesNothing() throws {
        let terminal = try Terminal(columns: 20, rows: 4, scrollbackLimitBytes: 1 << 20)
        terminal.write("x")
        terminal.write([UInt8]())
        terminal.write(UnsafeRawBufferPointer(start: nil, count: 0))
        #expect(try terminal.screenText() == "x")
        #expect(terminal.cursor.column == 1)
    }

    @Test(arguments: [(0, 24), (80, 0), (-1, 24), (80, -3), (65_536, 24), (80, 65_536)])
    func rejectsSizesOutsideTheGrid(columns: Int, rows: Int) {
        #expect(throws: TerminalError.self) {
            _ = try Terminal(columns: columns, rows: rows, scrollbackLimitBytes: 0)
        }
    }

    @Test func namesTheBadArgument() {
        #expect(throws: TerminalError.invalidArgument("columns")) {
            _ = try Terminal(columns: 0, rows: 24, scrollbackLimitBytes: 0)
        }
        #expect(throws: TerminalError.invalidArgument("rows")) {
            _ = try Terminal(columns: 80, rows: 0, scrollbackLimitBytes: 0)
        }
        #expect(throws: TerminalError.invalidArgument("scrollbackLimitBytes")) {
            _ = try Terminal(columns: 80, rows: 24, scrollbackLimitBytes: -1)
        }
    }

    @Test func acceptsTheLargestGrid() throws {
        let terminal = try Terminal(columns: 65_535, rows: 2, scrollbackLimitBytes: 0)
        #expect(terminal.columns == 65_535)
        #expect(terminal.rows == 2)
    }

    @Test func reportsSizeAndCellPixels() throws {
        let terminal = try Terminal(columns: 80, rows: 24, scrollbackLimitBytes: 0)
        #expect(terminal.columns == 80)
        #expect(terminal.rows == 24)
        try terminal.resize(columns: 100, rows: 30, cellWidthPixels: 16, cellHeightPixels: 31)
        #expect(terminal.columns == 100)
        #expect(terminal.rows == 30)
        #expect(terminal.cellWidthPixels == 16)
        #expect(terminal.cellHeightPixels == 31)
    }

    @Test func aProgramThatWidensTheGridIsReportedAtTheNewWidth() throws {
        let terminal = try Terminal(columns: 80, rows: 24, scrollbackLimitBytes: 0)
        try terminal.resize(columns: 80, rows: 24, cellWidthPixels: 8, cellHeightPixels: 16)
        var replies: [UInt8] = []
        terminal.onWritePTY = { replies.append(contentsOf: $0) }
        terminal.write("\u{1b}[?40h\u{1b}[?3h\u{1b}[18t")
        #expect(terminal.columns == 132)
        #expect(terminal.rows == 24)
        #expect(replies == bytes("\u{1b}[8;24;132t"))
        try terminal.resize(columns: 80, rows: 24, cellWidthPixels: 8, cellHeightPixels: 16)
        #expect(terminal.columns == 80)
    }

    @Test func textAndSelectionFollowAProgramThatNarrowsTheGrid() throws {
        let terminal = try Terminal(columns: 132, rows: 24, scrollbackLimitBytes: 1 << 20)
        terminal.write("\u{1b}[?40h\u{1b}[?3lafter")
        #expect(terminal.columns == 80)
        #expect(try terminal.screenText() == "after")
        #expect(try terminal.lastLines(1) == "after")
        try terminal.select(from: GridPoint(column: 0, row: 0), to: GridPoint(column: 79, row: 0))
        #expect(try terminal.selectionText() == "after")
        #expect(throws: TerminalError.invalidArgument("point")) {
            try terminal.select(from: GridPoint(column: 0, row: 0), to: GridPoint(column: 100, row: 0))
        }
    }

    @Test func aRestoreAfterAProgramWidenedTheGridInventsNoCellWidth() throws {
        let source = try Terminal(columns: 80, rows: 24, scrollbackLimitBytes: 0)
        try source.resize(columns: 80, rows: 24, cellWidthPixels: 8, cellHeightPixels: 16)
        source.write("\u{1b}[?40h\u{1b}[?3h")
        let restored = try Terminal(snapshot: try source.snapshot(), scrollbackLimitBytes: 0)
        #expect(restored.columns == 132)
        #expect(restored.cellWidthPixels == 0)
        #expect(restored.cellHeightPixels == 16)
    }

    @Test func resizeReflowsWrappedLines() throws {
        let terminal = try Terminal(columns: 10, rows: 5, scrollbackLimitBytes: 1 << 20)
        terminal.write("abcdefghijklmno")
        #expect(try terminal.screenText() == "abcdefghij\nklmno")

        try terminal.resize(columns: 20, rows: 5, cellWidthPixels: 8, cellHeightPixels: 16)
        #expect(try terminal.screenText() == "abcdefghijklmno")

        try terminal.resize(columns: 5, rows: 5, cellWidthPixels: 8, cellHeightPixels: 16)
        #expect(try terminal.screenText() == "abcde\nfghij\nklmno")
    }

    @Test func alternateScreenDoesNotReflow() throws {
        let terminal = try Terminal(columns: 10, rows: 5, scrollbackLimitBytes: 1 << 20)
        terminal.write("\u{1b}[?1049h")
        #expect(terminal.isAlternateScreenActive)
        terminal.write("abcdefghijklmno")
        try terminal.resize(columns: 20, rows: 5, cellWidthPixels: 8, cellHeightPixels: 16)
        #expect(try terminal.screenText() == "abcdefghij\nklmno")
    }

    // A client that cannot tell its cell size sends 0, which PliProtocol's TerminalSize allows.
    @Test func aResizeWithoutACellSizeChangesTheGridAndAnswersNoSizeQuery() throws {
        let terminal = try Terminal(columns: 80, rows: 24, scrollbackLimitBytes: 0)
        try terminal.resize(columns: 80, rows: 24, cellWidthPixels: 8, cellHeightPixels: 16)
        var replies: [UInt8] = []
        terminal.onWritePTY = { replies.append(contentsOf: $0) }
        terminal.write("\u{1b}[?2048h")
        replies.removeAll()
        try terminal.resize(columns: 100, rows: 30, cellWidthPixels: 0, cellHeightPixels: 0)
        #expect(terminal.columns == 100)
        #expect(terminal.rows == 30)
        #expect(terminal.cellWidthPixels == 0)
        #expect(terminal.cellHeightPixels == 0)
        #expect(replies == bytes("\u{1b}[48;30;100;0;0t"))
        replies.removeAll()
        terminal.write("\u{1b}[14t\u{1b}[16t\u{1b}[18t")
        #expect(replies.isEmpty)
        try terminal.resize(columns: 100, rows: 30, cellWidthPixels: 9, cellHeightPixels: 18)
        #expect(replies == bytes("\u{1b}[48;30;100;540;900t"))
    }

    @Test func resizeRejectsBadValuesAndKeepsTheGrid() throws {
        let terminal = try Terminal(columns: 10, rows: 5, scrollbackLimitBytes: 0)
        terminal.write("keep")
        #expect(throws: TerminalError.invalidArgument("columns")) {
            try terminal.resize(columns: 0, rows: 5, cellWidthPixels: 8, cellHeightPixels: 16)
        }
        #expect(throws: TerminalError.invalidArgument("rows")) {
            try terminal.resize(columns: 10, rows: 70_000, cellWidthPixels: 8, cellHeightPixels: 16)
        }
        #expect(throws: TerminalError.invalidArgument("cellWidthPixels")) {
            try terminal.resize(columns: 10, rows: 5, cellWidthPixels: -1, cellHeightPixels: 16)
        }
        #expect(throws: TerminalError.invalidArgument("cellHeightPixels")) {
            try terminal.resize(columns: 10, rows: 5, cellWidthPixels: 8, cellHeightPixels: -1)
        }
        #expect(throws: TerminalError.invalidArgument("cellWidthPixels")) {
            try terminal.resize(columns: 10, rows: 5, cellWidthPixels: Int(UInt32.max) + 1, cellHeightPixels: 16)
        }
        #expect(terminal.columns == 10)
        #expect(terminal.rows == 5)
        #expect(try terminal.screenText() == "keep")
    }

    @Test func resetClearsTheScreenAndModes() throws {
        let terminal = try Terminal(columns: 20, rows: 4, scrollbackLimitBytes: 1 << 20)
        terminal.write("text\u{1b}[?2004h\u{1b}[?1h")
        #expect(terminal.isEnabled(.bracketedPaste))
        #expect(terminal.isEnabled(.cursorKeys))
        terminal.reset()
        #expect(try terminal.screenText() == "")
        #expect(!terminal.isEnabled(.bracketedPaste))
        #expect(!terminal.isEnabled(.cursorKeys))
        #expect(terminal.cursor.column == 0)
        #expect(terminal.cursor.row == 0)
        #expect(terminal.columns == 20)
    }

    @Test func readsModesThatProgramsSet() throws {
        let terminal = try Terminal(columns: 20, rows: 4, scrollbackLimitBytes: 0)
        #expect(terminal.isEnabled(.wraparound))
        #expect(terminal.isEnabled(.cursorVisible))
        #expect(!terminal.isEnabled(.focusEvents))
        terminal.write("\u{1b}[?1004h\u{1b}[?25l\u{1b}[4h")
        #expect(terminal.isEnabled(.focusEvents))
        #expect(!terminal.isEnabled(.cursorVisible))
        #expect(!terminal.cursor.isVisible)
        #expect(terminal.isEnabled(try #require(TerminalMode(ansi: 4))))
        #expect(terminal.isEnabled(.insert))
        #expect(!terminal.isEnabled(try #require(TerminalMode(dec: 4))))
        #expect(!terminal.isEnabled(try #require(TerminalMode(dec: 31_999))))
        #expect(TerminalMode(dec: 0x8000) == nil)
        #expect(TerminalMode(ansi: 0xFFFF) == nil)
    }

    @Test func malformedInputNeverCorruptsState() throws {
        let terminal = try Terminal(columns: 20, rows: 4, scrollbackLimitBytes: 1 << 16)
        var junk: [UInt8] = []
        var seed: UInt64 = 0x9E37_79B9_7F4A_7C15
        for _ in 0..<200_000 {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            junk.append(UInt8(truncatingIfNeeded: seed >> 33))
        }
        terminal.write(junk)
        terminal.write("\u{18}\u{1b}c\u{1b}[0mok")
        #expect(try terminal.screenText() == "ok")
    }
}
