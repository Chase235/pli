import Foundation
import GhosttyVt
import Testing
@testable import PliTerminal

private func transmitImage(_ terminal: Terminal, id: Int, width: Int, height: Int) {
    let encoded = Array(Data(repeating: 0x7F, count: width * height * 4).base64EncodedString().utf8)
    var offset = 0
    while offset < encoded.count {
        let end = min(offset + 4096, encoded.count)
        let more = end < encoded.count ? 1 : 0
        let header = offset == 0 ? "a=t,q=2,i=\(id),f=32,s=\(width),v=\(height),m=\(more)" : "m=\(more)"
        terminal.write(bytes("\u{1b}_G\(header);") + encoded[offset..<end] + bytes("\u{1b}\\"))
        offset = end
    }
}

@Suite struct KittyGraphicsTests {
    @Test func theSupportQueryGetsNoAnswer() throws {
        let terminal = try makeTerminal(columns: 80, rows: 24)
        var replies: [UInt8] = []
        terminal.onWritePTY = { replies.append(contentsOf: $0) }
        terminal.write("\u{1b}_Gi=31,s=1,v=1,a=q,t=d,f=24;AAAA\u{1b}\\\u{1b}[c")
        #expect(replies == bytes("\u{1b}[?62;22c"))
    }

    @Test func imagesAreNeverStored() throws {
        let terminal = try makeTerminal(columns: 80, rows: 24)
        transmitImage(terminal, id: 1, width: 64, height: 64)
        terminal.write("\u{1b}[?1049h")
        transmitImage(terminal, id: 2, width: 64, height: 64)
        #expect(terminal.memoryUsage.imageBytes == 0)
        #expect(try terminal.snapshot().count < 4096)
    }

    @Test func restoringASnapshotThatHoldsImagesDropsThem() throws {
        let source = try makeTerminal(columns: 80, rows: 24)
        #expect(ghostty_terminal_set(source.handle, GHOSTTY_TERMINAL_OPT_KITTY_IMAGE_STORAGE_LIMIT, nil) == GHOSTTY_SUCCESS)
        transmitImage(source, id: 1, width: 64, height: 64)
        #expect(source.memoryUsage.imageBytes == 64 * 64 * 4)
        let restored = try Terminal(snapshot: try source.snapshot(), scrollbackLimitBytes: 1 << 20)
        #expect(restored.memoryUsage.imageBytes == 0)
        var replies: [UInt8] = []
        restored.onWritePTY = { replies.append(contentsOf: $0) }
        restored.write("\u{1b}_Gi=31,s=1,v=1,a=q,t=d,f=24;AAAA\u{1b}\\\u{1b}[c")
        #expect(replies == bytes("\u{1b}[?62;22c"))
    }
}
