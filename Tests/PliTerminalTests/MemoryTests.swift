import Darwin
import GhosttyVt
import Testing
@testable import PliTerminal

final class CountingAllocator {
    struct Counts {
        var allocations = 0
        var frees = 0
        var liveBytes = 0
    }

    let counts: UnsafeMutablePointer<Counts>
    private let vtable: UnsafeMutablePointer<GhosttyAllocatorVtable>
    private let storage: UnsafeMutablePointer<GhosttyAllocator>

    var allocator: UnsafePointer<GhosttyAllocator> { UnsafePointer(storage) }

    init() {
        counts = .allocate(capacity: 1)
        counts.initialize(to: Counts())
        var table = GhosttyAllocatorVtable()
        table.alloc = { context, length, alignment, _ in
            guard let context else { return nil }
            var memory: UnsafeMutableRawPointer?
            let boundary = max(1 << Int(alignment), MemoryLayout<UnsafeRawPointer>.size)
            guard posix_memalign(&memory, boundary, max(length, 1)) == 0, let memory else { return nil }
            let counts = context.assumingMemoryBound(to: Counts.self)
            counts.pointee.allocations += 1
            counts.pointee.liveBytes += length
            return memory
        }
        table.free = { context, memory, length, _, _ in
            guard let context, let memory else { return }
            let counts = context.assumingMemoryBound(to: Counts.self)
            counts.pointee.frees += 1
            counts.pointee.liveBytes -= length
            Darwin.free(memory)
        }
        vtable = .allocate(capacity: 1)
        vtable.initialize(to: table)
        storage = .allocate(capacity: 1)
        storage.initialize(to: GhosttyAllocator(ctx: UnsafeMutableRawPointer(counts), vtable: vtable))
    }

    deinit {
        storage.deallocate()
        vtable.deallocate()
        counts.deallocate()
    }
}

// The address and thread sanitizers hold freed memory back, so footprint cannot stay flat under them.
let sanitizerIsLoaded = ["__asan_init", "__tsan_init"].contains { (symbol: String) in
    dlsym(UnsafeMutableRawPointer(bitPattern: -2), symbol) != nil
}

func physicalFootprint() -> Int {
    var usage = rusage_info_v4()
    let result = withUnsafeMutablePointer(to: &usage) { pointer in
        pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
            proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0)
        }
    }
    return result == 0 ? Int(usage.ri_phys_footprint) : 0
}

private func compressibleHistory() throws -> Terminal {
    let terminal = try makeTerminal(columns: 120, rows: 40, scrollback: 8 << 20)
    for index in 0..<40_000 { terminal.write("history \(index) with some repeated text text text text\r\n") }
    return terminal
}

private func exercise(_ terminal: Terminal) throws {
    var replies = 0
    terminal.onWritePTY = { replies += $0.count }
    terminal.onProgramStatus = { _ in }
    terminal.onTitleChange = { _ in }
    terminal.onBell = {}
    terminal.write("\u{1b}]7501;?\u{07}\u{1b}]2;leaf\u{07}hello\u{07}\r\n\u{1b}[1;31mworld\u{1b}[0m")
    _ = try terminal.screenText()
    _ = try terminal.lastLines(2)
    try terminal.selectAll()
    _ = try terminal.selectionText()
    _ = try terminal.encodePaste("paste")
}

@Suite(.serialized) struct MemoryTests {
    @Test func everyCAllocationIsFreedOnce() throws {
        let counter = CountingAllocator()
        do {
            let terminal = try Terminal(columns: 80, rows: 24, scrollbackLimitBytes: 1 << 20, allocator: counter.allocator)
            try exercise(terminal)
            let snapshot = try terminal.snapshot()
            let restored = try Terminal(snapshot: snapshot, scrollbackLimitBytes: 1 << 20, allocator: counter.allocator)
            try exercise(restored)
            _ = try restored.vtReplay()
            let keys = try KeyEncoder(allocator: counter.allocator)
            _ = try keys.encode(KeyEvent(key: .a, text: "a"), for: restored)
            let mouse = try MouseEncoder(allocator: counter.allocator)
            let geometry = MouseGeometry(screenWidth: 640, screenHeight: 384, cellWidth: 8, cellHeight: 16)
            _ = try mouse.encode(MouseEvent(action: .press, button: .left, x: 4, y: 4), geometry: geometry, for: restored)
            let render = try RenderState(allocator: counter.allocator)
            try render.update(from: restored)
            try render.forEachRow { row in row.forEachCell { _ in } }
            #expect(counter.counts.pointee.allocations > 0)
        }
        #expect(counter.counts.pointee.allocations == counter.counts.pointee.frees)
        #expect(counter.counts.pointee.liveBytes == 0)
    }

    @Test func failedRestoreFreesWhatItBuilt() throws {
        let counter = CountingAllocator()
        let snapshot = try makeTerminal().snapshot()
        #expect(throws: TerminalError.invalidSnapshot) {
            _ = try Terminal(snapshot: snapshot + [7], scrollbackLimitBytes: 0, allocator: counter.allocator)
        }
        #expect(throws: TerminalError.invalidSnapshot) {
            _ = try Terminal(snapshot: snapshot.dropLast(3), scrollbackLimitBytes: 0, allocator: counter.allocator)
        }
        #expect(counter.counts.pointee.allocations == counter.counts.pointee.frees)
        #expect(counter.counts.pointee.liveBytes == 0)
    }

    @Test(.disabled(if: sanitizerIsLoaded))
    func tenThousandTerminalsLeaveMemoryFlat() throws {
        for _ in 0..<200 { try exercise(try makeTerminal(columns: 80, rows: 24)) }
        let before = physicalFootprint()
        for _ in 0..<10_000 {
            let terminal = try makeTerminal(columns: 80, rows: 24)
            try exercise(terminal)
            let render = try RenderState()
            try render.update(from: terminal)
            _ = try KeyEncoder().encode(KeyEvent(key: .enter), for: terminal)
        }
        let after = physicalFootprint()
        #expect(before > 0)
        #expect(after - before < 16 << 20, "footprint grew \(after - before) bytes")
    }

    @Test func scrollbackCapHoldsWhenFiftyMebibytesArrive() throws {
        let cap = 10 << 20
        let terminal = try makeTerminal(columns: 120, rows: 40, scrollback: cap)
        var chunk: [UInt8] = []
        var line = 0
        while chunk.count < 1 << 20 {
            chunk += bytes("\u{1b}[32m\(line)\u{1b}[0m 0123456789abcdefghijklmnopqrstuvwxyz 0123456789abcdefghijklmnopqrstuvwxyz\r\n")
            line += 1
        }
        var fed = 0
        while fed < 50 << 20 {
            terminal.write(chunk)
            fed += chunk.count
        }
        terminal.write("last line")
        let usage = terminal.memoryUsage
        #expect(usage.residentBytes > 0)
        #expect(usage.residentBytes <= cap + (1 << 20), "resident \(usage.residentBytes)")
        #expect(terminal.scrollbackLimitBytes == cap)
        #expect(try terminal.lastLines(1) == "last line")
        #expect(terminal.scrollbar.total < 50_000)
    }

    @Test func anUnfinishedImageCommandBuffersAtMostTheApcLimit() throws {
        let counter = CountingAllocator()
        do {
            let terminal = try Terminal(columns: 120, rows: 40, scrollbackLimitBytes: 10 << 20, allocator: counter.allocator)
            let chunk = [UInt8](repeating: UInt8(ascii: "A"), count: 1 << 20)
            let before = counter.counts.pointee.liveBytes
            terminal.write("\u{1b}_Ga=t,f=32,s=4000,v=4000;")
            for _ in 0..<60 { terminal.write(chunk) }
            let growth = counter.counts.pointee.liveBytes - before
            #expect(growth < 1 << 20, "an unterminated APC holds \(growth) bytes")
            #expect(throws: TerminalError.snapshotUnavailable) { _ = try terminal.snapshot() }
            terminal.write("\u{1b}\\after")
            #expect(try terminal.screenText() == "after")
            #expect(try !terminal.snapshot().isEmpty)
        }
        // The terminal frees through the allocator, so the allocator must outlive it.
        #expect(counter.counts.pointee.liveBytes == 0)
    }

    // libghostty-vt keeps its continuation tracker at the largest size a sequence needed, so one
    // long sequence that crosses writes would cost every terminal that much for good.
    @Test func aLongSequenceAcrossWritesLeavesNoTrackingMemoryOnceItEnds() throws {
        let counter = CountingAllocator()
        do {
            let terminal = try Terminal(columns: 80, rows: 24, scrollbackLimitBytes: 1 << 20, allocator: counter.allocator)
            terminal.write("warm up\r\n")
            let before = counter.counts.pointee.liveBytes
            let sequence = bytes("\u{1b}P" + String(repeating: "d", count: 60_000))
            for start in stride(from: 0, to: sequence.count, by: 1024) {
                terminal.write(sequence[start ..< min(start + 1024, sequence.count)])
            }
            #expect(counter.counts.pointee.liveBytes - before > 32 << 10)
            terminal.write("\u{1b}\\after")
            let growth = counter.counts.pointee.liveBytes - before
            #expect(growth < 8 << 10, "the ended sequence still holds \(growth) bytes")
            #expect(try terminal.screenText().hasSuffix("after"))

            terminal.write("\u{1b}]2;par")
            let restored = try Terminal(snapshot: try terminal.snapshot(), scrollbackLimitBytes: 1 << 20)
            restored.write("tial\u{07}")
            #expect(restored.title == "partial")
        }
        #expect(counter.counts.pointee.liveBytes == 0)
    }

    @Test func aRestoredTerminalGivesBackTheSequenceItWasRestoredInside() throws {
        let source = try makeTerminal()
        let sequence = bytes("\u{1b}P" + String(repeating: "d", count: 60_000))
        for start in stride(from: 0, to: sequence.count, by: 1024) {
            source.write(sequence[start ..< min(start + 1024, sequence.count)])
        }
        let snapshot = try source.snapshot()
        let counter = CountingAllocator()
        do {
            let restored = try Terminal(snapshot: snapshot, scrollbackLimitBytes: 1 << 20, allocator: counter.allocator)
            let before = counter.counts.pointee.liveBytes
            restored.write("\u{1b}\\after")
            #expect(try restored.screenText() == "after")
            #expect(before - counter.counts.pointee.liveBytes > 50_000)
        }
        #expect(counter.counts.pointee.liveBytes == 0)
    }

    @Test func zeroCapKeepsNoHistory() throws {
        let terminal = try makeTerminal(columns: 20, rows: 4, scrollback: 0)
        for index in 0..<10_000 { terminal.write("line \(index)\r\n") }
        #expect(terminal.scrollbar.total <= 4 + 300)
        #expect(try terminal.lastLines(1) == "line 9999")
    }

    // A replay or a copy over history reads its pages back out of compression, so a caller that
    // restarts its idle delay on the token must see it move.
    @Test func readingCompressedHistoryBackMovesTheActivityToken() throws {
        let terminal = try compressibleHistory()
        guard terminal.memoryUsage.isCompressionSupported else { return }
        #expect(try terminal.compressScrollback(.full) == .complete)
        let compressed = terminal.memoryUsage.compressedPages
        #expect(compressed > 0)
        let settled = terminal.compressionActivity
        _ = try terminal.snapshot()
        _ = try terminal.lastLines(1)
        _ = try terminal.screenText()
        #expect(terminal.compressionActivity == settled)

        _ = try terminal.vtReplay()
        #expect(terminal.memoryUsage.compressedPages < compressed)
        let replayed = terminal.compressionActivity
        #expect(replayed != settled)
        #expect(terminal.compressionActivity == replayed)

        #expect(try terminal.compressScrollback(.full) == .complete)
        let recompressed = terminal.compressionActivity
        #expect(terminal.compressionActivity == recompressed)
        #expect(try terminal.selectAll())
        _ = try terminal.selectionText()
        #expect(terminal.compressionActivity != recompressed)
    }

    // libghostty-vt says a complete result needs nothing more until the token changes, so a
    // caller may keep the token it read before compressing rather than one read after.
    @Test func aTokenReadBeforeCompressingMovesWhenAReplayUndoesTheCompression() throws {
        let terminal = try compressibleHistory()
        guard terminal.memoryUsage.isCompressionSupported else { return }
        let compressedFor = terminal.compressionActivity
        #expect(try terminal.compressScrollback(.full) == .complete)
        let compressed = terminal.memoryUsage.compressedPages
        #expect(compressed > 0)
        _ = try terminal.vtReplay()
        #expect(terminal.memoryUsage.compressedPages < compressed)
        #expect(terminal.compressionActivity != compressedFor)
    }

    // A pass can end complete with pages that a read between its steps brought out still left
    // uncompressed, so the read must move the token read before the pass.
    @Test func aReadBetweenIncrementalStepsMovesTheTokenReadBeforeThem() throws {
        let terminal = try compressibleHistory()
        guard terminal.memoryUsage.isCompressionSupported else { return }
        let compressedFor = terminal.compressionActivity
        var steps = 0
        while terminal.memoryUsage.compressedPages < 2, steps < 1_000 {
            #expect(try terminal.compressScrollback(.incremental) == .pending)
            steps += 1
        }
        #expect(terminal.compressionActivity == compressedFor)
        let partial = terminal.memoryUsage.compressedPages
        #expect(try terminal.selectAll())
        _ = try terminal.selectionText()
        #expect(terminal.memoryUsage.compressedPages < partial)
        while try terminal.compressScrollback(.incremental) == .pending, steps < 10_000 { steps += 1 }
        #expect(steps < 10_000)
        #expect(terminal.compressionActivity != compressedFor)
    }

    @Test func compressionShrinksIdleHistory() throws {
        let terminal = try makeTerminal(columns: 120, rows: 40, scrollback: 8 << 20)
        let start = terminal.compressionActivity
        for index in 0..<40_000 { terminal.write("history \(index) with some repeated text text text text\r\n") }
        #expect(terminal.compressionActivity != start)
        let before = terminal.memoryUsage
        let result = try terminal.compressScrollback(.full)
        let after = terminal.memoryUsage
        if before.isCompressionSupported {
            #expect(result == .complete)
            #expect(after.compressedPages > 0)
            #expect(after.residentBytes < before.residentBytes)
        } else {
            #expect(result == .unsupported)
        }
        #expect(try terminal.lastLines(1) == "history 39999 with some repeated text text text text")
        var steps = 0
        while try terminal.compressScrollback(.incremental) == .pending, steps < 10_000 { steps += 1 }
        #expect(steps < 10_000)
    }
}

#if DEBUG
@Suite struct ThreadConfinementTests {
    @Test func sameThreadMayReenter() {
        let confinement = ThreadConfinement()
        #expect(confinement.enter())
        #expect(confinement.enter())
        confinement.leave()
        confinement.leave()
    }

    @Test func secondThreadIsRefusedWhileTheFirstIsInside() throws {
        let confinement = ThreadConfinement()
        #expect(confinement.enter())
        #expect(!runOnAnotherThread { confinement.enter() })
        confinement.leave()
        #expect(runOnAnotherThread {
            let entered = confinement.enter()
            confinement.leave()
            return entered
        })
        #expect(confinement.enter())
        confinement.leave()
    }

    private func runOnAnotherThread(_ body: @escaping @Sendable () -> Bool) -> Bool {
        final class Result: @unchecked Sendable {
            // @unchecked: written by the thread before pthread_join returns, read after.
            var value = false
            let body: @Sendable () -> Bool
            init(_ body: @escaping @Sendable () -> Bool) { self.body = body }
        }
        let result = Result(body)
        var thread: pthread_t?
        let context = Unmanaged.passRetained(result).toOpaque()
        let created = pthread_create(&thread, nil, { context in
            let result = Unmanaged<Result>.fromOpaque(context).takeRetainedValue()
            result.value = result.body()
            return nil
        }, context)
        guard created == 0, let thread else {
            Unmanaged<Result>.fromOpaque(context).release()
            return false
        }
        pthread_join(thread, nil)
        return result.value
    }
}
#endif
