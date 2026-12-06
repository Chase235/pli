import PliProtocol
import PliTerminal
@testable import PliUI
import Testing

@MainActor @Suite struct MirrorTests {
    private func pieces(_ text: String, format: SnapshotFormat = .vtReplay, offset: UInt64, chunk: Int = 3) -> [SnapshotPiece] {
        SnapshotChunks(format: format, offset: offset, data: Array(text.utf8), chunkSize: chunk).map {
            SnapshotPiece(format: $0.format, offset: $0.offset, index: $0.index, isLast: $0.isLast, data: Array($0.data))
        }
    }

    private func feed(_ mirror: Mirror, _ pieces: [SnapshotPiece]) throws -> [Mirror.Outcome] {
        let size = try gridSize(20, 4, cell: (8, 15))
        return pieces.map { mirror.receive($0, size: size) }
    }

    @Test func aReplayInChunksBecomesTheScreenOnlyWhenComplete() throws {
        let mirror = Mirror(scrollbackBytes: 1 << 20)
        let outcomes = try feed(mirror, pieces("hello\r\nworld", offset: 12))
        #expect(outcomes.dropLast().allSatisfy { $0 == .none })
        #expect(outcomes.last == .replaced)
        #expect(try mirror.terminal?.screenText() == "hello\nworld")
        #expect(mirror.terminal?.columns == 20)
        #expect(mirror.offset == 12)
    }

    @Test func outputAtTheOffsetDrawsAndOverlapIsSkipped() throws {
        let mirror = Mirror(scrollbackBytes: 1 << 20)
        _ = try feed(mirror, pieces("ab", offset: 2))
        #expect(mirror.receive(output: Array("cd".utf8), at: 2) == .updated)
        #expect(mirror.receive(output: Array("cdef".utf8), at: 2) == .updated)
        #expect(mirror.receive(output: Array("de".utf8), at: 3) == .none)
        #expect(try mirror.terminal?.screenText() == "abcdef")
        #expect(mirror.offset == 6)
    }

    @Test func aGapInOutputAsksForAFreshAttach() throws {
        let mirror = Mirror(scrollbackBytes: 1 << 20)
        _ = try feed(mirror, pieces("ab", offset: 2))
        #expect(mirror.receive(output: Array("zz".utf8), at: 9) == .needsAttach(.outputGap(expected: 2, received: 9)))
    }

    @Test func outputBeforeTheFirstSnapshotIsIgnored() throws {
        let mirror = Mirror(scrollbackBytes: 1 << 20)
        #expect(mirror.receive(output: Array("early".utf8), at: 0) == .none)
        #expect(mirror.terminal == nil)
    }

    @Test func aResyncKeepsTheOldScreenUntilTheNextSnapshotLands() throws {
        let mirror = Mirror(scrollbackBytes: 1 << 20)
        _ = try feed(mirror, pieces("old", offset: 3))
        let old = mirror.terminal
        mirror.resync()
        #expect(mirror.receive(output: Array("lost".utf8), at: 3) == .none)
        #expect(mirror.terminal === old)
        let outcomes = try feed(mirror, pieces("new", offset: 100))
        #expect(outcomes.last == .replaced)
        #expect(mirror.terminal !== old)
        #expect(try mirror.terminal?.screenText() == "new")
        #expect(mirror.offset == 100)
    }

    @Test func anOutOfOrderChunkAsksForAFreshAttach() throws {
        let mirror = Mirror(scrollbackBytes: 1 << 20)
        var chunks = pieces("abcdefgh", offset: 8, chunk: 2)
        chunks.swapAt(1, 2)
        let outcomes = try feed(mirror, chunks)
        #expect(outcomes.contains(.needsAttach(.snapshot(.outOfOrder(expected: 1, received: 2)))))
    }

    @Test func aGhosttySnapshotIsAssembledAndRestored() throws {
        let source = try Terminal(columns: 20, rows: 4, scrollbackLimitBytes: 1 << 20)
        source.write("restored\u{1b}[?2004h")
        let bytes = try source.snapshot()
        let chunks = SnapshotChunks(format: .ghosttySnapshot, offset: 50, data: bytes, chunkSize: 100).map {
            SnapshotPiece(format: $0.format, offset: $0.offset, index: $0.index, isLast: $0.isLast, data: Array($0.data))
        }
        let mirror = Mirror(scrollbackBytes: 1 << 20)
        #expect(try feed(mirror, chunks).last == .replaced)
        #expect(try mirror.terminal?.screenText() == "restored")
        #expect(mirror.terminal?.isEnabled(.bracketedPaste) == true)
    }

    @Test func anUnreadableGhosttySnapshotAsksForAFreshAttach() throws {
        let mirror = Mirror(scrollbackBytes: 1 << 20)
        let outcome = mirror.receive(SnapshotPiece(format: .ghosttySnapshot, offset: 1, index: 0, isLast: true, data: [1, 2, 3]), size: try gridSize(20, 4))
        #expect(outcome == .needsAttach(.unreadableSnapshot))
    }

    @Test func anOversizedGhosttySnapshotIsRefused() throws {
        let mirror = Mirror(scrollbackBytes: 1 << 20, maxSnapshotBytes: 8)
        let first = SnapshotPiece(format: .ghosttySnapshot, offset: 1, index: 0, isLast: false, data: [UInt8](repeating: 0, count: 6))
        let second = SnapshotPiece(format: .ghosttySnapshot, offset: 1, index: 1, isLast: true, data: [UInt8](repeating: 0, count: 6))
        let size = try gridSize(20, 4)
        #expect(mirror.receive(first, size: size) == .none)
        #expect(mirror.receive(second, size: size) == .needsAttach(.snapshotTooLarge))
    }

    @Test func aScreenRestoredInsideAnUpdateKeepsItsHoldWhenItTakesTheLeafsGrid() throws {
        let mirror = Mirror(scrollbackBytes: 1 << 20)
        var holds: [Bool] = []
        mirror.onRenderHold = { holds.append($0) }
        _ = try feed(mirror, pieces("b$ \u{1b}[?2026hhalf", offset: 15))
        #expect(mirror.terminal?.isEnabled(.synchronizedOutput) == true)
        try mirror.fit(to: try gridSize(30, 6, cell: (8, 15)))
        #expect(mirror.terminal?.columns == 30)
        #expect(mirror.terminal?.isEnabled(.synchronizedOutput) == true)
        #expect(holds.isEmpty)
        _ = mirror.receive(output: Array(" rest\u{1b}[?2026l".utf8), at: 15)
        #expect(holds == [false])
        #expect(try mirror.terminal?.screenText() == "b$ half rest")
    }

    @Test func aScreenRestoredOutsideAnUpdateFitsTheLeafsGridAsAResizeDoes() throws {
        let mirror = Mirror(scrollbackBytes: 1 << 20)
        var holds: [Bool] = []
        mirror.onRenderHold = { holds.append($0) }
        _ = try feed(mirror, pieces("b$ ", offset: 3))
        try mirror.fit(to: try gridSize(30, 6, cell: (8, 15)))
        #expect(mirror.terminal?.columns == 30)
        #expect(mirror.terminal?.isEnabled(.synchronizedOutput) == false)
        _ = mirror.receive(output: Array("\u{1b}[?2026h".utf8), at: 3)
        #expect(holds == [true])
    }

    @Test func theNewScreenGetsTheWantedSizeAndItsHandlers() throws {
        let mirror = Mirror(scrollbackBytes: 1 << 20)
        var holds: [Bool] = []
        mirror.onRenderHold = { holds.append($0) }
        _ = try feed(mirror, pieces("x", offset: 1))
        try mirror.resize(to: try gridSize(30, 6, cell: (8, 15)))
        #expect(mirror.terminal?.columns == 30)
        _ = mirror.receive(output: Array("\u{1b}[?2026h".utf8), at: 1)
        #expect(holds == [true])
    }
}
