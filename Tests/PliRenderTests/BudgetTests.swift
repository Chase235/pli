import Darwin
import Foundation
import PliRender
import Testing

#if DEBUG
private let optimized = false
#else
private let optimized = true
#endif

private func threadCPUNanoseconds() -> UInt64 {
    clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
}

private func median(_ values: [UInt64]) -> UInt64 {
    let sorted = values.sorted()
    return sorted.isEmpty ? 0 : sorted[sorted.count / 2]
}

/// Deterministic mixed text: letters, digits, punctuation and a few color runs per row.
private func screen(columns: Int, rows: Int, seed: UInt64) -> String {
    let alphabet = Array("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789(){}[]<>=+-*/.,;:'\"_|#")
    var state = seed &* 6364136223846793005 &+ 1442695040888963407
    var out = "\u{1b}[H"
    for row in 0..<rows {
        for column in 0..<columns {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            if column % 40 == 0 { out += "\u{1b}[3\(Int(state >> 61) + 1)m" }
            out.append(alphabet[Int((state >> 33) % UInt64(alphabet.count))])
        }
        out += "\u{1b}[0m"
        if row < rows - 1 { out += "\r\n" }
    }
    return out
}

private func mallocBytesInUse() -> Int {
    var stats = malloc_statistics_t()
    malloc_zone_statistics(nil, &stats)
    return stats.size_in_use
}

@Suite(.serialized) struct BudgetTests {
    @Test(.enabled(if: optimized, "timing runs only in release builds"))
    func aFullFrameOfChangingTextBuildsAndEncodesInUnderTwoMilliseconds() throws {
        let f = try Fixture(columns: 200, rows: 60, scale: 2, padding: 4)
        let screens = (0..<4).map { screen(columns: 200, rows: 60, seed: UInt64($0)) }
        f.terminal.write("\u{1b}[?25l")
        for index in 0..<8 {
            f.terminal.write(screens[index % screens.count])
            _ = try f.leaf.renderSettled()
        }
        var samples: [UInt64] = []
        for index in 0..<60 {
            f.terminal.write(screens[index % screens.count])
            let start = threadCPUNanoseconds()
            _ = try f.leaf.renderSettled()
            samples.append(threadCPUNanoseconds() - start)
            #expect(f.leaf.lastFrame.rowsRebuilt == 60)
        }
        let typical = median(samples)
        print("full 200x60 frame: median \(Double(typical) / 1000) us of CPU")
        #expect(typical < 2_000_000)
    }

    @Test(.enabled(if: optimized, "timing runs only in release builds"))
    func aOneRowChangeBuildsAndEncodesInUnderTwoTenthsOfAMillisecond() throws {
        let f = try Fixture(columns: 200, rows: 60, scale: 2, padding: 4)
        f.terminal.write("\u{1b}[?25l" + screen(columns: 200, rows: 60, seed: 9) + "\u{1b}[30;1H")
        _ = try f.leaf.renderSettled()
        var samples: [UInt64] = []
        for index in 0..<200 {
            f.terminal.write("\u{1b}[30;\(index % 200 + 1)H\(index % 10)")
            let start = threadCPUNanoseconds()
            _ = try f.leaf.renderSettled()
            let elapsed = threadCPUNanoseconds() - start
            if index >= 20 { samples.append(elapsed) }
            #expect(f.leaf.lastFrame.rowsRebuilt == 1)
        }
        let typical = median(samples)
        print("one-row change: median \(Double(typical) / 1000) us of CPU")
        #expect(typical < 200_000)
    }

    @Test func aThousandRendersDoNotLeak() throws {
        let f = try Fixture(columns: 80, rows: 24, scale: 2)
        let screens = (0..<4).map { screen(columns: 80, rows: 24, seed: UInt64(100 + $0)) }
        f.terminal.write("\u{1b}[?25l")
        func cycle(_ index: Int) throws {
            f.terminal.write(screens[index % screens.count])
            f.leaf.isActive = index % 3 != 0
            _ = try f.leaf.renderSettled()
        }
        for index in 0..<100 { try cycle(index) }
        // The heap count is process wide and other suites run alongside. A leak grows every
        // window, so the smallest window is the one to judge.
        var growth: [Int] = []
        for window in 0..<3 {
            let before = mallocBytesInUse()
            for index in 0..<1000 { try cycle(100 + window * 1000 + index) }
            growth.append(mallocBytesInUse() - before)
        }
        let least = growth.min() ?? 0
        print("heap growth over 1,000 renders: \(least) bytes, the least of \(growth)")
        #expect(least < 256 * 1024)
        #expect(f.leaf.lastFrame.drew)
    }
}
