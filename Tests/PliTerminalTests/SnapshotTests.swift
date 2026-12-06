import Testing
@testable import PliTerminal

private func preparedSource(scrollback: Int = 1 << 20) throws -> Terminal {
    let terminal = try makeTerminal(columns: 30, rows: 6, scrollback: scrollback)
    try terminal.resize(columns: 30, rows: 6, cellWidthPixels: 8, cellHeightPixels: 16)
    for index in 0..<20 { terminal.write("history line \(index)\r\n") }
    terminal.write("\u{1b}[1;31mred\u{1b}[0m plain \u{1b}[48;2;10;20;30mbg\u{1b}[0m")
    terminal.write("\u{1b}]2;my title\u{07}\u{1b}]7;file:///tmp/work\u{07}")
    terminal.write("\u{1b}[?2004h\u{1b}[?1h\u{1b}[?1004h\u{1b}[4;7H")
    return terminal
}

private let checkedModes: [TerminalMode] = [.bracketedPaste, .cursorKeys, .focusEvents, .wraparound, .cursorVisible]

// One byte per scalar, so a test can cut a UTF-8 character in half.
private func rawBytes(_ text: String) -> [UInt8] {
    text.unicodeScalars.map { UInt8(truncatingIfNeeded: $0.value) }
}

@Suite struct SnapshotTests {
    @Test func libraryVersionNamesThePinnedBuild() {
        #expect(Terminal.libraryVersion == "1.0.1")
    }

    @Test func snapshotStartsWithTheEnvelope() throws {
        let bytes = try preparedSource().snapshot()
        #expect(Array(bytes.prefix(10)) == Array("GHOSTSNP".utf8) + [1, 0])
    }

    @Test func roundTripKeepsScreenHistoryCursorModesAndTitle() throws {
        let source = try preparedSource()
        let restored = try Terminal(snapshot: try source.snapshot(), scrollbackLimitBytes: 1 << 20)
        #expect(try restored.screenText() == source.screenText())
        #expect(try restored.allText() == source.allText())
        #expect(restored.cursor == source.cursor)
        #expect(restored.cursor.column == 6)
        #expect(restored.cursor.row == 3)
        for mode in checkedModes { #expect(restored.isEnabled(mode) == source.isEnabled(mode)) }
        #expect(restored.title == "my title")
        #expect(restored.workingDirectory == "file:///tmp/work")
        #expect(restored.columns == 30)
        #expect(restored.rows == 6)
        #expect(restored.cellWidthPixels == 8)
        #expect(restored.cellHeightPixels == 16)
    }

    @Test func roundTripKeepsTheAlternateScreen() throws {
        let source = try preparedSource()
        source.write("\u{1b}[?1049h\u{1b}[HTUI screen")
        let restored = try Terminal(snapshot: try source.snapshot(), scrollbackLimitBytes: 1 << 20)
        #expect(restored.isAlternateScreenActive)
        #expect(try restored.screenText() == "TUI screen")
        restored.write("\u{1b}[?1049l")
        source.write("\u{1b}[?1049l")
        #expect(try restored.screenText() == source.screenText())
    }

    @Test func roundTripKeepsTheCursorShapeAndTheSavedCursor() throws {
        let source = try preparedSource()
        source.write("\u{1b}[6 q\u{1b}[3;5H\u{1b}7\u{1b}[1;1H")
        let restored = try Terminal(snapshot: try source.snapshot(), scrollbackLimitBytes: 1 << 20)
        source.write("\u{1b}8X")
        restored.write("\u{1b}8X")
        let sourceFrame = try RenderState()
        let restoredFrame = try RenderState()
        try sourceFrame.update(from: source)
        try restoredFrame.update(from: restored)
        #expect(restoredFrame.cursor.style == .bar)
        #expect(restoredFrame.cursor == sourceFrame.cursor)
        #expect(try restored.screenText() == source.screenText())
    }

    @Test func snapshotTakenInsideASequenceFinishesItAfterRestore() throws {
        let source = try preparedSource()
        source.write("\u{1b}]2;par")
        let restored = try Terminal(snapshot: try source.snapshot(), scrollbackLimitBytes: 1 << 20)
        source.write("tial\u{07}")
        restored.write("tial\u{07}")
        #expect(restored.title == "partial")
        #expect(source.title == "partial")
        restored.write("\u{1b}[31")
        let again = try Terminal(snapshot: try restored.snapshot(), scrollbackLimitBytes: 1 << 20)
        again.write("mX")
        restored.write("mX")
        #expect(try again.screenText() == restored.screenText())
        #expect(try !again.screenText().contains("mX"))
        #expect(again.cursor == restored.cursor)
    }

    @Test func sequenceLongerThanTheContinuationLimitBlocksSnapshotsUntilItEnds() throws {
        let source = try preparedSource()
        source.write("\u{1b}]2;" + String(repeating: "a", count: Terminal.continuationLimitBytes + 10))
        #expect(throws: TerminalError.snapshotUnavailable) { _ = try source.snapshot() }
        source.write("\u{07}")
        #expect(try !source.snapshot().isEmpty)
    }

    @Test func restoredTerminalTakesTheGivenScrollbackLimit() throws {
        let source = try preparedSource(scrollback: 1 << 20)
        let restored = try Terminal(snapshot: try source.snapshot(), scrollbackLimitBytes: 4096)
        #expect(restored.scrollbackLimitBytes == 4096)
        for _ in 0..<20_000 { restored.write("filler line to push history out\r\n") }
        #expect(restored.memoryUsage.residentBytes < 2 << 20)
    }

    @Test func restoredTerminalStartsWithoutHandlersAndAcceptsThem() throws {
        let restored = try Terminal(snapshot: try preparedSource().snapshot(), scrollbackLimitBytes: 0)
        restored.write("\u{1b}]7501;?\u{07}\u{07}")
        var replies: [UInt8] = []
        var bells = 0
        restored.onWritePTY = { replies.append(contentsOf: $0) }
        restored.onProgramStatus = { _ in }
        restored.onBell = { bells += 1 }
        restored.write("\u{1b}]7501;?\u{07}\u{07}")
        #expect(String(decoding: replies, as: UTF8.self).hasPrefix("\u{1b}]7501;?:states="))
        #expect(bells == 1)
    }

    @Test(arguments: [
        [UInt8](),
        Array("GHOSTSNP".utf8),
        Array("GHOSTSNP\u{02}\u{00}".utf8),
        Array("NOTASNAP\u{01}\u{00}rest".utf8),
        Array(repeating: 0xFF, count: 64),
    ])
    func restoreRejectsBytesThatAreNotASnapshot(_ bytes: [UInt8]) {
        #expect(throws: TerminalError.invalidSnapshot) {
            _ = try Terminal(snapshot: bytes, scrollbackLimitBytes: 0)
        }
    }

    @Test func restoreRejectsTruncatedAndPaddedSnapshots() throws {
        let bytes = try preparedSource().snapshot()
        #expect(throws: TerminalError.invalidSnapshot) {
            _ = try Terminal(snapshot: bytes.dropLast(1), scrollbackLimitBytes: 0)
        }
        #expect(throws: TerminalError.invalidSnapshot) {
            _ = try Terminal(snapshot: bytes.prefix(bytes.count / 2), scrollbackLimitBytes: 0)
        }
        #expect(throws: TerminalError.invalidSnapshot) {
            _ = try Terminal(snapshot: bytes + [0], scrollbackLimitBytes: 0)
        }
        var damaged = bytes
        damaged[damaged.count / 2] ^= 0xFF
        #expect(throws: TerminalError.invalidSnapshot) {
            _ = try Terminal(snapshot: damaged, scrollbackLimitBytes: 0)
        }
    }

    @Test func restoreRejectsANegativeScrollbackLimit() throws {
        let bytes = try preparedSource().snapshot()
        #expect(throws: TerminalError.invalidArgument("scrollbackLimitBytes")) {
            _ = try Terminal(snapshot: bytes, scrollbackLimitBytes: -1)
        }
    }
}

@Suite struct ReplayTests {
    private func replayed(_ source: Terminal) throws -> Terminal {
        let target = try makeTerminal(columns: source.columns, rows: source.rows)
        target.write(try source.vtReplay())
        return target
    }

    @Test func replayRecreatesScreenHistoryCursorModesAndTitle() throws {
        let source = try preparedSource()
        let target = try replayed(source)
        #expect(try target.screenText() == source.screenText())
        #expect(try target.allText() == source.allText())
        #expect(target.cursor == source.cursor)
        for mode in checkedModes { #expect(target.isEnabled(mode) == source.isEnabled(mode)) }
        #expect(target.title == "my title")
        #expect(target.workingDirectory == "file:///tmp/work")
    }

    @Test func replayIsStableWhenAppliedTwice() throws {
        let source = try preparedSource()
        let once = try replayed(source)
        let twice = try replayed(once)
        #expect(try twice.vtReplay() == once.vtReplay())
    }

    @Test func replayEntersTheAlternateScreen() throws {
        let source = try preparedSource()
        source.write("\u{1b}[?1049h\u{1b}[2;3Hfull screen")
        let target = try replayed(source)
        #expect(target.isAlternateScreenActive)
        #expect(try target.screenText() == source.screenText())
        #expect(target.cursor == source.cursor)
    }

    @Test func replayNeverLeavesSynchronizedOutputOn() throws {
        let source = try preparedSource()
        source.write("\u{1b}[?2026h")
        #expect(source.isEnabled(.synchronizedOutput))
        let target = try replayed(source)
        #expect(!target.isEnabled(.synchronizedOutput))
        #expect(try target.screenText() == source.screenText())
    }

    @Test(arguments: [
        ("ok \u{1b}[3", "1mX", "ok X", ""),
        ("caf\u{c3}", "\u{a9}", "café", ""),
        ("\u{1b}]2;par", "tial\u{07}after", "after", "partial"),
    ])
    func outputAfterAReplayTakenMidSequenceParsesTheSame(
        _ before: String, _ after: String, _ screen: String, _ title: String
    ) throws {
        let source = try makeTerminal()
        source.write(rawBytes(before))
        let client = try replayed(source)
        source.write(rawBytes(after))
        client.write(rawBytes(after))
        #expect(try source.screenText() == screen)
        #expect(source.title == title)
        #expect(try client.screenText() == screen)
        #expect(client.title == title)
    }

    @Test func replayInsideASequenceLongerThanTheContinuationLimitWaitsForItsEnd() throws {
        let source = try makeTerminal()
        source.write("\u{1b}]2;" + String(repeating: "a", count: Terminal.continuationLimitBytes + 10))
        #expect(throws: TerminalError.snapshotUnavailable) { _ = try source.vtReplay() }
        source.write("\u{07}")
        #expect(try !source.vtReplay().isEmpty)
    }

    @Test(arguments: ["", "\u{1b}[1 q", "\u{1b}[2 q", "\u{1b}[3 q", "\u{1b}[4 q", "\u{1b}[5 q", "\u{1b}[6 q", "\u{1b}[5 q\u{1b}[0 q"])
    func replayKeepsTheCursorShape(_ input: String) throws {
        let source = try makeTerminal()
        source.write(input)
        let target = try replayed(source)
        let sourceFrame = try RenderState()
        let targetFrame = try RenderState()
        try sourceFrame.update(from: source)
        try targetFrame.update(from: target)
        #expect(targetFrame.cursor == sourceFrame.cursor)
    }

    @Test func replayKeepsTheColorsAProgramSet() throws {
        let foreground = RGB(red: 0xD9, green: 0xD9, blue: 0xD9)
        let background = RGB(red: 0x11, green: 0x11, blue: 0x11)
        let source = try makeTerminal()
        try source.setDefaultColors(foreground: foreground, background: background, cursor: nil)
        source.write("\u{1b}]10;rgb:aa/bb/cc\u{07}\u{1b}]11;rgb:20/30/40\u{07}\u{1b}]12;rgb:ff/00/00\u{07}")
        let target = try makeTerminal()
        try target.setDefaultColors(foreground: foreground, background: background, cursor: nil)
        target.write(try source.vtReplay())
        let sourceFrame = try RenderState()
        let targetFrame = try RenderState()
        try sourceFrame.update(from: source)
        try targetFrame.update(from: target)
        #expect(targetFrame.colors == RenderColors(
            background: RGB(red: 0x20, green: 0x30, blue: 0x40),
            foreground: RGB(red: 0xAA, green: 0xBB, blue: 0xCC),
            cursor: RGB(red: 0xFF, green: 0x00, blue: 0x00)))
        #expect(targetFrame.colors == sourceFrame.colors)
        source.write("\u{1b}]110\u{07}\u{1b}]111\u{07}\u{1b}]112\u{07}")
        let reset = String(decoding: try source.vtReplay(), as: UTF8.self)
        for osc in ["\u{1b}]10;", "\u{1b}]11;", "\u{1b}]12;"] { #expect(!reset.contains(osc)) }
    }

    @Test func aRenderStateThatFollowsTheSourceStillSeesEveryChange() throws {
        let source = try makeTerminal()
        let follower = try RenderState()
        try follower.update(from: source)
        follower.markClean()
        source.write("abc")
        _ = try source.vtReplay()
        #expect(try follower.update(from: source) != .clean)
        var text = ""
        try follower.forEachRow { row in
            if row.y == 0 { row.forEachCell { if $0.codepoint != 0 { text.unicodeScalars.append(Unicode.Scalar($0.codepoint) ?? " ") } } }
        }
        #expect(text == "abc")
    }

    @Test func replayDropsControlCharactersFromTheTitle() throws {
        let source = try makeTerminal()
        source.write("\u{1b}]2;safe\u{01}title\u{07}")
        let replay = try source.vtReplay()
        #expect(!replay.contains(0x01))
        #expect(try replayed(source).title == source.title.filter { $0 != "\u{01}" })
    }
}

private func longHistory() throws -> Terminal {
    let terminal = try makeTerminal(columns: 120, rows: 40, scrollback: 10 << 20)
    for index in 0..<6_000 {
        terminal.write("\u{1b}[3\(index % 8)mline \(index)\u{1b}[0m with some text to fill the history row\r\n")
    }
    return terminal
}

@Suite struct StreamedEncodingTests {
    // Grown by doubling, a 1.17 MB snapshot sat in a 1.57 MB buffer and a 407 KB replay in 786 KB.
    @Test func wholeEncodingsComeBackWithoutSpareCapacity() throws {
        let terminal = try longHistory()
        let snapshot = try terminal.snapshot()
        let replay = try terminal.vtReplay()
        #expect(snapshot.count > 1 << 20)
        #expect(snapshot.capacity - snapshot.count < 16 << 10, "\(snapshot.count) bytes in \(snapshot.capacity)")
        #expect(replay.capacity - replay.count < 16 << 10, "\(replay.count) bytes in \(replay.capacity)")
    }

    @Test func snapshotPiecesJoinIntoTheSnapshot() throws {
        let terminal = try longHistory()
        var pieces: [[UInt8]] = []
        try terminal.snapshot { pieces.append(Array($0)) }
        #expect(pieces.count > 1)
        #expect(pieces.dropLast().allSatisfy { $0.count == Terminal.pieceSizeBytes })
        #expect((1...Terminal.pieceSizeBytes).contains(pieces.last?.count ?? 0))
        let whole = Array(pieces.joined())
        #expect(whole == (try terminal.snapshot()))
        let restored = try Terminal(snapshot: whole, scrollbackLimitBytes: 10 << 20)
        #expect(try restored.lastLines(3) == terminal.lastLines(3))
    }

    @Test func replayPiecesRedrawATerminalAsTheyArrive() throws {
        let terminal = try longHistory()
        terminal.write("\u{1b}[5 q\u{1b}]2;par")
        let target = try makeTerminal(columns: 120, rows: 40, scrollback: 10 << 20)
        var sizes: [Int] = []
        var whole: [UInt8] = []
        try terminal.vtReplay(chunkSize: 4096) { piece in
            sizes.append(piece.count)
            whole += piece
            target.write(piece)
        }
        #expect(sizes.dropLast().allSatisfy { $0 == 4096 })
        #expect(whole == (try terminal.vtReplay()))
        #expect(try target.allText() == terminal.allText())
        terminal.write("tial\u{07}")
        target.write("tial\u{07}")
        #expect(target.title == "partial")
    }

    @Test func aPieceSizeBelowOneIsRefused() throws {
        let terminal = try makeTerminal()
        #expect(throws: TerminalError.invalidArgument("chunkSize")) { try terminal.snapshot(chunkSize: 0) { _ in } }
        #expect(throws: TerminalError.invalidArgument("chunkSize")) { try terminal.vtReplay(chunkSize: -1) { _ in } }
    }

    @Test func anUnavailableEncodingHandsOverNothing() throws {
        let terminal = try makeTerminal()
        terminal.write("\u{1b}]2;" + String(repeating: "a", count: Terminal.continuationLimitBytes + 10))
        var handed = 0
        #expect(throws: TerminalError.snapshotUnavailable) { try terminal.snapshot { handed += $0.count } }
        #expect(throws: TerminalError.snapshotUnavailable) { try terminal.vtReplay { handed += $0.count } }
        #expect(handed == 0)
    }

    @Test func writingTheTerminalFromAPieceHandlerTraps() async {
        await #expect(processExitsWith: .failure) {
            let terminal = try makeTerminal()
            try terminal.snapshot { _ in terminal.write("x") }
        }
    }
}
