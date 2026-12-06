import Testing
@testable import PliTerminal

private let probeReply = "\u{1b}]7501;?:states=idle,working,done,blocked,error:kinds=permission,question,auth"

@Suite struct ProgramStatusTests {
    @Test func probeIsAnsweredOnlyWhileAProgramStatusHandlerIsSet() throws {
        let terminal = try makeTerminal()
        var replies: [UInt8] = []
        terminal.onWritePTY = { replies.append(contentsOf: $0) }

        terminal.write("\u{1b}]7501;?\u{07}")
        #expect(replies.isEmpty)

        terminal.onProgramStatus = { _ in }
        terminal.write("\u{1b}]7501;?\u{07}")
        #expect(replies == bytes(probeReply + "\u{07}"))

        replies.removeAll()
        terminal.write("\u{1b}]7501;?\u{1b}\\")
        #expect(replies == bytes(probeReply + "\u{1b}\\"))

        replies.removeAll()
        terminal.onProgramStatus = nil
        terminal.write("\u{1b}]7501;?\u{07}")
        #expect(replies.isEmpty)
    }

    @Test func probeReplyPrecedesTheDeviceAttributesSentinel() throws {
        let terminal = try makeTerminal()
        var replies: [UInt8] = []
        terminal.onWritePTY = { replies.append(contentsOf: $0) }
        terminal.onProgramStatus = { _ in }
        terminal.write("\u{1b}[>0q\u{1b}[?u\u{1b}]7501;?\u{07}\u{1b}[c")
        let text = String(decoding: replies, as: UTF8.self)
        let probe = try #require(text.range(of: probeReply))
        let sentinel = try #require(text.range(of: "\u{1b}[?62;22c"))
        #expect(probe.upperBound <= sentinel.lowerBound)
        #expect(text.hasSuffix("\u{1b}[?62;22c"))
    }

    @Test func aTerminalWithoutWritePTYNeverReplies() throws {
        let terminal = try makeTerminal()
        var reports: [ProgramStatus] = []
        terminal.onProgramStatus = { reports.append($0) }
        terminal.write("\u{1b}]7501;?\u{07}\u{1b}[c\u{1b}[6n")
        var replies: [UInt8] = []
        terminal.onWritePTY = { replies.append(contentsOf: $0) }
        terminal.write("plain text")
        #expect(replies.isEmpty)
        #expect(reports.isEmpty)
    }

    @Test func claudeStyleReportsReachTheHandlerForEveryState() throws {
        let terminal = try makeTerminal()
        var reports: [ProgramStatus] = []
        terminal.onProgramStatus = { reports.append($0) }

        terminal.write("\u{1b}]7501;state=working:app=claude-code:progress=40:msg=\(base64("Running tests"))\u{07}")
        terminal.write("\u{1b}]7501;state=blocked:app=claude-code:kind=permission:msg=\(base64("Bash"))\u{07}")
        terminal.write("\u{1b}]7501;state=blocked:app=claude-code:kind=question\u{07}")
        terminal.write("\u{1b}]7501;state=blocked:app=claude-code:kind=auth\u{07}")
        terminal.write("\u{1b}]7501;state=done:app=claude-code:title=\(base64("pli"))\u{07}")
        terminal.write("\u{1b}]7501;state=idle:app=claude-code\u{07}")
        terminal.write("\u{1b}]7501;state=error:app=claude-code:msg=\(base64("API error"))\u{07}")
        terminal.write("\u{1b}]7501;state=working:app=claude-code:id=agent-1\u{1b}\\")
        terminal.write("\u{1b}]7501;state=clear\u{07}")

        #expect(reports == [
            ProgramStatus(state: .working, progress: 40, app: "claude-code", message: "Running tests"),
            ProgramStatus(state: .blocked, kind: .permission, app: "claude-code", message: "Bash"),
            ProgramStatus(state: .blocked, kind: .question, app: "claude-code"),
            ProgramStatus(state: .blocked, kind: .auth, app: "claude-code"),
            ProgramStatus(state: .done, app: "claude-code", title: "pli"),
            ProgramStatus(state: .idle, app: "claude-code"),
            ProgramStatus(state: .error, app: "claude-code", message: "API error"),
            ProgramStatus(state: .working, id: "agent-1", app: "claude-code"),
            ProgramStatus(state: .clear),
        ])
    }

    @Test func reportSplitAcrossWritesArrivesOnce() throws {
        let terminal = try makeTerminal()
        var reports: [ProgramStatus] = []
        terminal.onProgramStatus = { reports.append($0) }
        let message = base64("Syncing photos")
        terminal.write("\u{1b}]7501;state=working:id=sync:msg=\(message.prefix(5))")
        #expect(reports.isEmpty)
        terminal.write("\(message.dropFirst(5))\u{1b}\\")
        #expect(reports == [ProgramStatus(state: .working, id: "sync", message: "Syncing photos")])
    }

    @Test func malformedReportsAreDropped() throws {
        let terminal = try makeTerminal()
        var reports: [ProgramStatus] = []
        terminal.onProgramStatus = { reports.append($0) }
        terminal.write("\u{1b}]7501;state=bogus\u{07}")
        terminal.write("\u{1b}]7501;state=working:progress=250\u{07}")
        terminal.write("\u{1b}]7501;state=blocked:kind=nonsense\u{07}")
        #expect(reports == [
            ProgramStatus(state: .working),
            ProgramStatus(state: .blocked),
        ])
    }

    @Test func fullResetFromTheProgramClearsEveryRecord() throws {
        let terminal = try makeTerminal()
        var reports: [ProgramStatus] = []
        terminal.onProgramStatus = { reports.append($0) }
        terminal.write("\u{1b}]7501;state=working\u{07}\u{1b}c")
        #expect(reports == [ProgramStatus(state: .working), ProgramStatus(state: .clear)])
    }

    @Test func hostResetClearsEveryRecordToo() throws {
        let terminal = try makeTerminal()
        var reports: [ProgramStatus] = []
        var progress: [ProgressReport] = []
        terminal.onProgramStatus = { reports.append($0) }
        terminal.onProgressReport = { progress.append($0) }
        terminal.write("\u{1b}]7501;state=blocked:kind=permission\u{07}")
        terminal.reset()
        #expect(reports == [ProgramStatus(state: .blocked, kind: .permission), ProgramStatus(state: .clear)])
        #expect(progress == [ProgressReport(state: .remove)])
    }
}

@Suite struct TerminalEffectTests {
    @Test func titleChangesArriveOnceWithTheLatestValue() throws {
        let terminal = try makeTerminal()
        var titles: [String] = []
        terminal.onTitleChange = { titles.append($0) }
        terminal.write("\u{1b}]2;first\u{07}\u{1b}]0;second\u{07}")
        terminal.write("\u{1b}]2;second\u{07}")
        terminal.write("\u{1b}]2;third\u{1b}\\")
        #expect(titles == ["second", "third"])
        #expect(terminal.title == "third")
    }

    @Test func fullResetClearsTheTitleAndWorkingDirectory() throws {
        let terminal = try makeTerminal()
        var titles: [String] = []
        var directories: [String] = []
        terminal.onTitleChange = { titles.append($0) }
        terminal.onWorkingDirectoryChange = { directories.append($0) }
        terminal.write("\u{1b}]2;busy\u{07}\u{1b}]7;file:///tmp\u{07}")
        terminal.write("\u{1b}c")
        terminal.write("\u{1b}]2;again\u{07}")
        terminal.reset()
        #expect(titles == ["busy", "", "again", ""])
        #expect(directories == ["file:///tmp", ""])
    }

    @Test func handlerInstalledLateComparesAgainstTheCurrentTitle() throws {
        let terminal = try makeTerminal()
        terminal.write("\u{1b}]2;before\u{07}")
        var titles: [String] = []
        terminal.onTitleChange = { titles.append($0) }
        terminal.write("\u{1b}]2;before\u{07}")
        terminal.write("\u{1b}c")
        #expect(titles == [""])
    }

    @Test func workingDirectoryKeepsTheRawValue() throws {
        let terminal = try makeTerminal()
        var directories: [String] = []
        terminal.onWorkingDirectoryChange = { directories.append($0) }
        terminal.write("\u{1b}]7;file://host/Users/me/my%20dir\u{07}")
        terminal.write("\u{1b}]9;9;/tmp/plain\u{07}")
        terminal.write("\u{1b}]7;\u{07}")
        #expect(directories == ["file://host/Users/me/my%20dir", "/tmp/plain", ""])
        #expect(terminal.workingDirectory == "")
    }

    @Test func bellNotificationsAndProgressArriveInOrder() throws {
        let terminal = try makeTerminal()
        var log: [String] = []
        terminal.onBell = { log.append("bell") }
        terminal.onDesktopNotification = { log.append("notify \($0.title)|\($0.body)") }
        terminal.onProgressReport = { log.append("progress \($0.state) \($0.percent.map(String.init) ?? "-")") }
        terminal.onProgramStatus = { log.append("status \($0.state)") }
        terminal.write("\u{1b}]9;4;1;50\u{07}\u{07}\u{1b}]9;hello there\u{07}")
        terminal.write("\u{1b}]7501;state=done\u{07}\u{1b}]777;notify;Claude Code;Waiting\u{07}\u{1b}]9;4;3;\u{07}\u{1b}]9;4;0;\u{07}")
        #expect(log == [
            "progress set 50",
            "bell",
            "notify |hello there",
            "status done",
            "notify Claude Code|Waiting",
            "progress indeterminate -",
            "progress remove -",
        ])
    }

    @Test func repliesGoFirstAndEveryOtherHandlerRunsInStreamOrder() throws {
        let terminal = try makeTerminal()
        var log: [String] = []
        terminal.onWritePTY = { _ in log.append("reply") }
        terminal.onProgramStatus = { log.append("status \($0.state)") }
        terminal.onTitleChange = { log.append("title \($0)") }
        terminal.onWorkingDirectoryChange = { log.append("pwd \($0)") }
        terminal.onSemanticPrompt = { _ in log.append("prompt") }
        terminal.onBell = { log.append("bell") }
        terminal.write("\u{1b}]7;file:///repo\u{07}\u{1b}]2;task\u{07}\u{1b}]7501;state=working\u{07}\u{1b}[5n")
        #expect(log == ["reply", "pwd file:///repo", "title task", "status working"])
        log.removeAll()
        terminal.write("\u{1b}]7;file:///next\u{07}\u{1b}]133;A\u{07}\u{1b}]2;a\u{07}\u{07}\u{1b}]2;b\u{07}")
        #expect(log == ["pwd file:///next", "prompt", "title a", "bell", "title b"])
    }

    @Test func semanticPromptsReportEachStep() throws {
        let terminal = try makeTerminal()
        var events: [SemanticPrompt] = []
        terminal.onSemanticPrompt = { events.append($0) }
        terminal.write("\u{1b}]133;A\u{07}$ \u{1b}]133;B\u{07}ls\u{1b}]133;C;cmdline_url=ls%20-la\u{07}out\r\n")
        terminal.write("\u{1b}]133;D;2\u{07}\u{1b}]133;A;k=s\u{07}\u{1b}]133;D\u{07}")
        #expect(events == [
            .promptStart(.primary),
            .inputStart,
            .outputStart(command: "ls -la"),
            .commandEnd(exitCode: 2, error: ""),
            .promptStart(.secondary),
            .commandEnd(exitCode: nil, error: ""),
        ])
    }

    @Test func handlersMayCallBackIntoTheTerminal() throws {
        let terminal = try makeTerminal()
        var replies: [UInt8] = []
        var bells = 0
        terminal.onWritePTY = { replies.append(contentsOf: $0) }
        terminal.onBell = {
            bells += 1
            terminal.write("x\u{1b}[5n")
            if bells < 3 { terminal.write("\u{07}") }
        }
        terminal.write("\u{07}")
        #expect(bells == 3)
        #expect(try terminal.screenText() == "xxx")
        #expect(replies == bytes("\u{1b}[0n\u{1b}[0n\u{1b}[0n"))
    }

    @Test func replyHandlerMayWriteBackIntoTheTerminal() throws {
        let terminal = try makeTerminal()
        var replies: [UInt8] = []
        terminal.onWritePTY = { reply in
            replies.append(contentsOf: reply)
            if replies.count < 10 { terminal.write("\u{1b}[5n") }
        }
        terminal.write("\u{1b}[5n")
        #expect(replies == bytes("\u{1b}[0n\u{1b}[0n\u{1b}[0n"))
    }

    @Test func adjacentBellsInOneWriteRingOnce() throws {
        let terminal = try makeTerminal()
        var bells = 0
        terminal.onBell = { bells += 1 }
        terminal.write(String(repeating: "\u{07}", count: 10_000))
        #expect(bells == 1)
        terminal.write("\u{07}x\u{07}")
        #expect(bells == 2)
        terminal.write("\u{07}\u{1b}]9;unheard\u{07}\u{07}")
        #expect(bells == 3)
        var notes = 0
        terminal.onDesktopNotification = { _ in notes += 1 }
        terminal.write("\u{07}\u{1b}]9;between\u{07}\u{07}")
        #expect(bells == 5)
        #expect(notes == 1)
    }

    @Test func burstsDoNotKeepTheirQueueMemory() throws {
        let terminal = try makeTerminal()
        var reports = 0
        var replies = 0
        terminal.onProgressReport = { _ in reports += 1 }
        terminal.onWritePTY = { replies += $0.count }
        terminal.write(String(repeating: "\u{1b}]9;4;1;5\u{07}\u{1b}[5n", count: 5_000))
        #expect(reports == 5_000)
        #expect(replies == 5_000 * 4)
        #expect(terminal.retainedQueueBytes <= 64 << 10)
    }

    // Replies and events are released apart, so a reply burst alone must give its memory back.
    @Test func eachQueueGivesBackABurstOnItsOwn() throws {
        let terminal = try makeTerminal()
        var replies = 0
        terminal.onWritePTY = { replies += $0.count }
        terminal.write(String(repeating: "\u{1b}[c", count: 16_384))
        #expect(replies == 16_384 * 9)
        #expect(terminal.retainedReplyBytes <= Terminal.burstQueueBytes)
        #expect(terminal.retainedEventBytes == 0)

        var prompts = 0
        terminal.onSemanticPrompt = { _ in prompts += 1 }
        terminal.write(String(repeating: "\u{1b}]133;A\u{07}", count: 4_096))
        #expect(prompts == 4_096)
        #expect(terminal.retainedEventBytes <= Terminal.burstQueueBytes)
        #expect(terminal.retainedReplyBytes <= Terminal.burstQueueBytes)
    }

    @Test func oneLongWriteQueuesOnlyAPieceAtATime() throws {
        let terminal = try makeTerminal()
        var prompts = 0
        var peak = 0
        terminal.onSemanticPrompt = { _ in
            prompts += 1
            peak = max(peak, terminal.retainedQueueBytes)
        }
        terminal.write(String(repeating: "\u{1b}]133;A\u{07}", count: 8_192))
        #expect(prompts == 8_192)
        #expect(peak <= 256 << 10, "events peaked at \(peak) bytes")

        var largest = 0
        terminal.onWritePTY = { largest = max(largest, $0.count) }
        terminal.write(String(repeating: "\u{1b}[c", count: 21_845))
        #expect(largest <= 64 << 10, "one reply batch held \(largest) bytes")
    }

    @Test func runsThatCrossPiecesStillFoldIntoOne() throws {
        let terminal = try makeTerminal()
        var titles: [String] = []
        var bells = 0
        terminal.onTitleChange = { titles.append($0) }
        terminal.onBell = { bells += 1 }
        terminal.write((0..<5_000).map { "\u{1b}]2;t\($0)\u{07}" }.joined())
        #expect(titles == ["t4999"])
        terminal.write(String(repeating: "\u{07}", count: 50_000) + "\u{1b}]2;end\u{07}")
        #expect(bells == 1)
        #expect(titles == ["t4999", "end"])
    }

    // Bytes a handler writes during a long write land after the rest of it, as they did when every
    // handler ran at the end, and never inside one of the program's sequences.
    @Test func aHandlerWriteDuringALongWriteLandsAfterIt() throws {
        let terminal = try makeTerminal(columns: 20, rows: 4)
        terminal.onBell = { terminal.write("X") }
        terminal.write("\u{07}" + String(repeating: "y\r\n", count: 3_000) + "\u{1b}]2;long title\u{07}Z")
        #expect(try terminal.lastLines(1) == "ZX")
        #expect(terminal.title == "long title")
    }

    // The notification keeps the second bell from folding into the first, so it is queued behind
    // the handler that clears itself.
    @Test func clearingAHandlerDuringDeliveryStopsLaterEvents() throws {
        let terminal = try makeTerminal()
        var bells = 0
        var notes = 0
        terminal.onBell = {
            bells += 1
            terminal.onBell = nil
        }
        terminal.onDesktopNotification = { _ in notes += 1 }
        terminal.write("\u{07}\u{1b}]9;between\u{07}\u{07}")
        #expect(bells == 1)
        #expect(notes == 1)
        terminal.write("\u{07}")
        #expect(bells == 1)
    }

    @Test func sizeQueriesAreAnsweredWithTheGrid() throws {
        let terminal = try makeTerminal(columns: 40, rows: 5)
        try terminal.resize(columns: 41, rows: 6, cellWidthPixels: 8, cellHeightPixels: 16)
        var replies: [UInt8] = []
        terminal.onWritePTY = { replies.append(contentsOf: $0) }
        terminal.write("\u{1b}[18t\u{1b}[14t\u{1b}[16t")
        #expect(replies == bytes("\u{1b}[8;6;41t\u{1b}[4;96;328t\u{1b}[6;16;8t"))
    }

    @Test func sizeQueriesWaitForTheFirstResize() throws {
        let terminal = try makeTerminal(columns: 80, rows: 24)
        var replies: [UInt8] = []
        terminal.onWritePTY = { replies.append(contentsOf: $0) }
        terminal.write("\u{1b}[14t\u{1b}[16t\u{1b}[18t\u{1b}[?2048h")
        #expect(replies.isEmpty)
        try terminal.resize(columns: 80, rows: 24, cellWidthPixels: 8, cellHeightPixels: 16)
        #expect(replies == bytes("\u{1b}[48;24;80;384;640t"))
        replies.removeAll()
        terminal.write("\u{1b}[14t\u{1b}[16t")
        #expect(replies == bytes("\u{1b}[4;384;640t\u{1b}[6;16;8t"))
    }

    @Test func inBandResizeReportFollowsEachResize() throws {
        let terminal = try makeTerminal(columns: 40, rows: 5)
        var replies: [UInt8] = []
        terminal.onWritePTY = { replies.append(contentsOf: $0) }
        try terminal.resize(columns: 40, rows: 5, cellWidthPixels: 8, cellHeightPixels: 16)
        terminal.write("\u{1b}[?2048h")
        #expect(replies == bytes("\u{1b}[48;5;40;80;320t"))
        replies.removeAll()
        try terminal.resize(columns: 41, rows: 5, cellWidthPixels: 8, cellHeightPixels: 16)
        #expect(replies == bytes("\u{1b}[48;5;41;80;328t"))
    }

    @Test func defaultColorsAnswerColorQueries() throws {
        let terminal = try makeTerminal()
        var replies: [UInt8] = []
        terminal.onWritePTY = { replies.append(contentsOf: $0) }
        terminal.write("\u{1b}]11;?\u{07}")
        #expect(replies.isEmpty)
        try terminal.setDefaultColors(
            foreground: RGB(red: 0xD9, green: 0xD9, blue: 0xD9),
            background: RGB(red: 0x11, green: 0x11, blue: 0x11),
            cursor: nil)
        terminal.write("\u{1b}]11;?\u{07}\u{1b}]10;?\u{1b}\\")
        #expect(replies == bytes("\u{1b}]11;rgb:1111/1111/1111\u{07}\u{1b}]10;rgb:d9d9/d9d9/d9d9\u{1b}\\"))
        replies.removeAll()
        try terminal.setDefaultColors(foreground: nil, background: nil, cursor: nil)
        terminal.write("\u{1b}]11;?\u{07}")
        #expect(replies.isEmpty)
    }

    @Test func paletteMustHoldEveryIndex() throws {
        let terminal = try makeTerminal()
        #expect(throws: TerminalError.invalidArgument("palette")) {
            try terminal.setPalette(Array(repeating: RGB(red: 1, green: 2, blue: 3), count: 255))
        }
        var palette = Array(repeating: RGB(red: 0, green: 0, blue: 0), count: 256)
        palette[1] = RGB(red: 0xAA, green: 0x22, blue: 0x33)
        try terminal.setPalette(palette)
        var replies: [UInt8] = []
        terminal.onWritePTY = { replies.append(contentsOf: $0) }
        terminal.write("\u{1b}]4;1;?\u{07}")
        #expect(replies == bytes("\u{1b}]4;1;rgb:aaaa/2222/3333\u{07}"))
        try terminal.setPalette(nil)
    }
}
