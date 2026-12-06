import Testing
@testable import PliTerminal

private func numbered(_ count: Int) throws -> Terminal {
    let terminal = try makeTerminal(columns: 20, rows: 4)
    for index in 0..<count { terminal.write("line \(index)\r\n") }
    return terminal
}

private func text(of match: SearchMatch, in terminal: Terminal) throws -> String? {
    try terminal.select(from: match.start, to: match.end)
    defer { terminal.clearSelection() }
    return try terminal.selectionText()
}

@Suite struct SearchTests {
    @Test func everyMatchIsCountedThroughHistory() throws {
        let terminal = try numbered(30)
        let search = try TerminalSearch(terminal)
        #expect(search.needle.isEmpty)
        #expect(search.matchCount == 0)
        try search.find("line 2")
        try search.update()
        #expect(search.needle == "line 2")
        #expect(search.matchCount == 11)
        #expect(search.selectedIndex == nil)
        #expect(try search.selectedMatch() == nil)
    }

    @Test func selectingWalksBackThroughHistoryAndBringsEachMatchOnScreen() throws {
        let terminal = try numbered(30)
        let search = try TerminalSearch(terminal)
        try search.find("line 2")
        try search.update()
        #expect(try search.selectNext())
        #expect(search.selectedIndex == 0)
        let newest = try #require(try search.selectedMatch())
        #expect(try text(of: newest, in: terminal) == "line 2")
        var seen = 1
        while try search.selectNext(), search.selectedIndex != 0 { seen += 1 }
        #expect(seen == 11)
        #expect(try search.selectPrevious())
        #expect(search.selectedIndex == 10)
        let oldest = try #require(try search.selectedMatch())
        #expect(try text(of: oldest, in: terminal) == "line 2")
        #expect(!terminal.isViewportAtBottom)
    }

    // libghostty-vt gives an evicted page's node to new output, so a match read without a feed
    // would land on whatever text took its place.
    @Test func aSelectedMatchWhosePageWasEvictedIsGone() throws {
        let terminal = try makeTerminal(columns: 80, rows: 4, scrollback: 64 << 10)
        terminal.write("the needle here\r\n")
        for index in 0..<50 { terminal.write("filler \(index)\r\n") }
        let search = try TerminalSearch(terminal)
        try search.find("needle")
        try search.update()
        #expect(try search.selectNext())
        let before = try #require(try search.selectedMatch())
        #expect(try text(of: before, in: terminal) == "needle")
        for index in 0..<20_000 { terminal.write("more output to push the old page out \(index)\r\n") }
        #expect(try !terminal.allText().contains("needle"))
        try terminal.scrollViewport(.top)
        let after = try search.selectedMatch()
        let covered = try after.flatMap { try text(of: $0, in: terminal) } ?? ""
        #expect(after == nil, "the evicted match came back over \(covered.debugDescription)")
    }

    @Test func asciiLettersMatchEitherCaseAndNothingElseDoes() throws {
        let terminal = try makeTerminal()
        terminal.write("Error error ERROR\r\ncafé CAFÉ")
        let search = try TerminalSearch(terminal)
        try search.find("error")
        try search.update()
        #expect(search.matchCount == 3)
        try search.find("é")
        try search.update()
        #expect(search.matchCount == 1)
    }

    @Test func anEmptyNeedleFindsNothingAndSelectsNothing() throws {
        let terminal = try numbered(10)
        let search = try TerminalSearch(terminal)
        try search.find("line")
        try search.update()
        #expect(search.matchCount == 10)
        try search.find("")
        try search.update()
        #expect(search.matchCount == 0)
        #expect(try !search.selectNext())
        #expect(try search.visibleMatches().isEmpty)
    }

    @Test func newOutputIsFoundAfterTheNextUpdate() throws {
        let terminal = try numbered(5)
        let search = try TerminalSearch(terminal)
        try search.find("needle")
        try search.update()
        #expect(search.matchCount == 0)
        terminal.write("a needle\r\nanother needle\r\n")
        #expect(search.matchCount == 0)
        try search.update()
        #expect(search.matchCount == 2)
    }

    @Test func visibleMatchesAreInViewportCells() throws {
        let terminal = try makeTerminal()
        terminal.write("ab ab\r\nxx ab")
        let search = try TerminalSearch(terminal)
        try search.find("ab")
        try search.update()
        #expect(try search.visibleMatches() == [
            SearchMatch(start: GridPoint(column: 0, row: 0), end: GridPoint(column: 1, row: 0)),
            SearchMatch(start: GridPoint(column: 3, row: 0), end: GridPoint(column: 4, row: 0)),
            SearchMatch(start: GridPoint(column: 3, row: 1), end: GridPoint(column: 4, row: 1)),
        ])

        let history = try numbered(10)
        let found = try TerminalSearch(history)
        try found.find("line")
        try found.update()
        #expect(try found.visibleMatches().map(\.start.row) == [0, 1, 2])
        try history.scrollViewport(.top)
        #expect(try found.visibleMatches().map(\.start.row) == [0, 1, 2, 3])
    }

    @Test func theSearchKeepsItsTerminal() throws {
        var terminal: Terminal? = try numbered(3)
        let search = try TerminalSearch(try #require(terminal))
        terminal = nil
        try search.find("line 1")
        try search.update()
        #expect(search.matchCount == 1)
    }
}

@Suite struct HyperlinkTests {
    @Test func aLinkedCellGivesItsTarget() throws {
        let terminal = try makeTerminal()
        terminal.write("\u{1b}]8;;https://example.com/a\u{1b}\\click\u{1b}]8;;\u{1b}\\ plain")
        #expect(try terminal.hyperlink(at: GridPoint(column: 0, row: 0)) == "https://example.com/a")
        #expect(try terminal.hyperlink(at: GridPoint(column: 4, row: 0)) == "https://example.com/a")
        #expect(try terminal.hyperlink(at: GridPoint(column: 6, row: 0)) == nil)
        #expect(try terminal.hyperlink(at: GridPoint(column: 15, row: 3)) == nil)
    }

    // Node's ansi-escapes writes links this way, with BEL and an id.
    @Test func belTerminatedLinksWithAnIdWork() throws {
        let terminal = try makeTerminal()
        terminal.write("see \u{1b}]8;id=7;file:///tmp/My%20File.swift\u{07}My File.swift\u{1b}]8;;\u{07}")
        #expect(try terminal.hyperlink(at: GridPoint(column: 4, row: 0)) == "file:///tmp/My%20File.swift")
        #expect(try terminal.hyperlink(at: GridPoint(column: 3, row: 0)) == nil)
    }

    @Test func aLinkInHistoryIsFoundOnceScrolledIntoView() throws {
        let terminal = try makeTerminal()
        terminal.write("\u{1b}]8;;https://old.example\u{1b}\\old\u{1b}]8;;\u{1b}\\\r\n")
        for index in 0..<10 { terminal.write("line \(index)\r\n") }
        #expect(try terminal.hyperlink(at: GridPoint(column: 0, row: 0)) == nil)
        try terminal.scrollViewport(.top)
        #expect(try terminal.hyperlink(at: GridPoint(column: 0, row: 0)) == "https://old.example")
    }

    @Test func pointsOutsideTheViewportAreRefused() throws {
        let terminal = try makeTerminal()
        #expect(throws: TerminalError.invalidArgument("point")) { try terminal.hyperlink(at: GridPoint(column: 20, row: 0)) }
        #expect(throws: TerminalError.invalidArgument("point")) { try terminal.hyperlink(at: GridPoint(column: 0, row: -1)) }
    }

    @Test func renderCellsMarkTheLinkedCells() throws {
        let terminal = try makeTerminal()
        terminal.write("a\u{1b}]8;;https://example.com\u{1b}\\bc\u{1b}]8;;\u{1b}\\d")
        let state = try RenderState()
        try state.update(from: terminal)
        var linked: [Bool] = []
        try state.forEachRow { row in
            if row.y == 0 { row.forEachCell { if $0.column < 4 { linked.append($0.hasHyperlink) } } }
        }
        #expect(linked == [false, true, true, false])
    }
}
