import Darwin
import Foundation
import PliClient
import PliProtocol
import PliTerminal
import Testing
@testable import PliHelperCore

private let measureEnabled = ProcessInfo.processInfo.environment["PLI_MEASURE"] != nil

private func hexPair(_ value: UInt8) -> String {
    let digits = String(value, radix: 16)
    return value < 0x10 ? "0" + digits : digits
}

private func fileSize(_ path: String) -> Int {
    ((try? FileManager.default.attributesOfItem(atPath: path))?[.size] as? Int) ?? -1
}

private func waitForSize(_ path: String, _ size: Int, timeout: Double) -> Int {
    let deadline = Date().addingTimeInterval(timeout)
    while fileSize(path) < size, Date() < deadline { usleep(50_000) }
    return fileSize(path)
}

/// Writes `bytes` to `fd` on a thread of its own, since a pipe takes only what its reader has room for.
private func feed(_ fd: Int32, _ bytes: [UInt8]) -> DispatchSemaphore {
    let done = DispatchSemaphore(value: 0)
    Thread.detachNewThread {
        var sent = 0
        while sent < bytes.count {
            let count = bytes.withUnsafeBytes { Darwin.write(fd, $0.baseAddress.map { $0 + sent }, bytes.count - sent) }
            if count > 0 {
                sent += count
            } else if count < 0, errno != EINTR {
                break
            }
        }
        done.signal()
    }
    return done
}

/// Puts the session's tty in raw mode before `rest` runs. A tty still in canonical mode keeps 1,024 bytes of a line
/// that has no end yet and drops the rest, though the PTY takes every byte written to it.
private func stalled(_ helper: BuiltHelper, then rest: String) throws -> TestClient {
    let setup = try helper.connect(role: .interactive)
    try setup.attach()
    try setup.type("stty raw -echo; echo raw-$((1+1)); \(rest)\n")
    try #require(try setup.pump(untilText: "raw-2"))
    return setup
}

/// `pli attach` against the built `pli-helper`, run from a pipe, a file and a terminal of its own.
@Suite(.serialized, .timeLimit(.minutes(5))) struct AttachTests {
    /// The program sleeps before it reads, so most of the input waits in pli and in the helper's queue.
    @Test func attachWriteDeliversEveryByteItReads() throws {
        let home = try TestPaths.scratch("attach")
        defer { TestPaths.remove(home) }
        let helper = try BuiltHelper(home: home)
        #expect(helper.program.readToEnd())
        let received = home + "/received"
        let setup = try stalled(helper, then: "sleep 3; cat > \(received)")
        let cli = try helper.cli(["attach", "--write", helper.spec.session.short])
        let fed = feed(cli.input, [UInt8](repeating: UInt8(ascii: "a"), count: 3 << 20))
        #expect(fed.wait(timeout: .now() + 60) == .success)
        #expect(waitForSize(received, 3 << 20, timeout: 30) == 3 << 20)
        cli.write("\u{1c}")
        #expect(cli.wait(timeout: 10).map(exitCode) == 0, "\(cli.text.suffix(200))")
        try setup.send(.close)
        _ = helper.program.wait()
    }

    @Test func theEndOfPipedInputWaitsUntilTheSessionHasItAll() throws {
        let home = try TestPaths.scratch("attach")
        defer { TestPaths.remove(home) }
        let helper = try BuiltHelper(home: home)
        #expect(helper.program.readToEnd())
        let received = home + "/received"
        let setup = try stalled(helper, then: "cat > \(received)")
        let cli = try ChildProgram(
            "/bin/sh", ["-c", "(sleep 1; head -c 614400 /dev/zero | tr '\\0' a) | '\(ChildProgram.products)/pli' attach --write \(helper.spec.session.short)"],
            environment: helper.environment)
        usleep(500_000)
        helper.program.signal(SIGSTOP)
        let exitedWhileStopped = cli.wait(timeout: 3) != nil
        helper.program.signal(SIGCONT)
        #expect(!exitedWhileStopped)
        #expect(cli.wait(timeout: 20).map(exitCode) == 0, "\(cli.text.suffix(200))")
        #expect(waitForSize(received, 600 << 10, timeout: 5) == 600 << 10)
        try setup.send(.close)
        _ = helper.program.wait()
    }

    @Test func aFileOnStandardInputArrivesWholeAndEndsTheAttach() throws {
        let home = try TestPaths.scratch("attach")
        defer { TestPaths.remove(home) }
        let helper = try BuiltHelper(home: home)
        #expect(helper.program.readToEnd())
        let received = home + "/received"
        let setup = try stalled(helper, then: "cat > \(received)")
        let payload = home + "/payload"
        try Data(repeating: UInt8(ascii: "a"), count: 3 << 20).write(to: URL(fileURLWithPath: payload))
        let cli = try ChildProgram(
            "/bin/sh", ["-c", "exec '\(ChildProgram.products)/pli' attach --write \(helper.spec.session.short) < '\(payload)'"],
            environment: helper.environment)
        #expect(cli.wait(timeout: 30).map(exitCode) == 0, "\(cli.text.suffix(200))")
        #expect(waitForSize(received, 3 << 20, timeout: 5) == 3 << 20)
        try setup.send(.close)
        _ = helper.program.wait()
    }

    @Test func aShortFileOnStandardInputRunsItsCommandAndEndsTheAttach() throws {
        let home = try TestPaths.scratch("attach")
        defer { TestPaths.remove(home) }
        let helper = try BuiltHelper(home: home)
        #expect(helper.program.readToEnd())
        let watcher = try helper.connect(role: .viewer)
        try watcher.attach()
        let commands = home + "/commands"
        try "echo from-a-$((2*3))-file\n".write(toFile: commands, atomically: true, encoding: .utf8)
        let cli = try ChildProgram(
            "/bin/sh", ["-c", "exec '\(ChildProgram.products)/pli' attach --write \(helper.spec.session.short) < '\(commands)'"],
            environment: helper.environment)
        #expect(cli.wait(timeout: 5).map(exitCode) == 0)
        #expect(try watcher.pump(untilText: "from-a-6-file"))
        let viewer = try ChildProgram(
            "/bin/sh", ["-c", "exec '\(ChildProgram.products)/pli' attach \(helper.spec.session.short) < /dev/null"],
            environment: helper.environment)
        #expect(viewer.wait(timeout: 5).map(exitCode) == 0)
        try helper.connect(role: .interactive).send(.close)
        _ = helper.program.wait()
    }

    /// The socket would take descriptor 0, and the relay would read the session's own frames as typed input.
    @Test func aClosedStandardInputReadsAsTheEndOfInput() throws {
        let home = try TestPaths.scratch("attach")
        defer { TestPaths.remove(home) }
        let helper = try BuiltHelper(home: home)
        #expect(helper.program.readToEnd())
        let watcher = try helper.connect(role: .viewer)
        try watcher.attach()
        let cli = try ChildProgram(
            "/bin/sh", ["-c", "exec '\(ChildProgram.products)/pli' attach --write \(helper.spec.session.short) <&-"],
            environment: helper.environment)
        #expect(cli.wait(timeout: 5).map(exitCode) == 0)
        try watcher.drain(for: 0.5)
        #expect(!watcher.text.contains("pli-helper"))
        try helper.connect(role: .interactive).send(.close)
        _ = helper.program.wait()
    }

    @Test func inputTheSessionCanNeverTakeIsReported() throws {
        let home = try TestPaths.scratch("attach")
        defer { TestPaths.remove(home) }
        let helper = try BuiltHelper(home: home)
        #expect(helper.program.readToEnd())
        let setup = try stalled(helper, then: "exec sleep 2")
        let cli = try ChildProgram(
            "/bin/sh", ["-c", "head -c 200000 /dev/zero | tr '\\0' a | '\(ChildProgram.products)/pli' attach --write \(helper.spec.session.short)"],
            environment: helper.environment)
        #expect(cli.wait(timeout: 20).map(exitCode) == 74)
        #expect(cli.read(until: { $0.contains("bytes of input did not reach \(helper.spec.session.short)") }, timeout: 2))
        try setup.send(.close)
        _ = helper.program.wait()
    }

    @Test(arguments: [("\u{1b}[>1u", "\u{1b}[92;5u"), ("\u{1b}[>11u", "\u{1b}[92;5:1u"), ("\u{1b}[>4;2m", "\u{1b}[27;5;92~")])
    func ctrlBackslashDetachesInEveryKeyboardModeAProgramSets(mode: String, key: String) throws {
        let home = try TestPaths.scratch("attach")
        defer { TestPaths.remove(home) }
        let helper = try BuiltHelper(home: home)
        #expect(helper.program.readToEnd())
        let cli = try helper.cli(["attach", "--write", helper.spec.session.short])
        let escaped = mode.replacingOccurrences(of: "\u{1b}", with: "\\033")
        cli.write("printf '\(escaped)'; echo mode-$((4+4))\n")
        #expect(cli.read(until: { $0.contains("mode-8\r\n") }, timeout: 10))
        #expect(cli.text.contains(mode))
        cli.write(key)
        #expect(cli.wait(timeout: 3).map(exitCode) == 0)
        try helper.connect(role: .interactive).send(.close)
        _ = helper.program.wait()
    }

    /// The local terminal here is libghostty-vt's, given a palette at run time with OSC 4, the way a shell theme
    /// sets one, so a reset to the configured palette shows as well. Everything pli writes to it goes in, and
    /// afterwards it must be as it was before the attach.
    @Test func detachingLeavesTheLocalTerminalAsItWas() throws {
        let home = try TestPaths.scratch("attach")
        defer { TestPaths.remove(home) }
        let helper = try BuiltHelper(home: home)
        #expect(helper.program.readToEnd())
        let setup = try helper.connect(role: .interactive)
        try setup.attach()
        try setup.type("printf '\\033[?1h\\033=\\033[6 q\\033[?7l\\033[3g\\033[5G\\033H\\033]4;1;rgb:11/22/33\\033\\\\'; echo set-$((1+1))\n")
        #expect(try setup.pump(untilText: "set-2"))

        let size = try #require(TerminalSize(columns: 120, rows: 30, cellWidth: 8, cellHeight: 16))
        let local = try TerminalProgram(
            ChildProgram.products + "/pli", ["attach", helper.spec.session.short], environment: helper.environment,
            directory: home, size: size)
        #expect(local.read(until: { $0.contains("set-2") }))
        try setup.type("printf '\\033[>1u\\033[>4;2m\\033[?2048h\\033]10;rgb:44/55/66\\007\\033]104\\007'; echo live-$((2+2))\n")
        #expect(local.read(until: { $0.contains("live-4\r\n") }))
        local.type("\u{1c}")
        #expect(local.wait().map(exitCode) == 0)

        let theme = (0 ..< 256).map { RGB(red: UInt8($0), green: 0x40, blue: UInt8(255 - $0)) }
        func userTerminal() throws -> Terminal {
            let terminal = try Terminal(columns: 120, rows: 30, scrollbackLimitBytes: 1 << 20)
            for (index, color) in theme.enumerated() {
                terminal.write(Array("\u{1b}]4;\(index);rgb:\(hexPair(color.red))/\(hexPair(color.green))/\(hexPair(color.blue))\u{07}".utf8))
            }
            try terminal.setDefaultColors(foreground: RGB(red: 1, green: 2, blue: 3), background: RGB(red: 4, green: 5, blue: 6), cursor: nil)
            return terminal
        }
        let user = try userTerminal()
        user.write(local.bytes)
        let untouched = try userTerminal()

        for mode in [TerminalMode.cursorKeys, .keypadKeys, .wraparound, .inBandResize, .alternateScreen, .bracketedPaste] {
            #expect(user.isEnabled(mode) == untouched.isEnabled(mode), "\(mode.number)")
        }
        #expect(user.kittyKeyboardFlags == 0)
        let encoder = try KeyEncoder()
        encoder.optionAsAlt = .always
        let keys = [
            KeyEvent(key: .backslash, modifiers: .control, text: "\\", unshiftedCodepoint: "\\"),
            KeyEvent(key: .backslash, modifiers: [.control, .alt], text: "\\", unshiftedCodepoint: "\\"),
            KeyEvent(key: .c, modifiers: .control, text: "c", unshiftedCodepoint: "c"),
            KeyEvent(key: .enter, modifiers: .shift), KeyEvent(key: .escape), KeyEvent(key: .arrowUp),
        ]
        for key in keys {
            #expect(try encoder.encode(key, for: user) == encoder.encode(key, for: untouched), "\(key.key) \(key.modifiers)")
        }
        #expect(try encoder.encode(keys[0], for: user) == [0x1C])
        let after = try RenderState()
        _ = try after.update(from: user)
        let before = try RenderState()
        _ = try before.update(from: untouched)
        #expect((0 ... 255).allSatisfy { after.paletteColor(UInt8($0)) == theme[$0] })
        #expect(after.colors == before.colors)
        #expect(after.cursor.style == before.cursor.style)
        #expect(after.cursor.isBlinking == before.cursor.isBlinking)
        for terminal in [user, untouched] {
            terminal.write(Array("\r\t\t\t\t\t\t\t\t\t\t\t\t".utf8))
        }
        #expect(user.cursor.column == untouched.cursor.column)
        try setup.send(.close)
        _ = helper.program.wait()
    }

    @Test(.enabled(if: measureEnabled))
    func attachWriteThroughput() throws {
        let home = try TestPaths.scratch("attach")
        defer { TestPaths.remove(home) }
        let helper = try BuiltHelper(home: home)
        #expect(helper.program.readToEnd())
        let received = home + "/received"
        let setup = try stalled(helper, then: "cat > \(received)")
        let payload = home + "/payload"
        let size = 64 << 20
        try Data(repeating: UInt8(ascii: "a"), count: size).write(to: URL(fileURLWithPath: payload))
        let before = try #require(Usage(helper.pid))
        let clock = ContinuousClock()
        let start = clock.now
        let cli = try ChildProgram(
            "/bin/sh", ["-c", "exec '\(ChildProgram.products)/pli' attach --write \(helper.spec.session.short) < '\(payload)'"],
            environment: helper.environment)
        #expect(cli.wait(timeout: 120).map(exitCode) == 0)
        let elapsed = clock.now - start
        #expect(waitForSize(received, size, timeout: 10) == size)
        let after = try #require(Usage(helper.pid))
        let seconds = Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18
        print("measure: 64 MiB through pli attach --write in \(elapsed), \(Int(64 / seconds)) MiB/s; helper CPU \((after.cpuNanoseconds - before.cpuNanoseconds) / 1_000_000) ms, helper footprint \(after.footprint >> 10) KiB")
        try setup.send(.close)
        _ = helper.program.wait()
    }
}
