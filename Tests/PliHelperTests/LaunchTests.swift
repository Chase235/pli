import Darwin
import Foundation
import PliProtocol
import Testing
@testable import PliHelperCore

private let sessionText = "6f9619ff-8b86-d011-b42d-00c04fc964ff"
private let claudeText = "0a1b2c3d-4e5f-4061-8273-8495a6b7c8d9"
private let session = SessionID(sessionText) ?? SessionID()
private let claude = UUID(uuidString: claudeText) ?? UUID()

private let awkward = [
    "plain", "with space", "it's", "\"double\"", "back\\slash", "two\\\\slashes", "$HOME", "`date`", "$(date)",
    "!bang", "*glob?[a]", "ünïcödé 🧵", "line\nbreak", "", "-n", "tab\there", "semi;colon&amp|pipe>out<in",
    "'", "''", "a'b'c", "~user", "#hash", "{a,b}", "%s",
]

private func shellOutput(_ shell: String, _ script: String) throws -> String {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: shell)
    process.arguments = ["-c", script]
    process.environment = ["PATH": "/usr/bin:/bin"]
    let pipe = Pipe()
    process.standardOutput = pipe
    try process.run()
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return String(decoding: data, as: UTF8.self)
}

@Suite struct ShellQuoteTests {
    @Test(arguments: ["/bin/sh", "/bin/bash", "/bin/zsh", "/bin/dash"])
    func everyAwkwardStringSurvivesARealShell(shell: String) throws {
        try #require(FileManager.default.isExecutableFile(atPath: shell))
        for text in awkward {
            let quoted = ShellQuote.quote(text, for: .posix)
            #expect(try shellOutput(shell, "printf '%s|' \(quoted)") == text + "|", "\(shell): \(quoted)")
        }
    }

    @Test func safeWordsStayBare() {
        #expect(ShellQuote.quote("claude", for: .posix) == "claude")
        #expect(ShellQuote.quote("/bin/zsh", for: .posix) == "/bin/zsh")
        #expect(ShellQuote.quote("a-b_c.d,e:f@g%h+i", for: .fish) == "a-b_c.d,e:f@g%h+i")
    }

    @Test func posixQuotesCloseAndReopenAroundAQuote() {
        #expect(ShellQuote.quote("it's", for: .posix) == #"'it'\''s'"#)
        #expect(ShellQuote.quote("", for: .posix) == "''")
        #expect(ShellQuote.quote("a b", for: .posix) == "'a b'")
    }

    @Test func fishEscapesBackslashesAndQuotesInsideItsQuotes() {
        #expect(ShellQuote.quote("it's", for: .fish) == #"'it\'s'"#)
        #expect(ShellQuote.quote(#"a\b"#, for: .fish) == #"'a\\b'"#)
        #expect(ShellQuote.quote("$x y", for: .fish) == "'$x y'")
    }

    @Test func theDialectFollowsTheShellsName() {
        #expect(ShellDialect(shell: "/opt/homebrew/bin/fish") == .fish)
        #expect(ShellDialect(shell: "/bin/zsh") == .posix)
        #expect(ShellDialect(shell: "/usr/local/bin/fishy") == .posix)
    }
}

@Suite struct LoginCommandTests {
    private func launch(_ kind: LaunchSpec.Kind, name: String = "my leaf", resume: Bool = false) -> LaunchSpec {
        LaunchSpec(
            session: session, kind: kind, worktree: "/tmp", size: TerminalSize(columns: 80, rows: 24) ?? TerminalSize(columns: 1, rows: 1)!,
            claudeSession: kind == .claude ? claude : nil, resume: resume, name: name)
    }

    @Test func aShellSessionIsTheLoginShellAlone() {
        #expect(LoginCommand.arguments(for: launch(.shell), shell: "/bin/zsh") == ["/bin/zsh", "-l"])
    }

    @Test func aClaudeSessionFallsBackToTheShell() {
        let arguments = LoginCommand.arguments(for: launch(.claude), shell: "/bin/zsh")
        #expect(arguments == ["/bin/zsh", "-l", "-c", "claude --session-id \(claudeText) -n 'my leaf'; exec /bin/zsh -l"])
    }

    @Test func resumingPassesTheClaudeSessionToResume() {
        let arguments = LoginCommand.arguments(for: launch(.claude, resume: true), shell: "/bin/zsh")
        #expect(arguments.last == "claude --resume \(claudeText) -n 'my leaf'; exec /bin/zsh -l")
    }

    @Test func heldVariablesComeBackAfterTheLoginShellAndOnlyByName() {
        var spec = launch(.claude)
        spec.environment = ["ANTHROPIC_AUTH_TOKEN": "k-secret"]
        spec.held = ["ANTHROPIC_AUTH_TOKEN", "ANTHROPIC_API_KEY"]
        let arguments = LoginCommand.arguments(for: spec, shell: "/bin/zsh")
        #expect(arguments.last?.hasPrefix(LoginCommand.restore(spec.held, for: .posix)) == true)
        #expect(arguments.last?.hasSuffix("claude --session-id \(claudeText) -n 'my leaf'; exec /bin/zsh -l") == true)
        #expect(!arguments.contains { $0.contains("k-secret") }, "a held value never goes into an argument")
        #expect(LoginCommand.arguments(for: launch(.shell), shell: "/bin/zsh") == ["/bin/zsh", "-l"], "a shell frame is as it was")
        let environment = ChildEnvironment.build(
            from: ["ANTHROPIC_AUTH_TOKEN": "k-secret", "PLI_HELD_STALE": "x"], session: session, socket: "/tmp/s", shell: "/bin/zsh",
            held: spec.held)
        #expect(environment.contains("PLI_HELD_ANTHROPIC_AUTH_TOKEN=k-secret"))
        #expect(!environment.contains { $0.hasPrefix("PLI_HELD_ANTHROPIC_API_KEY=") || $0.hasPrefix("PLI_HELD_STALE=") })
    }

    @Test(arguments: ["/bin/zsh", "/bin/sh"])
    func theRestoreUndoesWhatStartupFilesSet(shell: String) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: shell)
        let held = ["ANTHROPIC_AUTH_TOKEN", "ANTHROPIC_API_KEY"]
        // Standing in for a startup file, the line before the restore sets both again.
        let script = "export ANTHROPIC_AUTH_TOKEN=from-startup ANTHROPIC_API_KEY=from-startup; " + LoginCommand.restore(held, for: .posix)
            + " printf '%s|%s|%s' \"${ANTHROPIC_AUTH_TOKEN-unset}\" \"${ANTHROPIC_API_KEY-unset}\" \"${PLI_HELD_ANTHROPIC_AUTH_TOKEN-gone}\""
        process.arguments = ["-c", script]
        process.environment = ["PATH": "/usr/bin:/bin", "PLI_HELD_ANTHROPIC_AUTH_TOKEN": "k-launch"]
        let output = Pipe()
        process.standardOutput = output
        try process.run()
        process.waitUntilExit()
        let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        #expect(text == "k-launch|unset|gone")
    }

    @Test func aHeldNameMustBeAShellName() {
        var spec = launch(.claude)
        spec.held = ["BAD;NAME"]
        #expect(throws: LaunchSpec.Problem.invalidEnvironment(name: "BAD;NAME")) { try spec.validate() }
        spec.held = ["GOOD_NAME1"]
        let back = try? LaunchSpec(json: Array((try? spec.encoded())?.utf8 ?? "".utf8))
        #expect(back?.held == ["GOOD_NAME1"])
    }

    @Test func anEmptyNameIsLeftOut() {
        let arguments = LoginCommand.arguments(for: launch(.claude, name: ""), shell: "/bin/zsh")
        #expect(arguments.last == "claude --session-id \(claudeText); exec /bin/zsh -l")
    }

    @Test func theCommandRunsWithAwkwardNamesAndShellPaths() throws {
        let scratch = try TestPaths.scratch("login")
        defer { TestPaths.remove(scratch) }
        let bin = scratch + "/bin"
        let shellFolder = scratch + "/a shell's \"home\" ü"
        try FileManager.default.createDirectory(atPath: bin, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(atPath: shellFolder, withIntermediateDirectories: true)
        try TestPaths.writeScript(bin + "/claude", "#!/bin/sh\nfor a in \"$@\"; do printf '[%s]' \"$a\"; done\necho\n")
        let shell = shellFolder + "/sh"
        try TestPaths.writeScript(shell, "#!/bin/sh\necho \"shell $*\"\n")
        for name in awkward where !name.isEmpty && !name.contains("\n") && !name.contains("\t") {
            let command = try #require(LoginCommand.arguments(for: launch(.claude, name: name), shell: shell).last)
            let output = try shellOutput("/bin/sh", "PATH='\(bin)':/usr/bin:/bin; \(command)")
            #expect(output == "[--session-id][\(claudeText)][-n][\(name)]\nshell -l\n", "\(name)")
        }
    }
}

@Suite struct ChildEnvironmentTests {
    private let base = [
        "PATH": "/usr/bin:/bin", "HOME": "/Users/me", "SHELL": "/bin/zsh", "LANG": "en_US.UTF-8",
        "TERM": "xterm-ghostty", "COLORTERM": "24bit", "TERM_PROGRAM": "ghostty", "TERM_PROGRAM_VERSION": "1.4.0",
        "CLAUDECODE": "1", "CLAUDE_CODE_ENTRYPOINT": "cli", "CLAUDE_CONFIG_DIR": "/Users/me/.claude-work",
        "TERN_SESSION": "x", "WARP_IS_LOCAL_SHELL_SESSION": "1", "ITERM_SESSION_ID": "w0t0p0", "ITERM_PROFILE": "Default",
        "GHOSTTY_RESOURCES_DIR": "/Applications/Ghostty.app", "KITTY_WINDOW_ID": "3", "WEZTERM_PANE": "4",
        "ANTHROPIC_API_KEY": "sk-secret", "SSH_AUTH_SOCK": "/private/tmp/agent", "GITHUB_TOKEN": "ghp_secret",
        "PLI_SESSION": "stale", "KITTYCAT": "kept", "MY_TERN_": "kept",
    ]

    private func built() -> [String: String] {
        let entries = ChildEnvironment.build(from: base, session: session, socket: "/tmp/pli/6f9619ff.sock", shell: "/bin/zsh")
        var map: [String: String] = [:]
        for entry in entries {
            let parts = entry.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            map[String(parts[0])] = String(parts[1])
        }
        return map
    }

    @Test func namesPliAsTheTerminal() {
        let environment = built()
        #expect(environment["TERM"] == "xterm-256color")
        #expect(environment["COLORTERM"] == "truecolor")
        #expect(environment["TERM_PROGRAM"] == "pli")
        #expect(environment["TERM_PROGRAM_VERSION"] == Release.version)
        #expect(environment["PLI_SESSION"] == sessionText)
        #expect(environment["PLI_SOCKET"] == "/tmp/pli/6f9619ff.sock")
    }

    @Test func turnsOnClaudeCodesFullFeatureSetInAnUnknownTerminal() {
        let environment = built()
        #expect(environment["FORCE_HYPERLINK"] == "1")
        #expect(environment["CLAUDE_CODE_FORCE_SYNC_OUTPUT"] == "1")
        #expect(environment["CLAUDE_CODE_FORCE_STRIKETHROUGH"] == "1")
    }

    @Test func removesWhatWouldMakeAChildThinkItRunsElsewhere() {
        let environment = built()
        for name in ["CLAUDECODE", "CLAUDE_CODE_ENTRYPOINT", "TERN_SESSION", "WARP_IS_LOCAL_SHELL_SESSION", "ITERM_SESSION_ID",
                     "ITERM_PROFILE", "GHOSTTY_RESOURCES_DIR", "KITTY_WINDOW_ID", "WEZTERM_PANE"] {
            #expect(environment[name] == nil, "\(name)")
        }
    }

    @Test func leavesCredentialsAndEverythingElseAlone() {
        let environment = built()
        for name in ["ANTHROPIC_API_KEY", "SSH_AUTH_SOCK", "GITHUB_TOKEN", "CLAUDE_CONFIG_DIR", "PATH", "HOME", "LANG", "KITTYCAT", "MY_TERN_"] {
            #expect(environment[name] == base[name], "\(name)")
        }
        #expect(environment["SHELL"] == "/bin/zsh")
    }

    @Test func setsShellWhenTheResolvedShellDiffers() {
        let entries = ChildEnvironment.build(from: ["PATH": "/bin"], session: session, socket: "/s", shell: "/bin/sh")
        #expect(entries.contains("SHELL=/bin/sh"))
    }

    @Test func entriesAreSortedAndPassableToExec() {
        let entries = ChildEnvironment.build(
            from: base.merging(["": "x", "A=B": "y", "NUL": "a\u{0}b"]) { $1 }, session: session, socket: "/s", shell: "/bin/zsh")
        #expect(entries == entries.sorted())
        #expect(!entries.contains { $0.hasPrefix("=") || $0.hasPrefix("A=B") || $0.hasPrefix("NUL=") })
    }
}

@Suite struct ShellResolverTests {
    private let executable: @Sendable (String) -> Bool = { ["/bin/zsh", "/bin/sh", "/opt/homebrew/bin/fish"].contains($0) }

    @Test func prefersShellFromTheEnvironment() {
        #expect(ShellResolver.resolve(environment: ["SHELL": "/opt/homebrew/bin/fish"], isExecutable: executable, accountShell: { "/bin/zsh" }) == "/opt/homebrew/bin/fish")
    }

    @Test(arguments: [[:], ["SHELL": "zsh"], ["SHELL": "/nonexistent/shell"], ["SHELL": ""]])
    func fallsBackToTheAccountsShell(environment: [String: String]) {
        #expect(ShellResolver.resolve(environment: environment, isExecutable: executable, accountShell: { "/bin/zsh" }) == "/bin/zsh")
    }

    @Test func fallsBackToZshThenSh() {
        #expect(ShellResolver.resolve(environment: [:], isExecutable: executable, accountShell: { nil }) == "/bin/zsh")
        #expect(ShellResolver.resolve(environment: [:], isExecutable: { $0 == "/bin/sh" }, accountShell: { "/bin/zsh" }) == "/bin/sh")
    }

    @Test func readsTheAccountShellFromTheUserDatabase() {
        let shell = ShellResolver.accountShell()
        #expect(shell?.hasPrefix("/") == true)
    }
}

@Suite struct WorkingDirectoryTests {
    @Test(arguments: [
        ("/tmp/plain", "/tmp/plain"),
        ("file:///tmp/a%20b", "/tmp/a b"),
        ("file://host.local/Users/me/my%20dir", "/Users/me/my dir"),
        ("file://host/%C3%BCn%C3%AF", "/ünï"),
        ("kitty-shell-cwd://host/tmp/raw%20kept", "/tmp/raw%20kept"),
    ])
    func readsTheReportedPath(report: String, path: String) {
        #expect(WorkingDirectory.path(fromReport: report) == path)
    }

    @Test(arguments: ["", "relative/path", "file://host", "file://host/bad%zz", "file://host/bad%C3", "http://host/tmp", "file:relative"])
    func ignoresWhatIsNotAnAbsolutePath(report: String) {
        #expect(WorkingDirectory.path(fromReport: report) == nil)
    }
}

extension LoginCommandTests {
    @Test func setupArgumentsSurviveSpacesAndQuotes() throws {
        let claude = UUID()
        let size = try #require(TerminalSize(columns: 80, rows: 24))
        let spec = LaunchSpec(session: SessionID(), kind: .claude, worktree: "/Users/Ann Lee", size: size, claudeSession: claude,
            claudeArguments: ["-n", "Setup", "--append-system-prompt-file", "/Users/Ann Lee/Library/Application Support/pli/setup.md",
                              "--allowedTools", "Bash('/Users/Ann O'\\''Neil/pli' *)", "--", "Show me around pli."])
        let command = LoginCommand.arguments(for: spec, shell: "/bin/zsh")[3]
        #expect(command.hasPrefix("claude --session-id \(claude.uuidString.lowercased()) -n Setup --append-system-prompt-file '/Users/Ann Lee/Library/Application Support/pli/setup.md' --allowedTools "))
        #expect(command.hasSuffix(" -- 'Show me around pli.'; exec /bin/zsh -l"))
    }
}
