import Foundation
import PliProtocol
import Testing

private let sessionText = "6f9619ff-8b86-d011-b42d-00c04fc964ff"
private let claudeText = "0a1b2c3d-4e5f-4061-8273-8495a6b7c8d9"
private let session = SessionID(sessionText) ?? SessionID()
private let claude = UUID(uuidString: claudeText) ?? UUID()

private func spec(_ json: String) throws(LaunchSpec.Problem) -> LaunchSpec {
    try LaunchSpec(json: Array(json.utf8))
}

private let fullJSON = """
    {"session":"\(sessionText)","kind":"claude","worktree":"/Users/me/repo","columns":120,"rows":40,
    "cellWidth":16,"cellHeight":31,"scrollback":4096,"claudeSession":"\(claudeText)","resume":true,"name":"fix the parser"}
    """

@Suite struct LaunchSpecTests {
    @Test func readsEveryField() throws {
        let launch = try spec(fullJSON)
        #expect(launch.session == session)
        #expect(launch.kind == .claude)
        #expect(launch.worktree == "/Users/me/repo")
        #expect(launch.size == TerminalSize(columns: 120, rows: 40, cellWidth: 16, cellHeight: 31))
        #expect(launch.scrollbackBytes == 4096)
        #expect(launch.claudeSession == claude)
        #expect(launch.resume)
        #expect(launch.name == "fix the parser")
        #expect(launch.sessionKind == .claude(session: claude))
    }

    @Test func optionalFieldsTakeTheirDefaults() throws {
        let launch = try spec(#"{"session":"\#(sessionText)","kind":"shell","worktree":"/tmp","columns":80,"rows":24}"#)
        #expect(launch.scrollbackBytes == 10 << 20)
        #expect(launch.size.cellWidth == 0)
        #expect(launch.claudeSession == nil)
        #expect(!launch.resume)
        #expect(launch.name == "")
        #expect(launch.sessionKind == .shell)
    }

    @Test func roundTripsThroughItsEncoding() throws {
        let launch = try spec(fullJSON)
        #expect(try LaunchSpec(json: Array(launch.encoded().utf8)) == launch)
    }

    @Test(arguments: [
        (#"{"kind":"shell","worktree":"/tmp","columns":80,"rows":24}"#, "missing session"),
        (#"{"session":"nope","kind":"shell","worktree":"/tmp","columns":80,"rows":24}"#, "bad session"),
        (#"{"session":"S","kind":"fish","worktree":"/tmp","columns":80,"rows":24}"#, "unknown kind"),
        (#"{"session":"S","kind":"shell","worktree":"/tmp","columns":0,"rows":24}"#, "zero columns"),
        (#"{"session":"S","kind":"shell","worktree":"/tmp","columns":80,"rows":70000}"#, "rows out of range"),
        (#"{"session":"S","kind":"shell","worktree":"/tmp","columns":80}"#, "missing rows"),
        ("not json", "garbage"),
        ("", "empty"),
    ])
    func refusesWhatItCannotRead(json: String, label: String) {
        #expect(throws: LaunchSpec.Problem.self, "\(label)") {
            _ = try spec(json.replacingOccurrences(of: "\"S\"", with: "\"\(sessionText)\""))
        }
    }

    /// pli-helper prints this reason as it exits, so a grid too large must not be called too small.
    @Test(arguments: [(2049, 24), (80, 1025), (0, 24), (80, 0)])
    func aGridOutsideTheBoundsIsRefusedWithBothBounds(columns: Int, rows: Int) {
        let json = #"{"session":"\#(sessionText)","kind":"shell","worktree":"/tmp","columns":\#(columns),"rows":\#(rows)}"#
        #expect(throws: LaunchSpec.Problem.undecodable("columns must be 1 to 2048 and rows 1 to 1024")) { _ = try spec(json) }
    }

    @Test func refusesWhatAHelperCouldNotRun() throws {
        var launch = try spec(fullJSON)
        launch.worktree = "relative/path"
        #expect(throws: LaunchSpec.Problem.relativeWorktree("relative/path")) { try launch.validate() }
        launch.worktree = "/a\u{0}b"
        #expect(throws: LaunchSpec.Problem.invalidText(field: "worktree")) { try launch.validate() }
        launch.worktree = "/tmp"
        launch.name = "two\nlines"
        #expect(throws: LaunchSpec.Problem.invalidText(field: "name")) { try launch.validate() }
        launch.name = String(repeating: "é", count: 200)
        #expect(throws: LaunchSpec.Problem.nameTooLong(bytes: 400)) { try launch.validate() }
        launch.name = "ok"
        launch.scrollbackBytes = -1
        #expect(throws: LaunchSpec.Problem.invalidScrollback(-1)) { try launch.validate() }
        launch.scrollbackBytes = 4096
        launch.claudeSession = nil
        #expect(throws: LaunchSpec.Problem.missingClaudeSession) { try launch.validate() }
        launch.kind = .shell
        try launch.validate()
    }

    @Test func decodingValidatesToo() {
        let relative = fullJSON.replacingOccurrences(of: "/Users/me/repo", with: "repo")
        #expect(throws: LaunchSpec.Problem.relativeWorktree("repo")) { _ = try spec(relative) }
        let noClaude = fullJSON.replacingOccurrences(of: #""claudeSession":"\#(claudeText)","#, with: "")
        #expect(throws: LaunchSpec.Problem.missingClaudeSession) { _ = try spec(noClaude) }
    }

    @Test func carriesTheSessionsEnvironmentWhenGiven() throws {
        let json = #"{"session":"\#(sessionText)","kind":"shell","worktree":"/tmp","columns":80,"rows":24,"environment":{"HOME":"/Users/me","PATH":"/usr/bin:/bin","EMPTY":""}}"#
        let launch = try spec(json)
        #expect(launch.environment == ["HOME": "/Users/me", "PATH": "/usr/bin:/bin", "EMPTY": ""])
        #expect(try LaunchSpec(json: Array(launch.encoded().utf8)) == launch)
        let without = try spec(#"{"session":"\#(sessionText)","kind":"shell","worktree":"/tmp","columns":80,"rows":24}"#)
        #expect(without.environment == nil)
        #expect(!(try without.encoded()).contains("environment"))
    }

    @Test(arguments: ["", "A=B", "NUL\u{0}NAME"])
    func refusesAnEnvironmentNameNoProcessCanTake(name: String) throws {
        var launch = try spec(fullJSON)
        launch.environment = ["PATH": "/bin", name: "x"]
        #expect(throws: LaunchSpec.Problem.invalidEnvironment(name: name)) { try launch.validate() }
    }

    @Test func refusesAnEnvironmentValueWithANul() throws {
        var launch = try spec(fullJSON)
        launch.environment = ["PATH": "/bin", "BAD": "a\u{0}b"]
        #expect(throws: LaunchSpec.Problem.invalidEnvironment(name: "BAD")) { try launch.validate() }
    }

    @Test func aSpecHoldsALargeEnvironment() throws {
        var launch = try spec(fullJSON)
        launch.environment = ["BIG": String(repeating: "y", count: 300 << 10)]
        #expect(try LaunchSpec(json: Array(launch.encoded().utf8)) == launch)
    }

    @Test func refusesAnOversizedSpec() {
        let huge = [UInt8](repeating: 0x20, count: LaunchSpec.maxBytes + 1)
        #expect(throws: LaunchSpec.Problem.tooLarge(bytes: LaunchSpec.maxBytes + 1)) { _ = try LaunchSpec(json: huge) }
    }
}

extension LaunchSpecTests {
    @Test func carriesFirstStartArgumentsForANewClaudeSession() throws {
        let size = try #require(TerminalSize(columns: 80, rows: 24))
        let spec = LaunchSpec(session: SessionID(), kind: .claude, worktree: "/tmp", size: size, claudeSession: UUID(),
                              claudeArguments: ["--model", "sonnet"])
        #expect(try LaunchSpec(json: Array(spec.encoded().utf8)).claudeArguments == ["--model", "sonnet"])
    }

    @Test func refusesFirstStartArgumentsOnAResumeOrAShell() throws {
        let size = try #require(TerminalSize(columns: 80, rows: 24))
        let resumed = LaunchSpec(session: SessionID(), kind: .claude, worktree: "/tmp", size: size, claudeSession: UUID(),
                                 resume: true, claudeArguments: ["--model", "sonnet"])
        #expect(throws: LaunchSpec.Problem.claudeArgumentsNotAllowed) { try resumed.validate() }
        let shell = LaunchSpec(session: SessionID(), kind: .shell, worktree: "/tmp", size: size, claudeArguments: ["x"])
        #expect(throws: LaunchSpec.Problem.claudeArgumentsNotAllowed) { try shell.validate() }
        let control = LaunchSpec(session: SessionID(), kind: .claude, worktree: "/tmp", size: size, claudeSession: UUID(),
                                 claudeArguments: ["a\u{1b}b"])
        #expect(throws: LaunchSpec.Problem.invalidText(field: "claudeArguments")) { try control.validate() }
    }

    @Test func readsAnOlderSpecWithoutThem() throws {
        let json = #"{"columns":80,"kind":"shell","rows":24,"session":"\#(SessionID())","worktree":"/tmp"}"#
        #expect(try LaunchSpec(json: Array(json.utf8)).claudeArguments == [])
    }
}
