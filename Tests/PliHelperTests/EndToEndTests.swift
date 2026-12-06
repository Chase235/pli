import Darwin
import Foundation
import PliClient
import PliProtocol
import PliTerminal
import Testing
@testable import PliHelperCore

private let measureEnabled = ProcessInfo.processInfo.environment["PLI_MEASURE"] != nil

@Suite(.serialized, .timeLimit(.minutes(5))) struct EndToEndTests {
    @Test func theBuiltHelperOutlivesAKilledClientAndCloses() throws {
        let home = try TestPaths.scratch("e2e")
        defer { TestPaths.remove(home) }
        let helper = try BuiltHelper(home: home)
        #expect(helper.program.readToEnd(), "the helper never closed its standard output: \(helper.program.text)")
        #expect(FileManager.default.fileExists(atPath: helper.socket))
        #expect(FileManager.default.fileExists(atPath: helper.info))

        let attach = try helper.cli(["attach", "--write", helper.spec.session.short])
        attach.write("echo e2e-$((20+22))\n")
        #expect(attach.read(until: { $0.contains("e2e-42") }), "\(attach.text)")

        let list = try helper.cli(["list"])
        #expect(list.read(until: { $0.contains(home) }))
        let line = list.text.split(separator: "\n").first { $0.hasPrefix(helper.spec.session.short + "  shell  ") }
        #expect(line?.hasSuffix(home) == true, "\(list.text)")
        #expect(list.wait().map(exitCode) == 0)

        attach.signal(SIGKILL)
        #expect(attach.wait().flatMap(terminatingSignal) == SIGKILL)

        let back = try helper.connect(role: .interactive)
        try back.attach()
        let snapshot = try #require(back.snapshots.first)
        let screen = try Terminal(columns: 80, rows: 24, scrollbackLimitBytes: 1 << 20)
        screen.write(snapshot.data)
        #expect(try screen.screenText().contains("e2e-42"))
        try back.type("echo again-$((1+2))\n")
        #expect(try back.pump(untilText: "again-3"))

        #expect(helper.waitForLog("compressed history"), "no compression after output stopped")
        try back.drain(for: 0.3)
        let before = try #require(Usage(helper.pid))
        sleep(2)
        let after = try #require(Usage(helper.pid))
        #expect(after.cpuNanoseconds == before.cpuNanoseconds, "idle CPU over 2 s: \(after.cpuNanoseconds - before.cpuNanoseconds) ns")
        #expect(after.wakeups == before.wakeups)

        try back.send(.close)
        let status = try #require(helper.program.wait())
        #expect(exitCode(status) == 0)
        #expect(!FileManager.default.fileExists(atPath: helper.socket))
        #expect(!FileManager.default.fileExists(atPath: helper.info))
    }

    @Test func theBuiltHelperEncodesInputAndNamesItselfToClaudeCode() throws {
        let home = try TestPaths.scratch("e2e")
        defer { TestPaths.remove(home) }
        let helper = try BuiltHelper(home: home)
        #expect(helper.program.readToEnd())
        let client = try helper.connect(role: .interactive)
        try client.attach()

        let command = "env | grep -E '^(FORCE_HYPERLINK|CLAUDE_CODE_FORCE_[A-Z_]+|TERM_PROGRAM)='; echo env-$((3+3))"
        try client.send(.paste(PasteInput(sequence: 1, text: command)))
        try client.send(.key(KeyInput(sequence: 2, key: 58, action: .press)))
        #expect(try client.pump(untilText: "env-6"))
        for line in ["FORCE_HYPERLINK=1", "CLAUDE_CODE_FORCE_SYNC_OUTPUT=1", "CLAUDE_CODE_FORCE_STRIKETHROUGH=1", "TERM_PROGRAM=pli"] {
            #expect(client.text.contains(line + "\r\n"), "\(line)")
        }
        #expect(try client.pump(until: { $0.acks.contains(2) }))

        let version = "\u{1b}P>|pli \(Release.version)\u{1b}\\"
        try readBack(client, modes: "\\033[>q\\033[?1004h", count: version.utf8.count + 3)
        try client.send(.focus(FocusChange(focused: true)))
        #expect(try readBytes(client) == hex(version + "\u{1b}[I"))

        try client.send(.close)
        #expect(helper.program.wait().map(exitCode) == 0)
    }

    @Test func aViewerAttachShowsTheSessionAndWritesNothing() throws {
        let home = try TestPaths.scratch("e2e")
        defer { TestPaths.remove(home) }
        let helper = try BuiltHelper(home: home)
        #expect(helper.program.readToEnd())
        let viewer = try helper.cli(["attach", helper.spec.session.short])
        viewer.write("echo nope-$((1+1))\n")
        let client = try helper.connect(role: .interactive)
        try client.attach()
        try client.type("echo v-$((9+9))\n")
        #expect(viewer.read(until: { $0.contains("v-18") }), "\(viewer.text)")
        #expect(try client.pump(untilText: "v-18"))
        try client.drain(for: 0.3)
        #expect(!client.text.contains("nope-2"))

        let version = try helper.cli(["version"])
        #expect(version.read(until: { $0.contains("pli \(Release.version), protocol \(Wire.major)") }))
        #expect(version.wait().map(exitCode) == 0)

        viewer.signal(SIGKILL)
        _ = viewer.wait()
        try client.send(.close)
        #expect(helper.program.wait().map(exitCode) == 0)
    }

    @Test func aTerminationSignalClosesTheBuiltHelper() throws {
        let home = try TestPaths.scratch("e2e")
        defer { TestPaths.remove(home) }
        let helper = try BuiltHelper(home: home)
        #expect(helper.program.readToEnd())
        helper.program.signal(SIGTERM)
        #expect(helper.program.wait().map(exitCode) == 0)
        #expect(!FileManager.default.fileExists(atPath: helper.socket))
    }

    /// The tty's echo of one key arms compression 2 s out, and the Close lands 1.5 s in, so compression falls due
    /// halfway through the child's grace.
    @Test func aCloseWithCompressionDueSleepsThroughTheGrace() throws {
        let home = try TestPaths.scratch("e2e")
        defer { TestPaths.remove(home) }
        let shell = home + "/ignores-hangup"
        try TestPaths.writeScript(shell, "#!/bin/sh\ntrap '' HUP\nwhile :; do sleep 1; done\n")
        let helper = try BuiltHelper(home: home, shell: shell)
        #expect(helper.program.readToEnd())
        let client = try helper.connect(role: .interactive)
        try client.type("x")
        usleep(1_500_000)
        try client.send(.close)
        usleep(700_000)
        let before = try #require(Usage(helper.pid))
        usleep(1_000_000)
        let after = try #require(Usage(helper.pid))
        let cpu = after.cpuNanoseconds - before.cpuNanoseconds
        #expect(after.wakeups - before.wakeups < 10, "wakeups in 1 s of the grace: \(after.wakeups - before.wakeups)")
        #expect(cpu < 10_000_000, "CPU in 1 s of the grace: \(cpu) ns")
        #expect(helper.program.wait().map(exitCode) == 0)
    }

    @Test func aHangupLeavesTheBuiltHelperRunning() throws {
        let home = try TestPaths.scratch("e2e")
        defer { TestPaths.remove(home) }
        let helper = try BuiltHelper(home: home)
        #expect(helper.program.readToEnd())
        helper.program.signal(SIGHUP)
        #expect(helper.program.wait(timeout: 0.5) == nil)
        let client = try helper.connect(role: .interactive)
        try client.send(.close)
        #expect(helper.program.wait().map(exitCode) == 0)
    }

    @Test(.enabled(if: measureEnabled))
    func footprintAndIdleCPU() throws {
        let home = try TestPaths.scratch("e2e")
        defer { TestPaths.remove(home) }
        let helper = try BuiltHelper(home: home)
        #expect(helper.program.readToEnd())
        let runtime = TestPaths.runtime
        let info = try #require(SessionDirectory.infos(in: runtime).first { $0.session == helper.spec.session })
        #expect(helper.waitForLog("compressed history"))
        let idle = try #require(Usage(helper.pid))
        print("measure: helper footprint at rest after start: \(idle.footprint / 1024) KiB")

        let writer = try helper.connect(role: .interactive)
        try writer.attach(output: false)
        let compressions = helper.logCount("compressed history")
        try writer.type("yes 'pli measures its output with this line of text, about sixty bytes long' | head -c 52428800; echo\n")
        let clock = ContinuousClock()
        let start = clock.now
        var offset: UInt64 = 0
        while offset < 52_428_800, clock.now - start < .seconds(240) {
            usleep(200_000)
            offset = SessionDirectory.probe(info, in: runtime)?.outputOffset ?? offset
        }
        #expect(offset >= 52_428_800)
        let elapsed = clock.now - start
        let flooded = try #require(Usage(helper.pid))
        print("measure: 50 MiB through the helper in \(elapsed); footprint right after it: \(flooded.footprint / 1024) KiB; CPU for it: \(flooded.cpuNanoseconds / 1_000_000) ms")
        #expect(helper.waitForLog("compressed history", after: compressions))
        let compressed = try #require(Usage(helper.pid))
        print("measure: footprint once that history compressed: \(compressed.footprint / 1024) KiB; CPU for the compression: \((compressed.cpuNanoseconds - flooded.cpuNanoseconds) / 1_000_000) ms")

        let viewer = try helper.connect(role: .viewer)
        try viewer.attach()
        try viewer.drain(for: 1)
        let served = try #require(Usage(helper.pid))
        print("measure: a vt-replay snapshot of that session is \((viewer.snapshots.first?.data.count ?? 0) / 1024) KiB; footprint after sending it: \(served.footprint / 1024) KiB")
        #expect(helper.waitForLog("compressed history", after: compressions + 1))
        sleep(1)
        let before = try #require(Usage(helper.pid))
        print("measure: footprint once the history the snapshot read compressed again: \(before.footprint / 1024) KiB")
        sleep(30)
        let after = try #require(Usage(helper.pid))
        print("measure: CPU over 30 s idle with two clients attached: \(after.cpuNanoseconds - before.cpuNanoseconds) ns, wakeups: \(after.wakeups - before.wakeups), footprint: \(after.footprint / 1024) KiB")
        #expect(after.cpuNanoseconds == before.cpuNanoseconds)
        #expect(after.wakeups == before.wakeups)

        try writer.send(.close)
        #expect(helper.program.wait().map(exitCode) == 0)
    }
}
