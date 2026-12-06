import Testing
@testable import PliTerminal

private func rowText(_ state: RenderState, row: Int) throws -> String {
    var text = ""
    try state.forEachRow { visited in
        guard visited.y == row else { return }
        visited.forEachCell { cell in
            if cell.codepoint != 0, let scalar = Unicode.Scalar(cell.codepoint) { text.unicodeScalars.append(scalar) }
        }
    }
    return text
}

@Suite struct RenderHoldTests {
    @Test func aHoldStartsBeforeTheHeldBytesAreParsed() throws {
        let terminal = try makeTerminal()
        var seen: [(Bool, String)] = []
        terminal.onRenderHold = { held in
            seen.append((held, (try? terminal.screenText()) ?? "unreadable"))
        }
        terminal.write("before\u{1b}[?2026hheld")
        #expect(seen.count == 1)
        #expect(seen.first?.0 == true)
        #expect(seen.first?.1 == "before")
        terminal.write("\u{1b}[?2026lafter")
        #expect(seen.map(\.0) == [true, false])
        #expect(seen.last?.1 == "beforeheld")
    }

    @Test func holdsComeInPairs() throws {
        let terminal = try makeTerminal()
        var seen: [Bool] = []
        terminal.onRenderHold = { seen.append($0) }
        terminal.write("\u{1b}[?2026h\u{1b}[?2026h\u{1b}[?2026l\u{1b}[?2026l")
        #expect(seen == [true, false])
    }

    @Test func aResizeEndsAHold() throws {
        let terminal = try makeTerminal()
        var seen: [Bool] = []
        terminal.onRenderHold = { seen.append($0) }
        terminal.write("\u{1b}[?2026h")
        try terminal.resize(columns: 30, rows: 5, cellWidthPixels: 8, cellHeightPixels: 16)
        #expect(seen == [true, false])
    }

    @Test func aModeTheHostSetsCallsNoHandlerAndTheProgramsResetStillEndsTheHold() throws {
        let terminal = try makeTerminal()
        var seen: [Bool] = []
        terminal.onRenderHold = { seen.append($0) }
        try terminal.setMode(.synchronizedOutput, true)
        #expect(terminal.isEnabled(.synchronizedOutput))
        #expect(seen.isEmpty)
        terminal.write("\u{1b}[?2026h")
        #expect(seen.isEmpty)
        terminal.write("\u{1b}[?2026l")
        #expect(seen == [false])
        #expect(!terminal.isEnabled(.synchronizedOutput))
        try terminal.setMode(.synchronizedOutput, true)
        try terminal.setMode(.synchronizedOutput, false)
        #expect(seen == [false])
        #expect(!terminal.isEnabled(.synchronizedOutput))
    }

    @Test func noHandlerMeansNoCallback() throws {
        let terminal = try makeTerminal()
        var seen: [Bool] = []
        terminal.onRenderHold = { seen.append($0) }
        terminal.onRenderHold = nil
        terminal.write("\u{1b}[?2026htext\u{1b}[?2026l")
        #expect(seen.isEmpty)
        #expect(try terminal.screenText() == "text")
    }

    @Test func aRenderStateUpdatedAtTheStartKeepsTheFinishedFrame() throws {
        let terminal = try makeTerminal()
        terminal.write("before")
        let state = try RenderState()
        terminal.onRenderHold = { held in
            if held { _ = try? state.update(from: terminal) }
        }
        terminal.write("\u{1b}[?2026h\u{1b}[2J\u{1b}[Hafter")
        #expect(try rowText(state, row: 0) == "before")
        #expect(try terminal.screenText() == "after")
    }

    @Test func aResetEndsAHoldToo() throws {
        let terminal = try makeTerminal()
        var seen: [Bool] = []
        terminal.onRenderHold = { seen.append($0) }
        terminal.write("\u{1b}[?2026h")
        terminal.reset()
        #expect(seen == [true, false])
    }

    // SPEC 8.2's 1 s limit ends a hold the program left open, and the program's next one must
    // still be seen.
    @Test func aHoldTheHostEndsLetsTheProgramsNextOneStart() throws {
        let terminal = try makeTerminal()
        var seen: [Bool] = []
        terminal.onRenderHold = { seen.append($0) }
        terminal.write("\u{1b}[?2026h")
        try terminal.setMode(.synchronizedOutput, false)
        #expect(seen == [true])
        terminal.write("\u{1b}[?2026h")
        #expect(seen == [true, true])
    }

    @Test func bytesTheHandlerWritesParseAfterTheCallThatRanIt() throws {
        let terminal = try makeTerminal()
        terminal.onRenderHold = { held in terminal.write(held ? "<" : ">") }
        terminal.write("\u{1b}[?2026hab\u{1b}[?2026lcd")
        #expect(try terminal.screenText() == "abcd<>")
        terminal.write("\u{1b}[?2026h")
        terminal.reset()
        #expect(try terminal.screenText() == ">")
    }

    @Test func resizingFromInsideTheHandlerTraps() async {
        await #expect(processExitsWith: .failure) {
            let terminal = try makeTerminal()
            terminal.onRenderHold = { _ in try? terminal.resize(columns: 10, rows: 4, cellWidthPixels: 8, cellHeightPixels: 16) }
            terminal.write("\u{1b}[?2026h")
        }
    }
}
