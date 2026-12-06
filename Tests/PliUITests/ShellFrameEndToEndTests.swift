import Foundation
import PliProtocol
import PliState
import PliTerminal
@testable import PliUI
import Testing

/// A shell frame against the built pli-helper, running a scripted program that reports in OSC 7501 as Claude Code
/// does. Claude Code is never started.
@MainActor @Suite(.serialized, .timeLimit(.minutes(2))) struct ShellFrameEndToEndTests {
    private static let agent = #"""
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

    @Test func aScriptedProgramStartedFromAShellFrameMovesTheFramesMark() async throws {
        let test = try TestRuntime()
        let home = try shellHome(test)
        let harness = try Harness(test: test, helper: try BuiltProducts.helper(), home: home, extraEnvironment: shellEnvironment(home: home))
        defer {
            harness.manager.disconnect()
            endHelpers(in: test.runtime)
        }
        let manager = harness.manager
        let worktree = test.base.appendingPathComponent("work", isDirectory: true).path
        try FileManager.default.createDirectory(atPath: worktree, withIntermediateDirectories: true)
        let script = worktree + "/agent.sh"
        try Data(Self.agent.utf8).write(to: URL(fileURLWithPath: script))
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script)
        let input = LeafInput(terminal: { manager.terminal(for: $0) }, send: { manager.send($1, to: $0) })

        let id = manager.openLeaf(.shell, in: SessionPlace(worktree: worktree, repository: worktree))
        func screen() -> String { (try? manager.terminal(for: id)?.screenText()) ?? "" }
        func type(_ line: String) {
            for character in line { input.key(KeyEvent(key: .unidentified, text: String(character)), to: id) }
            input.key(KeyEvent(key: .enter), to: id)
        }
        func atPrompt() -> Bool { screen().split(separator: "\n").last(where: { !$0.isEmpty }) == "$" }
        #expect(await eventually(timeout: .seconds(15)) { atPrompt() }, "\(screen())")
        #expect(manager.mark(for: id) == .smallDimDot, "a shell with nothing running is idle")
        #expect(manager.record(for: id)?.kind == .shell)

        type("./agent.sh")
        #expect(await eventually(timeout: .seconds(15)) { screen().contains("turn-started") }, "\(screen())")
        #expect(screen().contains("probe-ok"), "\(screen())")
        #expect(await eventually { manager.mark(for: id) == .filledDot })

        // The foreground program alone reads as working, so a ring can only come from the report in band.
        type("go")
        #expect(await eventually { manager.mark(for: id) == .ring }, "\(String(describing: manager.record(for: id)?.agent))")
        #expect(manager.record(for: id)?.agent == .blocked(.permission))

        type("yes")
        #expect(await eventually(timeout: .seconds(15)) { screen().contains("finished") }, "\(screen())")
        #expect(await eventually { manager.record(for: id)?.agent == .done(seen: false) })
        #expect(manager.mark(for: id) == .ring)

        // Typing is the owner seeing the frame, which clears the ring, and the program leaving takes its reports with it.
        type("bye")
        #expect(await eventually(timeout: .seconds(15)) { atPrompt() }, "\(screen())")
        #expect(await eventually { manager.mark(for: id) == .smallDimDot }, "\(String(describing: manager.record(for: id)?.agent))")
        type("echo after-$((2+3))")
        #expect(await eventually { screen().contains("after-5") })
        #expect(manager.mark(for: id) == .smallDimDot)
    }
}
