import AppKit
import Darwin
import Foundation
import PliDesign
import PliProtocol
import PliRender
import PliState
import PliTerminal
@testable import PliUI
import Testing

/// The app against the built pli-helper: a login /bin/sh in a scratch home, started, typed into and closed the way
/// the app does it. Every helper a test starts is ended when it finishes, whatever happened.
@MainActor @Suite(.serialized, .timeLimit(.minutes(2))) struct EndToEndTests {
    @MainActor
    private final class Session {
        let test: TestRuntime
        let home: String
        var harness: Harness
        let input: LeafInput

        init() throws {
            test = try TestRuntime()
            home = try shellHome(test)
            harness = try Self.launch(test, home: home)
            let manager = harness.manager
            input = LeafInput(terminal: { manager.terminal(for: $0) }, send: { manager.send($1, to: $0) })
        }

        static func launch(_ test: TestRuntime, home: String) throws -> Harness {
            try Harness(test: test, helper: try BuiltProducts.helper(), home: home, extraEnvironment: shellEnvironment(home: home))
        }

        var manager: SessionManager { harness.manager }

        func screen(_ id: SessionID) -> String { (try? manager.terminal(for: id)?.screenText()) ?? "" }

        /// Types a line one key at a time, as Key events, and presses Return.
        func type(_ line: String, into id: SessionID) {
            for character in line {
                input.key(KeyEvent(key: .unidentified, text: String(character)), to: id)
            }
            input.key(KeyEvent(key: .enter), to: id)
        }

        func shows(_ text: String, in id: SessionID, timeout: Duration = .seconds(15)) async -> Bool {
            await eventually(timeout: timeout) { screen(id).contains(text) }
        }

        /// The screen's text drops trailing spaces, so a waiting prompt is a last line of `$`.
        func prompts(_ id: SessionID, timeout: Duration = .seconds(15)) async -> Bool {
            await eventually(timeout: timeout) {
                screen(id).split(separator: "\n").last(where: { !$0.isEmpty }) == "$"
            }
        }

        func helperPID(_ id: SessionID) -> pid_t? {
            guard let data = FileManager.default.contents(atPath: test.runtime.infoPath(for: id)),
                  let info = try? JSONDecoder().decode(HelperInfo.self, from: data)
            else { return nil }
            return info.pid
        }

        func end() {
            harness.manager.disconnect()
            endHelpers(in: test.runtime)
        }
    }

    @Test func aProgramInTheRealHelperHearsItsRoomsPaletteAndLogin() async throws {
        let session = try Session()
        defer { session.end() }
        let id = session.manager.openLeaf(.shell)
        #expect(await session.prompts(id), "\(session.screen(id))")
        // OSC 11 is asked for with a bell and answered with one, 24 bytes, and the escapes go before the screen sees them.
        let ask = "stty raw -echo; printf '\\033]11;?\\007'; r=$(dd bs=1 count=24 2>/dev/null | tr -d '\\033\\007'); stty sane; echo bg$1=$r"
        func hex(_ channel: UInt8) -> String {
            let digits = String(channel, radix: 16)
            return (digits.count == 1 ? "0" + digits : digits)
        }
        func reply(_ appearance: Appearance) -> String {
            let surface = appearance.colors.surface
            return "]11;rgb:" + [surface.red, surface.green, surface.blue].map { hex($0) + hex($0) }.joined(separator: "/")
        }
        session.type(ask.replacingOccurrences(of: "$1", with: "1"), into: id)
        #expect(await session.shows("bg1=" + reply(.graphite), in: id), "\(session.screen(id))")
        session.type("echo cfg=${CLAUDE_CONFIG_DIR:-none}", into: id)
        #expect(await session.shows("cfg=none", in: id), "Personal runs on the default login")
        session.manager.setRoom(.work)
        let work = session.manager.openLeaf(.shell)
        #expect(await session.prompts(work), "\(session.screen(work))")
        session.type(ask.replacingOccurrences(of: "$1", with: "2"), into: work)
        #expect(await session.shows("bg2=" + reply(.day), in: work), "\(session.screen(work))")
        session.type("test \"$CLAUDE_CONFIG_DIR\" = \"$HOME/.claude-work\" && echo work-$((40+2))", into: work)
        #expect(await session.shows("work-42", in: work), "\(session.screen(work))")
    }

    @Test func keysAndPastesReachAShellThroughTheRealHelperAndCloseEndsIt() async throws {
        let session = try Session()
        defer { session.end() }
        let id = session.manager.openLeaf(.shell)
        #expect(await session.prompts(id), "\(session.screen(id))")
        #expect(session.manager.status(for: id) == .live)
        let pid = try #require(session.helperPID(id))
        #expect(isRunning(pid))

        session.type("echo typed-$((6*7))", into: id)
        #expect(await session.shows("typed-42", in: id), "\(session.screen(id))")

        session.manager.send(.paste(text: "echo pasted-$((1+2))", source: .clipboard), to: id)
        session.input.key(KeyEvent(key: .enter), to: id)
        #expect(await session.shows("pasted-3", in: id), "\(session.screen(id))")

        session.manager.send(.paste(text: "echo confirmed-$((2+3))\n", source: .clipboard), to: id)
        #expect(await eventually { session.harness.observer.pasteQuestions == [id] })
        session.type("echo after-$((3+4))", into: id)
        try await Task.sleep(for: .milliseconds(100))
        #expect(!session.screen(id).contains("confirmed-5"))
        #expect(!session.screen(id).contains("after-7"))
        session.manager.answerUnsafePaste(id, allow: true)
        #expect(await session.shows("after-7", in: id), "\(session.screen(id))")
        let screen = session.screen(id)
        let confirmed = try #require(screen.range(of: "confirmed-5"))
        let after = try #require(screen.range(of: "after-7"))
        #expect(confirmed.lowerBound < after.lowerBound, "the confirmed paste goes before what was typed behind it")

        session.manager.close(id)
        #expect(await eventually(timeout: .seconds(10)) { !isRunning(pid) })
        #expect(!FileManager.default.fileExists(atPath: try session.test.runtime.socketPath(for: id)))
        #expect(!FileManager.default.fileExists(atPath: session.test.runtime.infoPath(for: id)))
    }

    @Test func aSessionTakenOffTheCanvasComesBackFromItsSnapshot() async throws {
        let session = try Session()
        defer { session.end() }
        let first = session.manager.openLeaf(.shell)
        #expect(await session.prompts(first))
        session.type("echo before-$((4+4))", into: first)
        #expect(await session.shows("before-8", in: first))
        let second = session.manager.openLeaf(.shell)
        #expect(await session.prompts(second))

        session.manager.setCap(1)
        #expect(session.manager.canvas.onCanvas == [second])
        #expect(session.manager.terminal(for: first) == nil)
        try await Task.sleep(for: .milliseconds(100))
        #expect(session.manager.status(for: first) == .live)

        session.manager.activate(first)
        #expect(session.manager.canvas.onCanvas == [first])
        #expect(await session.shows("before-8", in: first), "\(session.screen(first))")
        session.type("echo back-$((5+5))", into: first)
        #expect(await session.shows("back-10", in: first), "\(session.screen(first))")

        let pids = [first, second].compactMap(session.helperPID)
        #expect(pids.count == 2)
        session.manager.close(first)
        session.manager.close(second)
        #expect(await eventually(timeout: .seconds(10)) { !pids.contains(where: isRunning) })
    }

    @Test func aSecondLaunchReattachesToTheSessionTheFirstLeftRunning() async throws {
        let session = try Session()
        defer { session.end() }
        let id = session.manager.openLeaf(.shell)
        #expect(await session.prompts(id))
        session.type("echo first-$((2+2))", into: id)
        #expect(await session.shows("first-4", in: id))
        let pid = try #require(session.helperPID(id))

        session.manager.flushSave()
        session.manager.disconnect()
        #expect(session.manager.terminal(for: id) == nil)
        try await Task.sleep(for: .milliseconds(200))
        #expect(isRunning(pid))
        #expect(FileManager.default.fileExists(atPath: try session.test.runtime.socketPath(for: id)))

        session.harness = try Session.launch(session.test, home: session.home)
        session.manager.start()
        #expect(session.manager.canvas.onCanvas == [id])
        #expect(await session.shows("first-4", in: id), "\(session.screen(id))")
        #expect(session.manager.status(for: id) == .live)
        let input = LeafInput(terminal: { [manager = session.manager] in manager.terminal(for: $0) }) {
            [manager = session.manager] in manager.send($1, to: $0)
        }
        for character in "echo second-$((3+3))" {
            input.key(KeyEvent(key: .unidentified, text: String(character)), to: id)
        }
        input.key(KeyEvent(key: .enter), to: id)
        #expect(await session.shows("second-6", in: id), "\(session.screen(id))")
        #expect(session.helperPID(id) == pid)

        session.manager.close(id)
        #expect(await eventually(timeout: .seconds(10)) { !isRunning(pid) })
    }

    /// The program holds its terminal raw and reads nothing for 2 s, while another client fills the helper's
    /// 1 MiB input queue. The paste the app sends then is refused as busy, and it must reach the program whole and
    /// before the key typed after it.
    @Test func inputRefusedAsBusyGoesAgainInOrderOnceTheQueueDrains() async throws {
        let session = try Session()
        defer { session.end() }
        let id = session.manager.openLeaf(.shell)
        #expect(await session.prompts(id))
        let flood = Input.maxBytes, paste = 100_000
        let total = flood + paste + 1
        session.type("stty raw -echo; sleep 2; head -c \(total) > got.bin; stty sane; echo read-$((2+3))", into: id)
        #expect(await eventually { session.manager.confirmationNeeded(toClose: id) == "sleep" })
        let other = try FloodingClient(socket: try session.test.runtime.socketPath(for: id))
        #expect(try other.flood([UInt8](repeating: UInt8(ascii: "a"), count: flood)))
        session.manager.send(.paste(text: String(repeating: "b", count: paste), source: .clipboard), to: id)
        session.input.key(KeyEvent(key: .unidentified, text: "Z"), to: id)
        #expect(await session.shows("read-5", in: id, timeout: .seconds(20)), "\(session.screen(id))")
        #expect(session.manager.busyRefusals(id) >= 1)
        let got = try Data(contentsOf: URL(fileURLWithPath: session.home + "/got.bin"))
        #expect(got.count == total)
        #expect(got.prefix(flood).allSatisfy { $0 == UInt8(ascii: "a") })
        #expect(got.dropFirst(flood).prefix(paste).allSatisfy { $0 == UInt8(ascii: "b") })
        #expect(got.last == UInt8(ascii: "Z"))

        let pid = try #require(session.helperPID(id))
        session.manager.close(id)
        #expect(await eventually(timeout: .seconds(10)) { !isRunning(pid) })
    }

    @Test func aMoveResizesTheShellOnceAtItsEnd() async throws {
        let session = try Session()
        defer { session.end() }
        _ = NSApplication.shared
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1800, height: 1098), styleMask: [.borderless], backing: .buffered,
            defer: false)
        window.isReleasedWhenClosed = false
        let driver = FrameDriver(renderer: try Renderer())
        let canvas = CanvasView(manager: session.manager, driver: driver, appearance: .still(), reducesMotion: { true })
        window.contentView = canvas
        canvas.frame = NSRect(x: 0, y: 0, width: 1800, height: 1098)
        defer {
            driver.stop()
            window.close()
        }
        canvas.relayout()
        session.manager.start()
        let id = session.manager.openLeaf(.shell)
        #expect(await session.prompts(id))
        let first = try #require(canvas.geometry?.placement(for: id)?.size)
        #expect(await eventually { session.screen(id).count > 0 && session.manager.terminal(for: id)?.rows == Int(first.rows) })
        session.type("n=0; trap 'n=$((n+1))' WINCH; echo armed-$((1+1))", into: id)
        #expect(await session.shows("armed-2", in: id), "\(session.screen(id))")

        canvas.beginTransition()
        for height in [1104.0, 1117, 1130] {
            window.setContentSize(CGSize(width: 1800, height: height))
            window.layoutIfNeeded()
        }
        let moved = try #require(canvas.geometry?.placement(for: id)?.size)
        #expect(moved.rows > first.rows)
        try await Task.sleep(for: .milliseconds(100))
        canvas.endTransition()
        session.type("echo winch-$n; stty size", into: id)
        #expect(await session.shows("winch-1", in: id), "\(session.screen(id))")
        #expect(await session.shows("\(moved.rows) \(moved.columns)", in: id), "\(session.screen(id))")

        let pid = try #require(session.helperPID(id))
        session.manager.close(id)
        #expect(await eventually(timeout: .seconds(10)) { !isRunning(pid) })
    }

    /// SPEC 6.4: a shell that exits on its own leaves its leaf with an exit mark until Return starts it again. The
    /// helper stays up after its child exits, until it hears Close.
    @Test func returnOnAnExitedShellLeafStartsANewShell() async throws {
        let session = try Session()
        defer { session.end() }
        let id = session.manager.openLeaf(.shell)
        #expect(await session.prompts(id))
        let first = try #require(session.helperPID(id))
        session.type("exit", into: id)
        #expect(await eventually(timeout: .seconds(10)) { session.manager.status(for: id) == .exited(.code(0)) })
        #expect(isRunning(first))

        session.manager.restart(id)
        #expect(await eventually(timeout: .seconds(10)) { session.manager.status(for: id) == .live },
                "\(String(describing: session.manager.status(for: id)))")
        #expect(await eventually(timeout: .seconds(10)) { !isRunning(first) })
        let second = try #require(session.helperPID(id))
        #expect(second != first)
        #expect(await session.prompts(id), "\(session.screen(id))")
        session.type("echo again-$((1+1))", into: id)
        #expect(await session.shows("again-2", in: id), "\(session.screen(id))")
        #expect(session.manager.status(for: id) == .live)

        session.manager.close(id)
        #expect(await eventually(timeout: .seconds(10)) { !isRunning(second) })
    }

    /// Cmd-W at once after Cmd-T ends the new helper wherever its start has got to, so no session runs on with no
    /// leaf and the next launch brings back none.
    @Test func leavesClosedAsTheyOpenLeaveNoHelperRunning() async throws {
        let session = try Session()
        defer { session.end() }
        let warm = session.manager.openLeaf(.shell)
        #expect(await session.prompts(warm))
        session.manager.close(warm)
        #expect(await eventually(timeout: .seconds(10)) { launchedHelpers(session.test).isEmpty })
        var survivors: [Int] = []
        for delay in stride(from: 0, through: 30, by: 2) {
            let id = session.manager.openLeaf(.shell)
            if delay > 0 { try await Task.sleep(for: .milliseconds(delay)) }
            session.manager.close(id)
            let ended = await eventually(timeout: .seconds(3)) { launchedHelpers(session.test).isEmpty }
            if !ended {
                survivors.append(delay)
                for pid in launchedHelpers(session.test) { kill(pid, SIGKILL) }
            }
        }
        #expect(survivors.isEmpty, "helpers closed this many ms after opening ran on: \(survivors)")
        let left = (try? FileManager.default.contentsOfDirectory(atPath: session.test.runtime.path)) ?? []
        #expect(!left.contains { $0.hasSuffix(".sock") || $0.hasSuffix(".json") }, "\(left)")

        session.manager.flushSave()
        session.manager.disconnect()
        session.harness = try Session.launch(session.test, home: session.home)
        session.manager.start()
        #expect(session.manager.canvas.leaves.isEmpty)
    }

    /// Keys typed as soon as a leaf opens, before its helper is up, reach the shell ahead of what is typed later.
    @Test func keysTypedWhileANewLeafStartsReachItsShell() async throws {
        let session = try Session()
        defer { session.end() }
        let id = session.manager.openLeaf(.shell)
        #expect(session.manager.status(for: id) == .starting)
        session.type("echo early-$((2+3))", into: id)
        #expect(await session.shows("early-5", in: id), "\(session.screen(id))")
        #expect(await session.prompts(id))
        session.type("echo late-$((3+4))", into: id)
        #expect(await session.shows("late-7", in: id), "\(session.screen(id))")
        let screen = session.screen(id)
        let early = try #require(screen.range(of: "early-5"))
        let late = try #require(screen.range(of: "late-7"))
        #expect(early.lowerBound < late.lowerBound)

        let pid = try #require(session.helperPID(id))
        session.manager.close(id)
        #expect(await eventually(timeout: .seconds(10)) { !isRunning(pid) })
    }
}
