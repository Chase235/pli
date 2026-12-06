import Testing
@testable import PliTerminal

@Suite struct VersionReportTests {
    private func reply(_ terminal: Terminal) -> String {
        var replies: [UInt8] = []
        terminal.onWritePTY = { replies.append(contentsOf: $0) }
        terminal.write("\u{1b}[>q")
        terminal.onWritePTY = nil
        return String(decoding: replies, as: UTF8.self)
    }

    @Test func theLibraryNameAnswersUntilAReportIsSet() throws {
        let terminal = try makeTerminal()
        #expect(terminal.versionReport == nil)
        #expect(reply(terminal) == "\u{1b}P>|libghostty\u{1b}\\")
    }

    @Test func aSetReportAnswersXTVERSION() throws {
        let terminal = try makeTerminal()
        try terminal.setVersionReport("pli 0.1.0")
        #expect(terminal.versionReport == "pli 0.1.0")
        #expect(reply(terminal) == "\u{1b}P>|pli 0.1.0\u{1b}\\")
        try terminal.setVersionReport("pli 0.2.0 ✳")
        #expect(reply(terminal) == "\u{1b}P>|pli 0.2.0 ✳\u{1b}\\")
    }

    @Test func clearingTheReportRestoresTheLibraryName() throws {
        let terminal = try makeTerminal()
        try terminal.setVersionReport("pli 0.1.0")
        try terminal.setVersionReport(nil)
        #expect(terminal.versionReport == nil)
        #expect(reply(terminal) == "\u{1b}P>|libghostty\u{1b}\\")
        try terminal.setVersionReport("pli 0.1.0")
        try terminal.setVersionReport("")
        #expect(terminal.versionReport == nil)
        #expect(reply(terminal) == "\u{1b}P>|libghostty\u{1b}\\")
    }

    @Test(arguments: ["pli\u{1b}\\0.1", "pli\u{7}", "pli\u{9c}", "pli\u{7f}", "pli\n0.1", String(repeating: "v", count: Terminal.maxVersionReportBytes + 1)])
    func textThatWouldBreakTheReplyIsRefused(text: String) throws {
        let terminal = try makeTerminal()
        try terminal.setVersionReport("pli 0.1.0")
        #expect(throws: TerminalError.invalidArgument("versionReport")) { try terminal.setVersionReport(text) }
        #expect(terminal.versionReport == "pli 0.1.0")
        #expect(reply(terminal) == "\u{1b}P>|pli 0.1.0\u{1b}\\")
    }

    @Test func aReportAtItsLimitIsKept() throws {
        let terminal = try makeTerminal()
        let text = String(repeating: "v", count: Terminal.maxVersionReportBytes)
        try terminal.setVersionReport(text)
        #expect(reply(terminal) == "\u{1b}P>|" + text + "\u{1b}\\")
    }
}
