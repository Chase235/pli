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
        (["open", "."], .open(folder: ".")),
        (["open", "/src/atlas/.claude/worktrees/fix"], .open(folder: "/src/atlas/.claude/worktrees/fix")),
    ])
    func readsEveryForm(arguments: [String], expected: CLICommand) {
        #expect(CLICommand.parse(arguments) == .success(expected))
    }

    @Test(arguments: [
        ["frobnicate"], ["list", "extra"], ["attach"], ["attach", "xyz"], ["attach", "abc", "def"],
        ["attach", "--write"], ["attach", "123456789"], ["attach", ""], ["version", "now"], ["open"], ["open", ""], ["open", "a", "b"],
    ])
    func refusesWhatItDoesNotKnow(arguments: [String]) {
        guard case .failure = CLICommand.parse(arguments) else {
            Issue.record("accepted \(arguments)")
            return
        }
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

/// `pli open` hands the app an absolute folder, or says no and sends nothing (SPEC 7).
@Suite struct OpenRequestTests {
    @Test func aFolderReadsAbsoluteWithoutATrailingSlash() throws {
        let base = FileManager.default.temporaryDirectory.appending(path: "pli-open-\(UUID().uuidString)")
        let worktree = base.appending(path: "atlas/fix")
        try FileManager.default.createDirectory(at: worktree, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: base) }
        let expected = worktree.standardizedFileURL.path
        #expect(OpenRequest.resolve("atlas/fix", from: base.path) == expected)
        #expect(OpenRequest.resolve("./atlas/fix/", from: base.path) == expected)
        #expect(OpenRequest.resolve(worktree.path + "/", from: "/") == expected)
        #expect(OpenRequest.resolve("atlas/../atlas/fix", from: base.path) == expected)
    }

    @Test func aPathThatIsNotAFolderIsRefused() throws {
        let base = FileManager.default.temporaryDirectory.appending(path: "pli-open-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: base) }
        try Data().write(to: base.appending(path: "notes.txt"))
        #expect(OpenRequest.resolve("notes.txt", from: base.path) == nil)
        #expect(OpenRequest.resolve("missing", from: base.path) == nil)
        #expect(OpenRequest.send("missing", from: base.path) == 66)
    }
}
