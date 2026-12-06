import Foundation
import Testing
@testable import PliTerminal

private let benchmarksEnabled = ProcessInfo.processInfo.environment["PLI_BENCH"] != nil

private func seconds(_ duration: Duration) -> Double {
    Double(duration.components.seconds) + Double(duration.components.attoseconds) / 1e18
}

private func report(_ name: String, _ value: Double, _ unit: String) {
    print("BENCH \(name): \(String(format: "%.2f", value)) \(unit)")
}

private func feed(_ terminal: Terminal, pattern: [UInt8], total: Int) -> Double {
    var chunk: [UInt8] = []
    while chunk.count < 64 << 10 { chunk += pattern }
    let clock = ContinuousClock()
    var fed = 0
    let elapsed = clock.measure {
        while fed < total {
            terminal.write(chunk)
            fed += chunk.count
        }
    }
    return Double(fed) / seconds(elapsed) / 1_048_576
}

// Run with: PLI_BENCH=1 swift test -c release --filter BenchmarkTests
@Suite(.serialized, .enabled(if: benchmarksEnabled)) struct BenchmarkTests {
    @Test func writeThroughput() throws {
        let plain = bytes("plain output line with nothing special in it at all, just text\r\n")
        let styled = bytes("\u{1b}[1;32m+\u{1b}[0m \u{1b}[38;5;245mstyled\u{1b}[0m \u{1b}[48;2;30;30;30mline\u{1b}[0m text\r\n")
        var redraw: [UInt8] = bytes("\u{1b}[?2026h\u{1b}[H")
        for row in 1...40 {
            redraw += bytes("\u{1b}[\(row);1H\u{1b}[2K\u{1b}[38;5;\(row % 200)m● \u{1b}[0mrow \(row) of a full screen redraw\u{1b}[K")
        }
        redraw += bytes("\u{1b}[?2026l")
        for (name, pattern) in [("plain", plain), ("styled", styled), ("tui redraw", redraw)] {
            let terminal = try makeTerminal(columns: 120, rows: 40, scrollback: 10 << 20)
            report("write \(name)", feed(terminal, pattern: pattern, total: 128 << 20), "MiB/s")
        }
    }

    @Test func renderStateFrames() throws {
        let terminal = try makeTerminal(columns: 200, rows: 60, scrollback: 0)
        var screen: [UInt8] = []
        for row in 0..<60 {
            screen += bytes("\u{1b}[\(row + 1);1H")
            for column in 0..<40 { screen += bytes("\u{1b}[38;5;\((row + column) % 256)mabcd\u{1b}[0m ") }
        }
        let state = try RenderState()
        let clock = ContinuousClock()
        var cells = 0
        let frames = 500
        var full = Duration.zero
        for _ in 0..<frames {
            terminal.write(screen)
            try terminal.resize(columns: 200, rows: 60, cellWidthPixels: 8, cellHeightPixels: 16)
            full += try clock.measure {
                try state.update(from: terminal)
                try state.forEachRow { row in row.forEachCell { _ in cells += 1 } }
                state.markClean()
            }
        }
        report("render full styled frame 200x60", seconds(full) / Double(frames) * 1e6, "us")
        let partial = try clock.measure {
            for index in 0..<frames {
                terminal.write("\u{1b}[30;10H\(index % 10)")
                try state.update(from: terminal)
                try state.forEachRow(dirtyOnly: true) { row in row.forEachCell { _ in cells += 1 } }
                state.markClean()
            }
        }
        report("render one dirty row 200x60", seconds(partial) / Double(frames) * 1e6, "us")
        let idle = try clock.measure {
            for _ in 0..<frames {
                try state.update(from: terminal)
                try state.forEachRow(dirtyOnly: true) { _ in cells += 1 }
            }
        }
        report("render update with no damage", seconds(idle) / Double(frames) * 1e6, "us")
        #expect(cells > 0)
    }

    @Test func keyEncoding() throws {
        let terminal = try makeTerminal()
        let encoder = try KeyEncoder()
        let events = [
            KeyEvent(key: .a, text: "a", unshiftedCodepoint: "a"),
            KeyEvent(key: .c, modifiers: .control, text: "c", unshiftedCodepoint: "c"),
            KeyEvent(key: .arrowUp),
        ]
        let count = 300_000
        var total = 0
        let elapsed = try ContinuousClock().measure {
            for index in 0..<count { total += try encoder.encode(events[index % 3], for: terminal).count }
        }
        report("key encode", seconds(elapsed) / Double(count) * 1e9, "ns")
        #expect(total > 0)
    }

    @Test func snapshotsAndReplay() throws {
        let terminal = try makeTerminal(columns: 120, rows: 40, scrollback: 10 << 20)
        _ = feed(terminal, pattern: bytes("\u{1b}[33mhistory\u{1b}[0m line with some text in it for the snapshot\r\n"), total: 32 << 20)
        let clock = ContinuousClock()
        var snapshot: [UInt8] = []
        let encode = try clock.measure { snapshot = try terminal.snapshot() }
        var restored: Terminal?
        let decode = try clock.measure { restored = try Terminal(snapshot: snapshot, scrollbackLimitBytes: 10 << 20) }
        var replay: [UInt8] = []
        let format = try clock.measure { replay = try terminal.vtReplay() }
        report("snapshot of a full 10 MiB history", Double(snapshot.count) / 1_048_576, "MiB")
        report("snapshot encode", seconds(encode) * 1e3, "ms")
        report("snapshot decode", seconds(decode) * 1e3, "ms")
        report("vt replay of the same terminal", Double(replay.count) / 1_048_576, "MiB")
        report("vt replay format", seconds(format) * 1e3, "ms")
        report("restored resident memory", Double(restored?.memoryUsage.residentBytes ?? 0) / 1_048_576, "MiB")
        #expect(try restored?.lastLines(1) == terminal.lastLines(1))
    }

    @Test func memoryPerTerminal() throws {
        let idle = try makeTerminal(columns: 120, rows: 40, scrollback: 10 << 20)
        report("idle 120x40 terminal resident", Double(idle.memoryUsage.residentBytes) / 1024, "KiB")
        _ = feed(idle, pattern: bytes("a line of shell output that fills history\r\n"), total: 8 << 20)
        let full = idle.memoryUsage
        report("after 8 MiB of output resident", Double(full.residentBytes) / 1_048_576, "MiB")
        _ = try idle.compressScrollback(.full)
        report("after full compression resident", Double(idle.memoryUsage.residentBytes) / 1_048_576, "MiB")

        let before = physicalFootprint()
        var kept: [Terminal] = []
        for _ in 0..<100 { kept.append(try makeTerminal(columns: 120, rows: 40, scrollback: 10 << 20)) }
        let after = physicalFootprint()
        report("footprint per empty 120x40 terminal", Double(after - before) / 100 / 1024, "KiB")
        kept.removeAll()

        let cycleStart = physicalFootprint()
        for _ in 0..<10_000 { _ = try makeTerminal(columns: 80, rows: 24) }
        report("footprint growth over 10000 create and free cycles", Double(physicalFootprint() - cycleStart) / 1024, "KiB")
    }
}
