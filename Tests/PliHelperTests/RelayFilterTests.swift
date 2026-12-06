import PliTerminal
import Testing
@testable import PliCLI

private func filtered(_ pieces: [[UInt8]]) -> [UInt8] {
    var filter = RelayFilter()
    var out: [UInt8] = []
    for piece in pieces {
        piece.withUnsafeBytes { raw in filter.pass(raw) { out += $0 } }
    }
    return out
}

/// Every way to cut `bytes` in two, and one byte at a time.
private func everySplit(_ bytes: [UInt8]) -> [[[UInt8]]] {
    (0 ... bytes.count).map { [Array(bytes[..<$0]), Array(bytes[$0...])] } + [bytes.map { [$0] }]
}

@Suite struct RelayFilterTests {
    @Test(arguments: [
        ("a\u{1b}]4;1;rgb:11/22/33\u{1b}\\b", "ab"),
        ("a\u{1b}]4;1;rgb:11/22/33\u{07}b", "ab"),
        ("\u{1b}]104\u{07}\u{1b}]104;3\u{1b}\\\u{1b}]10;?\u{07}\u{1b}]11;rgb:0/0/0\u{07}\u{1b}]112\u{07}x", "x"),
        ("\u{1b}]5;0;red\u{07}\u{1b}]105\u{07}\u{1b}]17;#fff\u{07}\u{1b}]119\u{07}y", "y"),
        ("\u{1b}[3g\u{1b}[g\u{1b}[0g\u{1b}[9G\u{1b}H\u{1b}[17G\u{1b}Hz", "\u{1b}[9G\u{1b}[17Gz"),
        ("a\u{1b}]52;c;aGk=\u{07}b\u{1b}]52;c;?\u{1b}\\c", "abc"),
        ("\u{1b}]9;done\u{07}\u{1b}]777;notify;t;b\u{07}\u{1b}]1337;File=x\u{07}d", "d"),
    ])
    func dropsColorsTabStopsClipboardAndNotifications(input: String, kept: String) {
        for pieces in everySplit(Array(input.utf8)) {
            #expect(filtered(pieces) == Array(kept.utf8), "\(pieces.map(\.count))")
        }
    }

    @Test(arguments: [
        "\u{1b}]0;title\u{07}\u{1b}]2;t\u{1b}\\",
        "\u{1b}]8;;https://example.com\u{1b}\\link\u{1b}]8;;\u{1b}\\",
        "\u{1b}]7;file:///tmp\u{07}\u{1b}]41;x\u{07}\u{1b}]1104;x\u{07}\u{1b}]5200;x\u{07}",
        "\u{1b}[1;31mred\u{1b}[0m\u{1b}[?1h\u{1b}[2J\u{1b}[3J\u{1b}[30g\u{1b}[3;5H\u{1b}[?2026h\u{1b}=\u{1b}>\u{1b}7\u{1b}8",
        "\u{1b}\u{1b}[31m\u{1b}]\u{1b}]x\u{1b}[\u{1b}[3m",
    ])
    func passesEverythingElse(input: String) {
        for pieces in everySplit(Array(input.utf8)) {
            #expect(filtered(pieces) == Array(input.utf8), "\(pieces.map(\.count))")
        }
    }

    @Test func aDroppedSequenceEndsWhereATerminalWouldEndIt() {
        let cases = [
            ("\u{1b}]4;1;rgb:1/2/3\u{18}after", "\u{18}after"),
            ("\u{1b}]4;1;rgb:1/2/3\u{1a}after", "\u{1a}after"),
            ("\u{1b}]4;1;rgb:1/2/3\u{1b}[31mafter", "\u{1b}[31mafter"),
            ("\u{1b}]4;1;rgb:1/2/3\u{1b}]4;2;x\u{07}after", "after"),
            ("\u{1b}]4;1;rgb:1/2/3\u{1b}\u{1b}\\after", "\u{1b}\u{1b}\\after"),
        ]
        for (input, kept) in cases {
            for pieces in everySplit(Array(input.utf8)) {
                #expect(filtered(pieces) == Array(kept.utf8), "\(input.debugDescription) \(pieces.map(\.count))")
            }
        }
    }

    @Test func aSnapshotThroughTheFilterKeepsItsScreenAndLeavesThePaletteAndTabs() throws {
        let session = try Terminal(columns: 80, rows: 24, scrollbackLimitBytes: 1 << 20)
        session.write(Array("\u{1b}]4;9;rgb:12/34/56\u{07}\u{1b}[3g\u{1b}[5G\u{1b}H\rone\ttwo\r\n\u{1b}[1;32mgreen\u{1b}[0m".utf8))
        let replay = try session.vtReplay()
        let theme = (0 ..< 256).map { RGB(red: 0x20, green: UInt8($0), blue: 0x80) }
        let local = try Terminal(columns: 120, rows: 24, scrollbackLimitBytes: 1 << 20)
        try local.setPalette(theme)
        var filter = RelayFilter()
        var out: [UInt8] = []
        for start in stride(from: 0, to: replay.count, by: 97) {
            replay[start ..< min(replay.count, start + 97)].withUnsafeBytes { raw in filter.pass(raw) { out += $0 } }
        }
        local.write(out)
        #expect(try local.screenText().contains("one two"))
        #expect(try local.screenText().contains("green"))
        let state = try RenderState()
        _ = try state.update(from: local)
        #expect((0 ... 255).allSatisfy { state.paletteColor(UInt8($0)) == theme[$0] })
        local.write(Array("\r\t\t\t\t\t\t\t\t\t\t\t".utf8))
        #expect(local.cursor.column == 88)
    }
}
