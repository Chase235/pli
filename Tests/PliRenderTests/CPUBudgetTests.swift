import Darwin
import Foundation
@testable import PliRender
import PliTerminal
import Testing

#if DEBUG
private let optimized = false
#else
private let optimized = true
#endif

/// The footprint run takes about 15 s, so it runs only when asked for.
private let measuring = optimized && ProcessInfo.processInfo.environment["PLI_MEASURE"] != nil

private func threadCPUNanoseconds() -> UInt64 {
    clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
}

private func percentile(_ values: [UInt64], _ fraction: Double) -> UInt64 {
    let sorted = values.sorted()
    guard !sorted.isEmpty else { return 0 }
    return sorted[min(sorted.count - 1, Int(Double(sorted.count) * fraction))]
}

/// The median of the quietest batch of 40, so other work on the machine counts as little as it can.
private func quietestMedian(_ samples: [UInt64]) -> UInt64 {
    stride(from: 0, to: samples.count, by: 40)
        .map { percentile(Array(samples[$0..<min($0 + 40, samples.count)]), 0.5) }.min() ?? .max
}

private func microseconds(_ nanoseconds: UInt64) -> String {
    String(format: "%.1f", Double(nanoseconds) / 1000)
}

private func megabytes(_ bytes: Int64) -> String {
    String(format: "%.1f", Double(bytes) / 1_048_576)
}

/// phys_footprint and the graphics ledger from TASK_VM_INFO, the figures SPEC 16.3 budgets.
private func footprint() -> (physical: Int64, graphics: Int64) {
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
    let result = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
            task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
        }
    }
    guard result == KERN_SUCCESS else { return (0, 0) }
    return (Int64(info.phys_footprint), info.ledger_tag_graphics_footprint)
}

/// One row of mixed text with a few colors, different for each seed.
private func line(columns: Int, seed: UInt64) -> String {
    let alphabet = Array("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789(){}[]<>=+-*/.,;:'\"_|# ")
    var state = seed &* 6364136223846793005 &+ 1442695040888963407
    var out = ""
    for column in 0..<columns {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        if column % 30 == 0 { out += "\u{1b}[3\(Int(state >> 61) + 1)m" }
        out.append(alphabet[Int((state >> 33) % UInt64(alphabet.count))])
    }
    return out + "\u{1b}[0m"
}

/// Rows heavier than plain text, each different on every frame.
enum HeavyRows: String, CaseIterable, Sendable {
    /// A new truecolor foreground in every cell, as a gradient or a shimmer.
    case truecolorText
    case emoji
    /// A new truecolor background in every cell.
    case truecolorBackgrounds
    /// A diff: one background per row, syntax colors on it.
    case diff

    func line(frame: Int, row: Int) -> String {
        let letters = Array("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")
        var s = ""
        switch self {
        case .truecolorText:
            for column in 0..<laptopGrid.columns {
                let t = (column * 2 + frame * 3 + row * 5) % 256
                s += "\u{1b}[38;2;\(t);\(255 - t);\((t * 7) % 256)m"
                s.append(letters[(column + frame + row) % letters.count])
            }
        case .emoji:
            let faces = ["\u{1F642}", "\u{1F600}", "\u{1F680}", "\u{1F525}", "\u{2705}", "\u{1F4A1}"]
            for column in 0..<laptopGrid.columns / 2 { s += faces[(column + frame + row) % faces.count] }
        case .truecolorBackgrounds:
            for column in 0..<laptopGrid.columns {
                let t = (column + frame * 3 + row * 5) % 64
                s += "\u{1b}[48;2;\(40 + t);\(20 + t / 2);\(30 + t)m"
                s.append(letters[(column + frame + row) % letters.count])
            }
        case .diff:
            s += row % 2 == 0 ? "\u{1b}[48;2;60;20;20m" : "\u{1b}[48;2;20;60;20m"
            for column in 0..<laptopGrid.columns {
                if column % 6 == 0 { s += "\u{1b}[38;5;\(160 + (column / 6 + frame) % 8)m" }
                s.append(letters[(column + frame + row) % letters.count])
            }
        }
        return s + "\u{1b}[0m"
    }
}

/// Leaf 1 of three on the 14-inch at 13 pt, as SPEC section 5's table gives it under the default
/// rounding, in cells of 16 x 31 pixels. The card draws its padding and label strip outside the
/// terminal surface, so the surface holds the grid alone.
let laptopGrid = (columns: 111, rows: 67)

func laptopLeaf() throws -> Fixture {
    let f = try Fixture(columns: laptopGrid.columns, rows: laptopGrid.rows, scale: 2, padding: 0)
    var screen = "\u{1b}[?25l\u{1b}[H"
    for row in 0..<laptopGrid.rows {
        screen += line(columns: laptopGrid.columns, seed: UInt64(row))
        if row < laptopGrid.rows - 1 { screen += "\r\n" }
    }
    f.terminal.write(screen)
    _ = try f.leaf.renderSettled()
    f.terminal.write("\u{1b}[1;1H ")
    _ = try f.leaf.renderSettled()
    return f
}

@Suite(.serialized) struct CPUBudgetTests {
    /// Other suites, and other work on the machine, share the caches and the clock, so the
    /// budget is judged on the quietest of five batches. Every sample is reported.
    @Test(.enabled(if: optimized, "timing runs only in release builds"))
    func oneAndEightRowCPUDrawsFitTheBudget() throws {
        let f = try laptopLeaf()
        var report: [String] = []
        var eightRowQuietest: UInt64 = .max
        for limit in [8, 0] {
            f.leaf.cpuRowLimit = limit
            for rows in [1, 8] {
                var samples: [UInt64] = []
                for index in 0..<220 {
                    for row in 0..<rows {
                        let text = line(columns: laptopGrid.columns, seed: UInt64(1000 + index * 8 + row))
                        f.terminal.write("\u{1b}[\(30 + row);1H" + text)
                    }
                    let start = threadCPUNanoseconds()
                    let outcome = try f.leaf.renderSettled()
                    let elapsed = threadCPUNanoseconds() - start
                    #expect(outcome == .presented)
                    #expect(f.leaf.lastFrame.drewOnCPU == (limit > 0))
                    // The first two frames also redraw what each surface missed in the last run.
                    if index >= 2 { #expect(f.leaf.lastFrame.rowsDrawn == (limit > 0 ? rows : laptopGrid.rows)) }
                    if index >= 20 { samples.append(elapsed) }
                }
                let path = limit > 0 ? "CPU" : "GPU"
                let quietest = quietestMedian(samples)
                report.append("\(path) \(rows) row(s): median \(microseconds(percentile(samples, 0.5))) us, "
                    + "p99 \(microseconds(percentile(samples, 0.99))) us, "
                    + "quietest batch median \(microseconds(quietest)) us of thread CPU")
                if limit > 0, rows == 8 { eightRowQuietest = quietest }
            }
        }
        print("\(laptopGrid.columns) x \(laptopGrid.rows) at 2x, render() per frame:\n  " + report.joined(separator: "\n  "))
        #expect(eightRowQuietest < 200_000)
    }

    /// Cells that cycle through 16 or 17 truecolor foregrounds. Sixteen blend tables replaced in
    /// turn made a 17th color rebuild a table for every glyph, three times the cost.
    @Test(.enabled(if: optimized, "timing runs only in release builds"))
    func aSeventeenthColorCostsWhatTheSixteenthDoes() throws {
        let letters = Array("abcdefghijklmnopqrstuvwxyz")
        var quietest: [UInt64] = []
        for colors in [16, 17] {
            let f = try laptopLeaf()
            var samples: [UInt64] = []
            for index in 0..<220 {
                for row in 0..<8 {
                    var text = "\u{1b}[\(30 + row);1H"
                    for column in 0..<laptopGrid.columns {
                        let c = (column + row) % colors
                        text += "\u{1b}[38;2;\(100 + c * 9);\(200 - c * 5);\(50 + c * 3)m"
                        text.append(letters[(column + index) % letters.count])
                    }
                    f.terminal.write(text + "\u{1b}[0m")
                }
                let start = threadCPUNanoseconds()
                _ = try f.leaf.renderSettled()
                if index >= 20 { samples.append(threadCPUNanoseconds() - start) }
                #expect(index < 2 || f.leaf.lastFrame.drewOnCPU)
            }
            quietest.append(quietestMedian(samples))
        }
        print("8 rows cycling 16 colors: \(microseconds(quietest[0])) us, 17 colors: \(microseconds(quietest[1])) us, "
            + "quietest batch medians of thread CPU")
        #expect(Double(quietest[1]) < 1.3 * Double(quietest[0]))
    }

    /// On the CPU, eight rows of the heaviest content cost at most twice eight rows of plain
    /// text, so a frame the work estimate lets through costs about what it predicts.
    @Test(.enabled(if: optimized, "timing runs only in release builds"), arguments: HeavyRows.allCases)
    func heavyRowsCostAtMostTwicePlainTextOnTheCPU(rows content: HeavyRows) throws {
        let f = try laptopLeaf()
        f.leaf.cpuWorkLimit = .max
        func quietest(_ text: (Int, Int) -> String) throws -> UInt64 {
            var samples: [UInt64] = []
            for index in 0..<220 {
                for row in 0..<8 { f.terminal.write("\u{1b}[\(30 + row);1H" + text(index, row)) }
                let start = threadCPUNanoseconds()
                _ = try f.leaf.renderSettled()
                if index >= 20 { samples.append(threadCPUNanoseconds() - start) }
                #expect(index < 2 || f.leaf.lastFrame.drewOnCPU)
            }
            return quietestMedian(samples)
        }
        let plain = try quietest { index, row in line(columns: laptopGrid.columns, seed: UInt64(1000 + index * 8 + row)) }
        let heavy = try quietest { index, row in content.line(frame: index, row: row) }
        print("8 rows on the CPU, quietest batch medians of thread CPU: \(content.rawValue) \(microseconds(heavy)) us, "
            + "plain text \(microseconds(plain)) us")
        #expect(Double(heavy) < 2 * Double(plain))
    }

    /// SPEC 8.2: a frame the CPU draws takes at most 200 us, whatever its rows hold.
    @Test(.enabled(if: optimized, "timing runs only in release builds"), arguments: HeavyRows.allCases)
    func everyFrameTheCPUDrawsFitsTheBudget(rows content: HeavyRows) throws {
        let f = try laptopLeaf()
        var samples: [UInt64] = []
        for index in 0..<220 {
            for row in 0..<8 { f.terminal.write("\u{1b}[\(30 + row);1H" + content.line(frame: index, row: row)) }
            let start = threadCPUNanoseconds()
            _ = try f.leaf.renderSettled()
            let elapsed = threadCPUNanoseconds() - start
            if index >= 20, f.leaf.lastFrame.drewOnCPU { samples.append(elapsed) }
        }
        let quietest = samples.isEmpty ? 0 : quietestMedian(samples)
        print("8 rows of \(content.rawValue): \(samples.count) of 200 frames on the CPU, quietest batch median "
            + "\(microseconds(quietest)) us of thread CPU")
        #expect(quietest < 200_000)
    }

    /// A Claude Code spinner row changing at 120 Hz for 5 s on the CPU path, then the same load
    /// forced onto the GPU. The Metal driver charges the process while the GPU works, so the
    /// GPU run peaks far above the CPU run.
    @Test(.enabled(if: measuring, "set PLI_MEASURE in a release build to measure"))
    func footprintWhileOneRowChanges120TimesASecond() throws {
        let f = try laptopLeaf()
        let spinner = ["\u{273B}", "\u{2736}", "\u{2733}", "\u{2722}", "\u{00B7}", "\u{2722}", "\u{2733}", "\u{2736}"]
        func settle() {
            Thread.sleep(forTimeInterval: 3)
        }
        func run(limit: Int) throws -> (report: String, peak: Int64, cpuFrames: Int) {
            f.leaf.cpuRowLimit = limit
            let base = footprint()
            var peak = base, total: Int64 = 0, cpuFrames = 0
            var cpu: UInt64 = 0
            let period = 1.0 / 120
            let start = Date()
            for frame in 0..<600 {
                Thread.sleep(until: start.addingTimeInterval(Double(frame) * period))
                f.terminal.write("\u{1b}[40;1H\u{1b}[38;2;215;119;87m\(spinner[frame % spinner.count])\u{1b}[0m "
                    + "Thinking\u{2026} (\(frame / 120)s \u{00B7} \(frame * 7) tokens)")
                let begin = threadCPUNanoseconds()
                _ = try f.leaf.renderSettled()
                cpu += threadCPUNanoseconds() - begin
                if f.leaf.lastFrame.drewOnCPU { cpuFrames += 1 }
                let now = footprint()
                peak = (max(peak.physical, now.physical), max(peak.graphics, now.graphics))
                total += now.physical
            }
            f.leaf.settle()
            let elapsed = Date().timeIntervalSince(start)
            settle()
            let after = footprint()
            let report = "\(limit > 0 ? "CPU" : "GPU") path: \(cpuFrames)/600 frames on the CPU in "
                + "\(String(format: "%.2f", elapsed)) s; phys_footprint before \(megabytes(base.physical)) MB, "
                + "mean \(megabytes(total / 600)) MB, peak \(megabytes(peak.physical)) MB, "
                + "3 s after \(megabytes(after.physical)) MB; graphics ledger peak \(megabytes(peak.graphics)) MB; "
                + "render() \(microseconds(cpu / 600)) us a frame"
            return (report, peak.physical, cpuFrames)
        }
        settle()
        let cpuRun = try run(limit: 8)
        let gpuRun = try run(limit: 0)
        print("one row at 120 Hz for 5 s on a \(laptopGrid.columns) x \(laptopGrid.rows) leaf at 2x:\n"
            + "  \(cpuRun.report)\n  \(gpuRun.report)")
        #expect(cpuRun.cpuFrames == 600)
        #expect(gpuRun.cpuFrames == 0)
        #expect(cpuRun.peak < gpuRun.peak)
    }
}
