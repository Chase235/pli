import PliProtocol
import PliTerminal
@testable import PliUI
import Testing

/// A mirror's history compresses once its output stops, one bounded step per turn, and nothing waits while none is due
/// (SPEC 16.3).
@MainActor @Suite struct MirrorCompactionTests {
    private let grid = try! gridSize(80, 24, cell: (8, 15))

    @MainActor private struct Rig {
        let mirror: Mirror
        let clock: ManualClock
        var end: UInt64 = 0
        mutating func write(lines: Range<Int>) throws {
            var bytes: [UInt8] = []
            for index in lines {
                bytes += Array("line \(index) of the flood, with some repeated text text text text\r\n".utf8)
                if bytes.count > 20_000 {
                    #expect(mirror.receive(output: bytes, at: end) == .updated)
                    end += UInt64(bytes.count)
                    bytes = []
                }
            }
            guard !bytes.isEmpty else { return }
            #expect(mirror.receive(output: bytes, at: end) == .updated)
            end += UInt64(bytes.count)
        }
    }

    private func rig(lines: Int = 10_000) throws -> Rig {
        let clock = ManualClock()
        let compactor = HistoryCompactor(timer: clock.timer, clock: { clock.now })
        let mirror = Mirror(scrollbackBytes: 10 << 20, compactor: compactor)
        var rig = Rig(mirror: mirror, clock: clock)
        let piece = SnapshotPiece(format: .vtReplay, offset: 0, index: 0, isLast: true, data: [])
        #expect(mirror.receive(piece, size: grid) == .replaced)
        try rig.write(lines: 0 ..< lines)
        return rig
    }

    private func resident(_ mirror: Mirror) -> Int { mirror.terminal?.memoryUsage.residentBytes ?? 0 }

    /// Fires wakes one at a time until none waits, and returns how many ran.
    @discardableResult
    private func settle(_ clock: ManualClock) -> Int {
        var fired = 0
        while clock.pending > 0, fired < 100_000 {
            clock.fireNext()
            fired += 1
        }
        return fired
    }

    @Test func aMirrorFedTenThousandLinesHoldsLessOnceItsOutputHasBeenQuiet() throws {
        let rig = try rig()
        let before = resident(rig.mirror)
        let text = try rig.mirror.terminal?.lastLines(10_000)
        #expect(before > 1 << 20)
        #expect(rig.clock.pending == 1)
        settle(rig.clock)
        #expect(resident(rig.mirror) < before / 2, "\(before) to \(resident(rig.mirror))")
        #expect(try rig.mirror.terminal?.lastLines(10_000) == text)
        #expect(rig.clock.pending == 0)
    }

    @Test func aViewportScrolledIntoHistoryReadsTheSameTextAfterwards() throws {
        let rig = try rig()
        let terminal = try #require(rig.mirror.terminal)
        try terminal.scrollViewport(.row(4_000))
        let bar = terminal.scrollbar
        let history = try terminal.lastLines(10_000)
        settle(rig.clock)
        #expect(terminal.memoryUsage.compressedPages > 0)
        #expect(terminal.scrollbar == bar)
        #expect(try terminal.lastLines(10_000) == history)
        try terminal.scrollViewport(.row(4_000))
        #expect(terminal.scrollbar.offset == 4_000)
    }

    @Test func theFirstWakeWaitsOutTheDelayAndEachStepAfterItTakesOneTurn() throws {
        let rig = try rig()
        let before = resident(rig.mirror)
        #expect(rig.clock.nextDelay == HistoryCompactor.delay)
        rig.clock.fireNext()
        #expect(rig.clock.pending == 1)
        #expect(rig.clock.nextDelay == 0)
        let first = resident(rig.mirror)
        #expect(first <= before)
        #expect(first > before / 2, "one step compressed \(before - first) of \(before) bytes")
        let steps = settle(rig.clock)
        #expect(steps > 2)
    }

    @Test func outputInsideTheDelayMovesTheCompressionLater() throws {
        var rig = try rig(lines: 2_000)
        rig.clock.advance(by: 1.5)
        let before = resident(rig.mirror)
        try rig.write(lines: 2_000 ..< 2_100)
        rig.clock.advance(by: 0.6)
        #expect(resident(rig.mirror) >= before)
        #expect(rig.clock.pending == 1)
        let wait = try #require(rig.clock.nextDelay)
        #expect(abs(wait - 1.4) < 0.001, "\(wait)")
        rig.clock.advance(by: 1.5)
        settle(rig.clock)
        #expect(resident(rig.mirror) < before)
    }

    @Test func nothingWaitsBeforeAnyOutputOrOnceTheHistoryIsCompressed() throws {
        let clock = ManualClock()
        let mirror = Mirror(scrollbackBytes: 10 << 20, compactor: HistoryCompactor(timer: clock.timer, clock: { clock.now }))
        #expect(clock.pending == 0)
        let piece = SnapshotPiece(format: .vtReplay, offset: 0, index: 0, isLast: true, data: [])
        _ = mirror.receive(piece, size: grid)
        #expect(mirror.receive(output: Array("one line\r\n".utf8), at: 0) == .updated)
        settle(clock)
        #expect(clock.pending == 0)
        clock.advance(by: 600)
        #expect(clock.pending == 0)
        #expect(mirror.receive(output: Array("one line\r\n".utf8), at: 0) == .none)
        #expect(clock.pending == 0)
    }

    @Test func aRestoredScreenCompressesItsOwnHistory() throws {
        let rig = try rig(lines: 3_000)
        let snapshot = try #require(rig.mirror.terminal).snapshot()
        settle(rig.clock)
        let clock = ManualClock()
        let mirror = Mirror(scrollbackBytes: 10 << 20, compactor: HistoryCompactor(timer: clock.timer, clock: { clock.now }))
        let piece = SnapshotPiece(format: .ghosttySnapshot, offset: 9, index: 0, isLast: true, data: snapshot)
        #expect(mirror.receive(piece, size: grid) == .replaced)
        #expect(clock.pending == 1)
        settle(clock)
        #expect(clock.pending == 0)
    }

    @Test func aDroppedMirrorLeavesNoWakeBehind() throws {
        let clock = ManualClock()
        var mirror: Mirror? = Mirror(scrollbackBytes: 10 << 20, compactor: HistoryCompactor(timer: clock.timer, clock: { clock.now }))
        let piece = SnapshotPiece(format: .vtReplay, offset: 0, index: 0, isLast: true, data: [])
        _ = mirror?.receive(piece, size: grid)
        _ = mirror?.receive(output: Array("text\r\n".utf8), at: 0)
        #expect(clock.pending == 1)
        mirror = nil
        #expect(clock.pending == 0)
    }
}
