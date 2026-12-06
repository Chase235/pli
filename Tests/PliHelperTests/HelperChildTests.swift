import Darwin
import Foundation
import PliClient
import PliProtocol
import Testing
@testable import PliHelperCore

/// A fake `claude` on a PATH that cannot reach the real one, and a shell that ignores `-l` so no login profile
/// can reorder that PATH.
private struct FakeClaude {
    let scratch: String
    let bin: String
    let shell: String
    let home: String

    init(script: String) throws {
        scratch = try TestPaths.scratch("claude")
        bin = scratch + "/bin"
        home = scratch + "/home"
        let shellFolder = scratch + "/a shell's \"dir\""
        for folder in [bin, home, shellFolder] {
            try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        }
        shell = shellFolder + "/sh"
        try TestPaths.writeScript(shell, "#!/bin/sh\nif [ \"$1\" = \"-l\" ]; then shift; fi\nexec /bin/sh \"$@\"\n")
        try TestPaths.writeScript(bin + "/claude", script)
    }

    var environment: [String: String] {
        RunningHelper.environment(home: home, shell: shell, path: bin + ":/usr/bin:/bin")
    }

    /// Fails the test, without starting anything, if a real `claude` could be found.
    func checkNoRealClaude() throws {
        for folder in ["/usr/bin", "/bin"] {
            try #require(!FileManager.default.fileExists(atPath: folder + "/claude"), "a real claude in \(folder)")
        }
    }

    func remove() {
        TestPaths.remove(scratch)
    }
}

private let reportingClaude = #"""
    #!/bin/sh
    stty -icanon -echo min 1 time 0
    printf '\033]7501;?\007'
    bell=$(printf '\007')
    reply=''
    while :; do
      c=$(dd bs=1 count=1 2>/dev/null)
      if [ "$c" = "$bell" ] || [ -z "$c" ]; then break; fi
      reply="$reply$c"
    done
    case "$reply" in
      *'7501;?:states='*) echo probe-ok ;;
      *) echo "probe-bad" ;;
    esac
    stty icanon echo
    read go
    printf '\033]7501;state=working\007'
    printf '\033]7501;state=blocked:kind=permission\007'
    printf '\033]7501;state=done\007'
    echo done-sent
    read next
    printf '\033]7501;state=idle\007'
    echo reports-sent
    read finish
    """#

private func claudeSpec(worktree: String, name: String = "leaf", resume: Bool = false) -> LaunchSpec {
    LaunchSpec(
        session: SessionID(), kind: .claude, worktree: worktree, size: .standard, claudeSession: UUID(), resume: resume,
        name: name)
}

private func index(of state: AgentState, in states: [AgentState], after start: Int = 0) -> Int? {
    states.indices.first { $0 >= start && states[$0] == state }
}

@Suite(.timeLimit(.minutes(2))) struct HelperChildTests {
    @Test func theHelperAnswersTheProbeAndReportsBecomeAgentEvents() throws {
        let fake = try FakeClaude(script: reportingClaude)
        defer { fake.remove() }
        try fake.checkNoRealClaude()
        let helper = try RunningHelper(spec: claudeSpec(worktree: fake.home), environment: fake.environment)
        defer { helper.end() }
        #expect(helper.waitUntilReady())

        let client = try TestClient(helper, role: .interactive)
        try client.attach()
        #expect(try client.pump(until: { $0.outputContains("probe-ok") || $0.text.contains("probe-bad") }))
        #expect(client.text.contains("probe-ok"))

        try client.type("go\n")
        #expect(try client.pump(until: { $0.agentStates.contains(.done(seen: false)) }))
        let doneRevision = try #require(client.events.compactMap { event -> UInt64? in
            if case .agent(.done(seen: false), let revision, _) = event.change { return revision }
            return nil
        }.last)
        try client.send(.ack(Ack(revision: doneRevision)))
        #expect(try client.pump(until: { $0.agentStates.contains(.done(seen: true)) }))
        try client.type("next\n")
        #expect(try client.pump(until: { index(of: .idle, in: $0.agentStates, after: 1) != nil && $0.text.contains("reports-sent") }))

        let states = client.agentStates
        let working = try #require(index(of: .working, in: states))
        let blocked = try #require(index(of: .blocked(.permission), in: states, after: working))
        let done = try #require(index(of: .done(seen: false), in: states, after: blocked))
        let seen = try #require(index(of: .done(seen: true), in: states, after: done))
        #expect(index(of: .idle, in: states, after: seen) != nil)
        let revisions = client.events.compactMap { event -> UInt64? in
            if case .agent(_, let revision, _) = event.change { return revision }
            return nil
        }
        #expect(revisions == revisions.sorted())
        #expect(Set(revisions).count == revisions.count)
    }

    @Test func theNameTheShellAndTheWorktreeSurviveQuoting() throws {
        let fake = try FakeClaude(script: "#!/bin/sh\nfor a in \"$@\"; do printf '[%s]' \"$a\"; done\necho\nprintf 'pwd=[%s]\\n' \"$(pwd -P)\"\necho args-done\n")
        defer { fake.remove() }
        try fake.checkNoRealClaude()
        let worktree = fake.scratch + "/work tree 'q' \"dq\" ü"
        try FileManager.default.createDirectory(atPath: worktree, withIntermediateDirectories: true)
        let name = #"it's "the" leaf ü 🧵 $HOME `x` \n"#
        let spec = claudeSpec(worktree: worktree, name: name, resume: true)
        let helper = try RunningHelper(spec: spec, environment: fake.environment)
        defer { helper.end() }
        #expect(helper.waitUntilReady())

        let client = try TestClient(helper, role: .viewer)
        try client.attach()
        #expect(try client.pump(untilText: "args-done"))
        let claude = try #require(spec.claudeSession).uuidString.lowercased()
        #expect(client.text.contains("[--resume][\(claude)][-n][\(name)]"))
        #expect(client.text.contains("pwd=[\(worktree)]"))
    }

    @Test func theChildSeesPliAsItsTerminalAndNoOtherTerminalsVariables() throws {
        let scratch = try TestPaths.scratch("env")
        defer { TestPaths.remove(scratch) }
        let script = scratch + "/envdump"
        try TestPaths.writeScript(script, "#!/bin/sh\nenv | sort\necho env-done\nread finish\n")
        var environment = RunningHelper.environment(home: scratch, shell: script)
        environment.merge([
            "CLAUDECODE": "1", "CLAUDE_CODE_ENTRYPOINT": "cli", "TERN_SESSION": "t", "WARP_HONOR_PS1": "1",
            "ITERM_SESSION_ID": "w0", "GHOSTTY_RESOURCES_DIR": "/g", "KITTY_WINDOW_ID": "1", "WEZTERM_PANE": "2",
            "TERM": "xterm-ghostty", "TERM_PROGRAM": "ghostty", "ANTHROPIC_API_KEY": "sk-test-secret",
            "SSH_AUTH_SOCK": "/tmp/agent.sock",
        ]) { $1 }
        let spec = LaunchSpec(session: SessionID(), kind: .shell, worktree: scratch, size: .standard)
        let helper = try RunningHelper(spec: spec, environment: environment)
        defer { helper.end() }
        #expect(helper.waitUntilReady())

        let client = try TestClient(helper, role: .viewer)
        try client.attach()
        #expect(try client.pump(untilText: "env-done"))
        let lines = Set(client.text.components(separatedBy: "\r\n"))
        for expected in [
            "TERM=xterm-256color", "COLORTERM=truecolor", "TERM_PROGRAM=pli", "TERM_PROGRAM_VERSION=\(Release.version)",
            "PLI_SESSION=\(spec.session)", "PLI_SOCKET=\(helper.socket)", "ANTHROPIC_API_KEY=sk-test-secret",
            "SSH_AUTH_SOCK=/tmp/agent.sock", "FORCE_HYPERLINK=1", "CLAUDE_CODE_FORCE_SYNC_OUTPUT=1",
            "CLAUDE_CODE_FORCE_STRIKETHROUGH=1",
        ] {
            #expect(lines.contains(expected), "\(expected)")
        }
        for gone in ["CLAUDECODE=", "CLAUDE_CODE_ENTRYPOINT=", "TERN_", "WARP_", "ITERM_", "GHOSTTY_", "KITTY_", "WEZTERM_"] {
            #expect(!lines.contains { $0.hasPrefix(gone) }, "\(gone)")
        }
    }

    @Test func aClaudeKilledMidTurnLeavesTheLeafIdleAtTheShell() throws {
        let fake = try FakeClaude(script: "#!/bin/sh\nprintf '\\033]7501;state=working\\007'\necho turn-started\nread go\nkill -9 $$\n")
        defer { fake.remove() }
        try fake.checkNoRealClaude()
        let helper = try RunningHelper(spec: claudeSpec(worktree: fake.home), environment: fake.environment)
        defer { helper.end() }
        #expect(helper.waitUntilReady())
        let client = try TestClient(helper, role: .interactive)
        try client.attach()

        #expect(try client.pump(until: { $0.outputContains("turn-started") && $0.agentStates.last == .working }))
        try client.type("go\n")
        #expect(try client.pump(until: { $0.agentStates.last == .idle }), "\(client.agentStates)")
        try client.type("echo shell-$((4+4))\n")
        #expect(try client.pump(untilText: "shell-8"))
        #expect(client.agentStates.last == .idle)
    }

    @Test func titleDirectoryBellNotificationAndProgressBecomeEvents() throws {
        let home = try TestPaths.scratch("home")
        defer { TestPaths.remove(home) }
        let helper = try RunningHelper.shell(home: home)
        defer { helper.end() }
        #expect(helper.waitUntilReady())

        let client = try TestClient(helper, role: .interactive)
        try client.attach()
        try client.type(#"printf '\033]2;my title\007\033]7;file://host/tmp/a%%20b\007\007\033]9;hello there\007\033]9;4;1;50\007'; echo events-$((7+7))"# + "\n")
        #expect(try client.pump(untilText: "events-14"))
        #expect(try client.pump(until: { client in client.events.contains { $0.change == .progress(ProgressReport(state: .normal, percent: 50)) } }))
        let changes = client.events.map(\.change)
        #expect(changes.contains(.title("my title")))
        #expect(changes.contains(.workingDirectory("/tmp/a b")))
        #expect(changes.contains(.bell))
        #expect(changes.contains(.notification(DesktopNotification(title: "", body: "hello there"))))
        #expect(changes.contains(.progress(ProgressReport(state: .normal, percent: 50))))
        #expect(client.agentStates.contains(.alerted))
        let stamps = client.events.map(\.stamp.sequence)
        #expect(stamps == Array(stamps.sorted()))
        let order = changes.compactMap { change -> Int? in
            switch change {
            case .title: 0
            case .workingDirectory: 1
            case .bell: 2
            case .notification: 3
            case .progress: 4
            default: nil
            }
        }
        #expect(order == [0, 1, 2, 3, 4])

        let fresh = try TestClient(helper, role: .events)
        try fresh.attach(output: false)
        let state = try #require(fresh.states.first)
        #expect(state.title == "my title")
        #expect(state.workingDirectory == "/tmp/a b")
        #expect(state.progress == ProgressReport(state: .normal, percent: 50))
        #expect(state.stamp.sequence == stamps.last)
    }

    @Test(.enabled(if: FileManager.default.isExecutableFile(atPath: "/usr/bin/perl")))
    func aProgramInFrontIsNamedAndItsExitIsSeen() throws {
        let home = try TestPaths.scratch("home")
        defer { TestPaths.remove(home) }
        let helper = try RunningHelper.shell(home: home)
        defer { helper.end() }
        #expect(helper.waitUntilReady())

        let client = try TestClient(helper, role: .interactive)
        try client.attach()
        try client.type(#"perl -e '$|=1; select(undef,undef,undef,0.6); print "tick\n"; sleep 30'"# + "\n")
        let named = { (client: TestClient) -> Bool in
            client.events.contains { if case .foreground(let name?) = $0.change { return name.hasPrefix("perl") } else { return false } }
        }
        #expect(try client.pump(until: { named($0) && $0.agentStates.last == .working }), "\(client.events.map(\.change))")
        try client.type("\u{3}")
        #expect(try client.pump(until: { client in
            client.agentStates.last == .idle && client.events.contains { $0.change == .foreground(nil) }
        }), "\(client.events.map(\.change))")
    }
}
