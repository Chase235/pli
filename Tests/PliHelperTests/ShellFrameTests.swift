import Darwin
import Foundation
import PliClient
import PliProtocol
import Testing
@testable import PliHelperCore

/// A program that reports as Claude Code does and needs no Claude Code: it asks the terminal for OSC 7501, then
/// walks working, blocked and done as it is answered.
let scriptedAgent = #"""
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
      *) echo probe-bad ;;
    esac
    stty icanon echo
    printf '\033]7501;state=working\007'
    echo turn-started
    read go
    printf '\033]7501;state=blocked:kind=permission\007'
    echo asking
    read answer
    printf '\033]7501;state=done\007'
    echo finished
    read bye
    """#

private func interactive(_ helper: RunningHelper) throws -> TestClient {
    #expect(helper.waitUntilReady())
    let client = try TestClient(helper, role: .interactive)
    try client.attach()
    return client
}

@Suite(.timeLimit(.minutes(2))) struct ShellFrameTests {
    @Test(.enabled(if: ["sh", "zsh", "bash"].contains(Account.loginShell().map { String($0.split(separator: "/").last ?? "") } ?? "")))
    func aShellFrameRunsTheAccountsLoginShellInItsWorktree() throws {
        let home = try TestPaths.scratch("home")
        defer { TestPaths.remove(home) }
        let worktree = home + "/work tree"
        try FileManager.default.createDirectory(atPath: worktree, withIntermediateDirectories: true)
        let account = try #require(Account.loginShell())
        var environment = RunningHelper.environment(home: home)
        environment["SHELL"] = nil
        let spec = LaunchSpec(session: SessionID(), kind: .shell, worktree: worktree, size: .standard)
        let helper = try RunningHelper(spec: spec, environment: environment)
        defer { helper.end() }
        let client = try interactive(helper)

        try client.type("pwd -P; echo shell-is=$SHELL; ps -o args= -p $$\n")
        #expect(try client.pump(until: { $0.text.contains("\r\n" + account + " -l\r\n") }), "\(client.text)")
        #expect(client.text.contains("\r\n" + worktree + "\r\n"), "\(client.text)")
        #expect(client.text.contains("\r\n" + account + " -l\r\n"), "the shell is not a login shell: \(client.text)")
    }

    @Test func aScriptedProgramStartedFromAShellFrameMovesItsAgentState() throws {
        let home = try TestPaths.scratch("home")
        defer { TestPaths.remove(home) }
        try TestPaths.writeScript(home + "/agent.sh", scriptedAgent)
        let helper = try RunningHelper.shell(home: home, worktree: home)
        defer { helper.end() }
        let client = try interactive(helper)
        #expect(client.states.last?.agent == .idle)

        try client.type("./agent.sh\n")
        #expect(try client.pump(until: { $0.text.contains("probe-ok") || $0.text.contains("probe-bad") }), "\(client.text)")
        #expect(client.text.contains("probe-ok"), "the terminal did not answer the probe: \(client.text)")
        #expect(try client.pump(until: { $0.text.contains("turn-started") && $0.agentStates.last == .working }), "\(client.agentStates)")

        try client.type("go\n")
        #expect(try client.pump(until: { $0.agentStates.last == .blocked(.permission) }), "\(client.agentStates)")
        try client.type("yes\n")
        #expect(try client.pump(until: { $0.text.contains("finished") && $0.agentStates.last == .done(seen: false) }), "\(client.agentStates)")
        // Output rate-limits the foreground read, so the program sits in front long enough to be seen there.
        try client.drain(for: 0.8)
        try client.type("bye\n")
        #expect(try client.pump(until: { $0.states.last != nil && $0.events.contains { if case .foreground(nil) = $0.change { true } else { false } } }), "\(client.events.map(\.change))")
        try client.drain(for: 0.5)
        #expect(client.agentStates.last == .done(seen: false), "a finished turn stays until it is seen: \(client.agentStates)")

        let revision = try #require(client.events.compactMap { event -> UInt64? in
            if case .agent(.done(seen: false), let revision, _) = event.change { return revision }
            return nil
        }.last)
        try client.send(.ack(Ack(revision: revision)))
        #expect(try client.pump(until: { $0.agentStates.last == .idle }, timeout: 5), "\(client.events.map(\.change))")
    }
}
