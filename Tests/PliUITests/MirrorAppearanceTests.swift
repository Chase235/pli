import PliDesign
import PliProtocol
import PliTerminal
@testable import PliUI
import Testing

/// A mirror never answers its program, so a test reads its colors the way a program would, by asking, with a
/// writer of its own on the terminal.
@MainActor @Suite struct MirrorAppearanceTests {
    private func restored(_ mirror: Mirror) throws {
        let size = try gridSize(20, 4, cell: (8, 15))
        let chunks = SnapshotChunks(format: .vtReplay, offset: 5, data: Array("hello".utf8), chunkSize: 64)
        for chunk in chunks {
            let piece = SnapshotPiece(format: chunk.format, offset: chunk.offset, index: chunk.index, isLast: chunk.isLast, data: Array(chunk.data))
            _ = mirror.receive(piece, size: size)
        }
    }

    private func answer(_ terminal: Terminal?, _ query: String) -> String {
        var replies: [UInt8] = []
        terminal?.onWritePTY = { replies.append(contentsOf: $0) }
        terminal?.write(query)
        terminal?.onWritePTY = nil
        return String(decoding: replies, as: UTF8.self)
    }

    private func reply(_ code: String, _ value: SRGB) -> String {
        func channel(_ byte: UInt8) -> String {
            let digits = String(byte, radix: 16)
            let pair = digits.count == 1 ? "0" + digits : digits
            return pair + pair
        }
        return "\u{1b}]\(code);rgb:\(channel(value.red))/\(channel(value.green))/\(channel(value.blue))\u{07}"
    }

    @Test func aRestoredScreenTakesTheAppearanceThatWasSet() throws {
        let mirror = Mirror(scrollbackBytes: 1 << 20, appearance: .day)
        try restored(mirror)
        let day = Appearance.day
        #expect(answer(mirror.terminal, "\u{1b}]11;?\u{07}") == reply("11", day.colors.surface))
        #expect(answer(mirror.terminal, "\u{1b}]10;?\u{07}") == reply("10", day.colors.text))
        #expect(answer(mirror.terminal, "\u{1b}]4;1;?\u{07}") == reply("4;1", day.terminal.ansi[1]))
        #expect(answer(mirror.terminal, "\u{1b}]4;231;?\u{07}") == reply("4;231", SRGB(hex: 0xFFFFFF)))
    }

    @Test func aMirrorStartsOnGraphite() throws {
        let mirror = Mirror(scrollbackBytes: 1 << 20)
        try restored(mirror)
        #expect(mirror.appearance == .graphite)
        #expect(answer(mirror.terminal, "\u{1b}]4;1;?\u{07}") == reply("4;1", Appearance.graphite.terminal.ansi[1]))
    }

    @Test func aChangeOfAppearanceReachesTheScreenAlreadyThere() throws {
        let mirror = Mirror(scrollbackBytes: 1 << 20)
        try restored(mirror)
        mirror.setAppearance(.day)
        #expect(answer(mirror.terminal, "\u{1b}]11;?\u{07}") == reply("11", Appearance.day.colors.surface))
        #expect(answer(mirror.terminal, "\u{1b}]4;7;?\u{07}") == reply("4;7", Appearance.day.terminal.ansi[7]))
        mirror.setAppearance(.graphite)
        #expect(answer(mirror.terminal, "\u{1b}]11;?\u{07}") == reply("11", Appearance.graphite.colors.surface))
    }

    @Test func aChangeBeforeAnyScreenIsKeptForTheFirstOne() throws {
        let mirror = Mirror(scrollbackBytes: 1 << 20)
        mirror.setAppearance(.day)
        try restored(mirror)
        #expect(answer(mirror.terminal, "\u{1b}]11;?\u{07}") == reply("11", Appearance.day.colors.surface))
    }

    @Test func aNewSnapshotKeepsTheCurrentAppearanceNotTheHelpers() throws {
        let mirror = Mirror(scrollbackBytes: 1 << 20, appearance: .day)
        try restored(mirror)
        let first = mirror.terminal
        try restored(mirror)
        #expect(mirror.terminal !== first)
        #expect(answer(mirror.terminal, "\u{1b}]11;?\u{07}") == reply("11", Appearance.day.colors.surface))
    }

    @Test func theMirrorStillAnswersNothingToItsProgram() throws {
        let mirror = Mirror(scrollbackBytes: 1 << 20, appearance: .day)
        try restored(mirror)
        mirror.setAppearance(.graphite)
        mirror.terminal?.write("\u{1b}[?996n")
        #expect(mirror.terminal?.colorScheme == nil)
    }
}
