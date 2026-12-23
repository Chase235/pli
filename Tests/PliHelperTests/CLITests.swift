import Foundation
import PliProtocol
import Testing
@testable import PliCLI

@Suite struct CLIArgumentTests {
    @Test(arguments: [
        ([String](), CLICommand.help),
        (["help"], .help),
        (["--help"], .help),
        (["-h"], .help),
        (["version"], .version),
        (["--version"], .version),
        (["list"], .list),
        (["attach", "abcdef01"], .attach(id: "abcdef01", write: false)),
        (["attach", "--write", "ABC"], .attach(id: "abc", write: true)),
        (["attach", "abc", "-w"], .attach(id: "abc", write: true)),
        (["attach", "6f9619ff-8b86-d011-b42d-00c04fc964ff"], .attach(id: "6f9619ff", write: false)),
        (["open", "."], .open(folder: ".", claude: false, room: nil)),
        (["open", "--claude", "--room", "1", "/Users/a"], .open(folder: "/Users/a", claude: true, room: 1)),
        (["open", "--room", "2", "."], .open(folder: ".", claude: false, room: 2)),
        (["favorite", "a", "b"], .favorite(folders: ["a", "b"], remove: false)),
        (["favorite", "--remove", "a"], .favorite(folders: ["a"], remove: true)),
        (["room", "1", "--name", "Studio"], .room(number: 1, name: "Studio")),
        (["key", "1"], .key(room: 1)),
        (["grok", "key"], .grokKey),
        (["grok", "bot", "Fern", "Plants"], .grokBot(name: "Fern", role: "Plants", mark: nil)),
        (["grok", "bot", "Ludo", "Games", "--mark", "tab"], .grokBot(name: "Ludo", role: "Games", mark: "tab")),
        (["grok", "bot", "--mark", "orbit", "Dory", "Recipes"], .grokBot(name: "Dory", role: "Recipes", mark: "orbit")),
        (["grok", "bots"], .grokBots),
    ])
    func readsEveryForm(arguments: [String], expected: CLICommand) {
        #expect(CLICommand.parse(arguments) == .success(expected))
    }

    @Test(arguments: [
        ["frobnicate"], ["list", "extra"], ["attach"], ["attach", "xyz"], ["attach", "abc", "def"],
        ["attach", "--write"], ["attach", "123456789"], ["attach", ""], ["version", "now"], ["open"], ["open", ""], ["open", "a", "b"],
        ["open", "--claude"], ["open", "--room", "0", "."], ["open", "--room", "x", "."], ["open", "--room", "."], ["favorite"],
        ["favorite"] + (1 ... 10).map(String.init), ["room", "1"], ["room", "1", "--name", ""], ["room", "1", "--name", "a", "b"],
        ["room", "10", "--name", "a"], ["room", "1", "--name", String(repeating: "a", count: 65)],
        ["key"], ["key", "x"], ["key", "1", "2"],
    ])
    func refusesWhatItDoesNotKnow(arguments: [String]) {
        guard case .failure = CLICommand.parse(arguments) else {
            Issue.record("accepted \(arguments)")
            return
        }
    }

    private static let grokRefusals: [[String]] = [
        ["grok"], ["grok", "keys"], ["grok", "key", "sk-abc"], ["grok", "bots", "Fern"], ["grok", "bot"], ["grok", "bot", "Fern"],
        ["grok", "bot", "Fern", "Plants", "extra"], ["grok", "bot", "Fern_2", "Plants"], ["grok", "bot", "Fern", ""],
        ["grok", "bot", String(repeating: "a", count: 33), "Plants"], ["grok", "bot", "Fern", String(repeating: "r", count: 41)],
        ["grok", "bot", "Fern", "Plants", "--mark"], ["grok", "bot", "Fern", "Plants", "--mark", ""],
        ["grok", "bot", "Fern", "Plants", "--mark", "tab", "--mark", "mast"], ["grok", "bot", "Fe\u{1B}rn", "Plants"],
        ["grok", "bot", "Fe\u{202E}rn", "Plants"], ["grok", "bot", "Fern", "Plants\u{2028}"],
    ]

    /// The key never rides in an argument, so `grok key` with one is refused before anything reads it.
    @Test(arguments: grokRefusals)
    func refusesAGrokFormItDoesNotKnow(arguments: [String]) {
        guard case .failure = CLICommand.parse(arguments) else {
            Issue.record("accepted \(arguments)")
            return
        }
    }

    @Test func aGrokBotItWouldRefuseSaysWhy() {
        #expect(CLICommand.parse(["grok", "bot", "Fern_2", "Plants"]) == .failure(.init(message: "a bot's name cannot hold an underscore")))
        #expect(CLICommand.parse(["grok", "nope"]) == .failure(.init(message: "grok takes key, bot or bots")))
    }

    @Test func usageReadsAsApproved() {
        #expect(CLICommand.usage == """
            usage: pli list
                   pli attach [--write] <id>
                   pli open [--claude] [--room <number>] <folder>
                   pli favorite [--remove] <folder>...
                   pli room <number> --name <name>
                   pli key <room number>
                   pli grok key
                   pli grok bot <name> <role> [--mark <mark>]
                   pli grok bots
                   pli version

            list      shows each live session: its short id, kind, state and worktree
            attach    shows a session here; --write sends what you type, Ctrl-\\ detaches
            open      opens a frame in the folder, in the room pli shows or the one numbered, or brings forward the one open there; --claude opens Claude Code
            favorite  adds the folders to the favorites Cmd-T lists; --remove takes them off
            room      renames the room numbered on the switch
            key       keeps a provider's key for the room in the Keychain, with your typing hidden
            grok      key keeps a Grok Build key in the Keychain, pasted at its prompt or piped in; bot names a Grok Bot and
                      its role, with a mark if you choose one; bots lists the bots the Grok room shows
            """)
    }
}

@Suite struct CLIFormatTests {
    @Test(arguments: [
        (AgentState.idle, "idle"),
        (.working, "working"),
        (.blocked(.permission), "blocked: permission"),
        (.blocked(.unspecified), "blocked"),
        (.done(seen: false), "done"),
        (.done(seen: true), "done, seen"),
        (.error(seen: false), "error"),
        (.alerted, "needs you"),
        (.exited(.code(0)), "exited 0"),
        (.exited(.signal(9)), "killed by signal 9"),
    ])
    func namesEachAgentState(state: AgentState, text: String) {
        #expect(Listing.describe(state) == text)
    }

    @Test func linesLineUpAndHidePathControls() throws {
        let first = try #require(SessionID("abcdef01-0000-4000-8000-000000000000"))
        let second = try #require(SessionID("12345678-0000-4000-8000-000000000000"))
        let rows = [
            Listing.Row(session: first, kind: .shell, state: .idle, worktree: "/tmp/a b"),
            Listing.Row(session: second, kind: .claude(session: UUID()), state: .blocked(.question), worktree: "/tmp/evil\u{1b}[2J"),
        ]
        #expect(Listing.lines(rows) == [
            "abcdef01  shell   idle" + String(repeating: " ", count: 15) + "/tmp/a b",
            "12345678  claude  blocked: question  /tmp/evil?[2J",
        ])
    }

    @Test func picksTheOneSessionAPrefixNames() throws {
        let ids = try ["abcdef01", "abcd9999", "12345678"].map { try #require(SessionID("\($0)-0000-4000-8000-000000000000")) }
        #expect(Listing.match("12", in: ids) == .success(ids[2]))
        #expect(Listing.match("abcdef01", in: ids) == .success(ids[0]))
        #expect(Listing.match("abcd", in: ids) == .failure(.ambiguous(["abcd9999", "abcdef01"])))
        #expect(Listing.match("ffff", in: ids) == .failure(.notFound("ffff")))
    }
}

/// `pli open` and `pli favorite` hand the app absolute folders, or say no and send nothing (SPEC 11.13).
@Suite struct OpenRequestTests {
    @Test func aFolderReadsAbsoluteWithoutATrailingSlash() throws {
        let base = FileManager.default.temporaryDirectory.appending(path: "pli-open-\(UUID().uuidString)")
        let worktree = base.appending(path: "atlas/fix")
        try FileManager.default.createDirectory(at: worktree, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: base) }
        let expected = worktree.standardizedFileURL.path
        #expect(FolderPath.resolve("atlas/fix", from: base.path) == expected)
        #expect(FolderPath.resolve("./atlas/fix/", from: base.path) == expected)
        #expect(FolderPath.resolve(worktree.path + "/", from: "/") == expected)
        #expect(FolderPath.resolve("atlas/../atlas/fix", from: base.path) == expected)
    }

    @Test func aPathThatIsNotAFolderIsRefused() throws {
        let base = FileManager.default.temporaryDirectory.appending(path: "pli-open-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: base) }
        try Data().write(to: base.appending(path: "notes.txt"))
        #expect(FolderPath.resolve("notes.txt", from: base.path) == nil)
        #expect(FolderPath.resolve("missing", from: base.path) == nil)
    }
}

final class FakeMailbox: AppMailbox {
    var reply: (ok: Bool, line: String)?
    private(set) var sent: [AppRequest] = []
    func exchange(_ request: AppRequest, timeout: Duration) -> AppAnswer? {
        sent.append(request)
        return reply.map { AppAnswer(id: request.id, ok: $0.ok, line: $0.line) }
    }
}

@Suite struct AppRequestSenderTests {
    @Test func anAnswerSetsTheExitStatus() {
        let mailbox = FakeMailbox()
        mailbox.reply = (true, "pinned atlas")
        #expect(AppRequestSender.send(AppRequest(verb: .favorite(folders: ["/a"], remove: false)), via: mailbox) == 0)
        mailbox.reply = (false, "there is no room 5")
        #expect(AppRequestSender.send(AppRequest(verb: .renameRoom(number: 5, name: "x")), via: mailbox) == 1)
        mailbox.reply = nil
        #expect(AppRequestSender.send(AppRequest(verb: .renameRoom(number: 1, name: "x")), via: mailbox) == 1)
        #expect(mailbox.sent.count == 3)
    }

    @Test func distributedMailboxGivesUpAfterTheTimeout() {
        let unique = "com.chasegobble.pli.test.\(UUID().uuidString)"
        let mailbox = DistributedMailbox(requestName: .init(unique + ".request"), answerName: .init(unique + ".answer"))
        let start = ContinuousClock.now
        #expect(mailbox.exchange(AppRequest(verb: .renameRoom(number: 1, name: "x")), timeout: .milliseconds(200)) == nil)
        #expect(ContinuousClock.now - start < .seconds(1))
    }
}

@Suite struct KeyCommandTests {
    @Test func onlyWorkTakesAProviderKey() {
        #expect(KeyCommand.service(room: 1) == "pli-provider-work")
        #expect(KeyCommand.service(room: 2) == nil)
    }

    @Test func theScriptQuotesTheKeyAndRefusesWhatItCannotQuote() {
        #expect(KeyCommand.securityScript(service: "pli-provider-work", key: "sk-abc_123") ==
            "add-generic-password -U -s \"pli-provider-work\" -a \"pli\" -w \"sk-abc_123\"\n")
        for bad in ["", "a b", "a\"b", "a\\b", "a\u{7}b", String(repeating: "a", count: 4097)] {
            #expect(KeyCommand.securityScript(service: "pli-provider-work", key: bad) == nil)
        }
    }

    @Test func aPastedKeyIsKeptAndNothingElseIs() {
        var stored: [String] = []
        let kept: (String) -> String? = { $0 == "pli-provider-work" ? "sk-abc" : nil }
        #expect(KeyCommand.run(room: 1, read: { "sk-abc\n" }, store: { stored.append($0); return 0 }, kept: kept) == 0)
        #expect(stored.count == 1 && stored[0].contains("-w \"sk-abc\""))
        #expect(KeyCommand.run(room: 1, read: { "  \n" }, store: { _ in 0 }, kept: kept) == 1)
        #expect(KeyCommand.run(room: 1, read: { nil }, store: { _ in 0 }, kept: kept) == 1)
        #expect(KeyCommand.run(room: 1, read: { "sk-abc" }, store: { _ in 45 }, kept: kept) == 1)
        #expect(KeyCommand.run(room: 2, read: { "sk-abc" }, store: { _ in 0 }, kept: kept) == 1)
    }

    /// The Setup agent may run pli's commands without asking, so `pli key` refuses inside Claude Code: the key is typed
    /// only in a terminal the person opens.
    @Test func claudeCodeCannotAskForTheKey() {
        var asked = 0
        let code = KeyCommand.run(
            room: 1, insideClaudeCode: true, read: { asked += 1; return "sk-abc" }, store: { _ in 0 }, kept: { _ in "sk-abc" })
        #expect(code == 1 && asked == 0)
    }

    @Test func aGrokKeyGoesToItsOwnItem() {
        #expect(KeyCommand.grok == KeyCommand.Target(service: "pli-grok-build-api-key", name: "Grok"))
        var stored: [String] = []
        let kept: (String) -> String? = { $0 == "pli-grok-build-api-key" ? "key-abc" : nil }
        #expect(KeyCommand.runGrok(read: { "key-abc\n" }, store: { stored.append($0); return 0 }, kept: kept) == 0)
        #expect(stored == ["add-generic-password -U -s \"pli-grok-build-api-key\" -a \"pli\" -w \"key-abc\"\n"])
        #expect(KeyCommand.runGrok(read: { "" }, store: { _ in 0 }, kept: kept) == 1)
        #expect(KeyCommand.runGrok(read: { "key-new" }, store: { _ in 0 }, kept: kept) == 1, "a key that did not read back")
    }

    /// The Setup agent runs pli's commands, so the key is pasted only where the person runs `pli grok key` themselves.
    @Test func claudeCodeCannotAskForTheGrokKey() {
        var asked = 0
        let code = KeyCommand.runGrok(
            insideClaudeCode: true, read: { asked += 1; return "key-abc" }, store: { _ in 0 }, kept: { _ in "key-abc" })
        #expect(code == 1 && asked == 0)
    }

    @Test func aPipedKeyIsReadToItsEndAndNoFurther() throws {
        let pipe = Pipe()
        pipe.fileHandleForWriting.write(Data("key-abc\n".utf8))
        try pipe.fileHandleForWriting.close()
        #expect(KeyCommand.readPiped(pipe.fileHandleForReading) == "key-abc\n")
        let long = Pipe()
        long.fileHandleForWriting.write(Data(String(repeating: "k", count: KeyCommand.maxKeyBytes + 50).utf8))
        try long.fileHandleForWriting.close()
        let read = try #require(KeyCommand.readPiped(long.fileHandleForReading))
        #expect(read.utf8.count == KeyCommand.maxKeyBytes + 1, "one byte past the longest key, so it reads too long")
        #expect(KeyCommand.securityScript(service: KeyCommand.grok.service, key: read) == nil)
    }

    @Test func aKeyTheKeychainDidNotKeepIsNotReportedKept() {
        #expect(KeyCommand.run(room: 1, read: { "sk-new" }, store: { _ in 0 }, kept: { _ in "sk-old" }) == 1)
        #expect(KeyCommand.run(room: 1, read: { "sk-new" }, store: { _ in 0 }, kept: { _ in nil }) == 1)
    }
}
