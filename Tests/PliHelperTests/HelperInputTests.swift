import Darwin
import Foundation
import PliProtocol
import Testing
@testable import PliHelperCore

private let geometry = MouseInput.Geometry(screenWidth: 640, screenHeight: 384, cellWidth: 8, cellHeight: 16)

private func session(_ home: String, adjust: (inout HelperOptions) -> Void = { _ in }) throws -> (RunningHelper, TestClient) {
    let helper = try RunningHelper.shell(home: home, adjust: adjust)
    #expect(helper.waitUntilReady())
    let client = try TestClient(helper, role: .interactive)
    try client.attach()
    return (helper, client)
}

@Suite struct KeyInputTests {
    @Test func keysFollowTheProgramsCursorKeyMode() throws {
        let home = try TestPaths.scratch("home")
        defer { TestPaths.remove(home) }
        let (helper, client) = try session(home)
        defer { helper.end() }

        try readBack(client, count: 3)
        try client.send(.key(KeyInput(sequence: 50, key: 78, action: .press)))
        #expect(try readBytes(client) == hex("\u{1b}[A"))

        try readBack(client, modes: "\\033[?1h", count: 3, round: 2)
        try client.send(.key(KeyInput(sequence: 51, key: 78, action: .press)))
        #expect(try readBytes(client, round: 2) == hex("\u{1b}OA"))
    }

    @Test func textControlAndOptionKeysEncode() throws {
        let home = try TestPaths.scratch("home")
        defer { TestPaths.remove(home) }
        let (helper, client) = try session(home)
        defer { helper.end() }

        try readBack(client, count: 6)
        try client.send(.key(KeyInput(sequence: 60, key: 20, action: .press, text: "a", unshiftedCodepoint: "a")))
        try client.send(.key(KeyInput(sequence: 61, key: 22, action: .press, modifiers: .control, text: "c", unshiftedCodepoint: "c")))
        try client.send(.key(KeyInput(sequence: 62, key: 35, action: .press, modifiers: .alt, text: "π", unshiftedCodepoint: "p")))
        try client.send(.key(KeyInput(
            sequence: 63, key: 35, action: .press, modifiers: .alt, text: "π", unshiftedCodepoint: "p", optionAsAlt: .never)))
        #expect(try readBytes(client) == hex("a\u{3}\u{1b}pπ"))
    }

    @Test func everyKeyIsAcknowledgedInOrderEvenWhenItWritesNothing() throws {
        let home = try TestPaths.scratch("home")
        defer { TestPaths.remove(home) }
        let (helper, client) = try session(home)
        defer { helper.end() }

        try client.send(.key(KeyInput(sequence: 70, key: 20, action: .press, text: "x", unshiftedCodepoint: "x")))
        try client.send(.key(KeyInput(sequence: 71, key: 20, action: .release, text: "x", unshiftedCodepoint: "x")))
        try client.send(.paste(PasteInput(sequence: 72, text: "")))
        #expect(try client.pump(until: { $0.acks.contains(72) }))
        #expect(client.acks.suffix(3) == [70, 71, 72])
    }

    @Test func keysTypeIntoTheShell() throws {
        let home = try TestPaths.scratch("home")
        defer { TestPaths.remove(home) }
        let (helper, client) = try session(home)
        defer { helper.end() }

        let typed: [(UInt32, InputModifiers, String)] = [
            (24, [], "e"), (22, [], "c"), (27, [], "h"), (34, [], "o"), (63, [], " "), (10, .shift, "$"), (27, .shift, "H"),
            (34, .shift, "O"), (32, .shift, "M"), (24, .shift, "E"),
        ]
        for (index, (key, modifiers, text)) in typed.enumerated() {
            try client.send(.key(KeyInput(sequence: 100 + UInt64(index), key: key, action: .press, modifiers: modifiers, text: text)))
        }
        try client.send(.key(KeyInput(sequence: 120, key: 58, action: .press)))
        #expect(try client.pump(untilText: home + "\r\n"))
    }
}

@Suite struct PasteInputTests {
    @Test func aPasteIsBracketedWhenTheProgramAsks() throws {
        let home = try TestPaths.scratch("home")
        defer { TestPaths.remove(home) }
        let (helper, client) = try session(home)
        defer { helper.end() }

        try readBack(client, modes: "\\033[?2004h", count: 14)
        try client.send(.paste(PasteInput(sequence: 80, text: "hi")))
        #expect(try readBytes(client) == hex("\u{1b}[200~hi\u{1b}[201~"))
        #expect(try client.pump(until: { $0.acks.contains(80) }))
    }

    @Test func aPasteThatCouldRunACommandIsRefusedUntilAllowed() throws {
        let home = try TestPaths.scratch("home")
        defer { TestPaths.remove(home) }
        let (helper, client) = try session(home)
        defer { helper.end() }

        try client.send(.paste(PasteInput(sequence: 90, text: "echo unsafe-$((5+5))\n")))
        #expect(try client.pump(until: { $0.refusals.contains { $0.type == .paste && $0.reason == .unsafePaste } }))
        try client.type("echo safe-$((1+1))\n")
        #expect(try client.pump(untilText: "safe-2"))
        #expect(!client.text.contains("unsafe-10"))
        #expect(!client.acks.contains(90))

        try client.send(.paste(PasteInput(sequence: 91, text: "echo unsafe-$((5+5))\n", allowUnsafe: true)))
        #expect(try client.pump(untilText: "unsafe-10"))
        #expect(client.acks.contains(91))
    }
}

@Suite struct FocusAndMouseTests {
    @Test func focusReportsOnlyWhileTheProgramAsks() throws {
        let home = try TestPaths.scratch("home")
        defer { TestPaths.remove(home) }
        let (helper, client) = try session(home)
        defer { helper.end() }

        try readBack(client, count: 1)
        try client.send(.focus(FocusChange(focused: true)))
        try client.send(.paste(PasteInput(sequence: 1, text: "z")))
        #expect(try readBytes(client) == hex("z"))

        try readBack(client, modes: "\\033[?1004h", count: 6, round: 2)
        try client.send(.focus(FocusChange(focused: true)))
        try client.send(.focus(FocusChange(focused: false)))
        #expect(try readBytes(client, round: 2) == hex("\u{1b}[I\u{1b}[O"))
    }

    @Test func mouseReportsOnlyWhileTheProgramAsks() throws {
        let home = try TestPaths.scratch("home")
        defer { TestPaths.remove(home) }
        let (helper, client) = try session(home)
        defer { helper.end() }

        try readBack(client, count: 1)
        try client.send(.mouse(MouseInput(action: .press, button: .left, x: 12, y: 20, geometry: geometry)))
        try client.send(.paste(PasteInput(sequence: 1, text: "z")))
        #expect(try readBytes(client) == hex("z"))

        try readBack(client, modes: "\\033[?1000h\\033[?1006h", count: 18, round: 2)
        try client.send(.mouse(MouseInput(action: .press, button: .left, x: 12, y: 20, geometry: geometry)))
        try client.send(.mouse(MouseInput(action: .release, button: .left, x: 12, y: 20, geometry: geometry)))
        #expect(try readBytes(client, round: 2) == hex("\u{1b}[<0;2;2M\u{1b}[<0;2;2m"))
    }
}

@Suite struct InputRoleTests {
    private let messages: [Message] = [
        .key(KeyInput(sequence: 1, key: 20, action: .press, text: "a")),
        .paste(PasteInput(sequence: 2, text: "a")),
        .focus(FocusChange(focused: true)),
        .mouse(MouseInput(action: .press, button: .left, x: 1, y: 1, geometry: geometry)),
    ]

    @Test(arguments: [Role.viewer, .events])
    func onlyAnInteractiveClientSendsInput(role: Role) throws {
        let home = try TestPaths.scratch("home")
        defer { TestPaths.remove(home) }
        let helper = try RunningHelper.shell(home: home)
        defer { helper.end() }
        #expect(helper.waitUntilReady())
        let client = try TestClient(helper, role: role)
        try client.attach(output: role != .events)
        for message in messages {
            try client.send(message)
        }
        #expect(try client.pump(until: { $0.refusals.count >= 4 }))
        #expect(client.refusals.map(\.type) == [.key, .paste, .focus, .mouse])
        #expect(client.refusals.allSatisfy { $0.reason == .role })
    }

    @Test func inputAfterTheChildExitsIsRefused() throws {
        let home = try TestPaths.scratch("home")
        defer { TestPaths.remove(home) }
        let (helper, client) = try session(home)
        defer { helper.end() }
        try client.type("exit 3\n")
        #expect(try client.pump(until: { $0.agentStates.contains(.exited(.code(3))) }))
        for message in messages {
            try client.send(message)
        }
        #expect(try client.pump(until: { $0.refusals.count >= 4 }))
        #expect(client.refusals.allSatisfy { $0.reason == .exited })
    }
}

@Suite struct TerminalIdentityTests {
    @Test func theHelperAnswersXTVERSIONWithPli() throws {
        let home = try TestPaths.scratch("home")
        defer { TestPaths.remove(home) }
        let (helper, client) = try session(home)
        defer { helper.end() }
        let reply = "\u{1b}P>|pli \(Release.version)\u{1b}\\"
        try readBack(client, modes: "\\033[>q", count: reply.utf8.count)
        #expect(try readBytes(client) == hex(reply))
    }

    @Test func sizeQueriesAnswerWithACellEvenWhenTheSpecHasNone() throws {
        let home = try TestPaths.scratch("home")
        defer { TestPaths.remove(home) }
        let size = try #require(TerminalSize(columns: 80, rows: 24))
        let helper = try RunningHelper.shell(home: home, size: size)
        defer { helper.end() }
        #expect(helper.waitUntilReady())
        let client = try TestClient(helper, role: .interactive)
        try client.attach()
        let reply = "\u{1b}[6;16;8t\u{1b}[4;384;640t"
        try readBack(client, modes: "\\033[16t\\033[14t", count: reply.utf8.count)
        #expect(try readBytes(client) == hex(reply))
    }

    @Test func theInitialSizeAlwaysCarriesACell() throws {
        let bare = try #require(TerminalSize(columns: 80, rows: 24))
        #expect(Helper.initialSize(bare) == TerminalSize(columns: 80, rows: 24, cellWidth: 8, cellHeight: 16))
        let given = try #require(TerminalSize(columns: 100, rows: 30, cellWidth: 16, cellHeight: 31))
        #expect(Helper.initialSize(given) == given)
        let half = try #require(TerminalSize(columns: 100, rows: 30, cellWidth: 16, cellHeight: 0))
        #expect(Helper.initialSize(half) == TerminalSize(columns: 100, rows: 30, cellWidth: 8, cellHeight: 16))
    }
}

/// Each test puts the shell's tty in raw mode with nothing reading it, so input waits in the helper's queue.
@Suite(.timeLimit(.minutes(2))) struct InputContractTests {
    private func stall(_ client: TestClient, then rest: String) throws {
        try client.type("stty raw -echo; echo raw-$((1+1)); \(rest)\n")
        try #require(try client.pump(untilText: "raw-2"))
    }

    @Test func anEmptyInputIsNeverRefusedForTheQueuesSize() throws {
        let home = try TestPaths.scratch("home")
        defer { TestPaths.remove(home) }
        let (helper, client) = try session(home) { $0.inputQueueLimit = 64 }
        defer { helper.end() }
        try stall(client, then: "sleep 2; cat > /dev/null")
        let held = try client.type(String(repeating: "a", count: 8 << 10))
        let marker = try client.type("")
        #expect(try client.pump(until: { $0.acks.contains(marker) }, timeout: 10))
        #expect(client.refusals.isEmpty)
        #expect(client.acks.suffix(2) == [held, marker])
    }

    @Test func inputStillQueuedWhenTheProgramExitsIsRefused() throws {
        let home = try TestPaths.scratch("home")
        defer { TestPaths.remove(home) }
        let (helper, client) = try session(home)
        defer { helper.end() }
        try stall(client, then: "sleep 1; exit 3")
        let lost = try client.type(String(repeating: "a", count: 8 << 10))
        #expect(try client.pump(until: { $0.agentStates.contains(.exited(.code(3))) }, timeout: 10))
        #expect(client.refusals.map(\.reason) == [.exited])
        #expect(client.refusals.first?.type == .input)
        #expect(!client.acks.contains(lost))
    }

    @Test func aClientMayQueueOnlySoManyInputs() throws {
        let home = try TestPaths.scratch("home")
        defer { TestPaths.remove(home) }
        let (helper, client) = try session(home) { $0.maxQueuedInputs = 3 }
        defer { helper.end() }
        try stall(client, then: "sleep 2; cat > /dev/null")
        let sent = try (0 ..< 6).map { _ in try client.type(String(repeating: "b", count: 4 << 10)) }
        #expect(try client.pump(until: { $0.acks.contains(sent[2]) }, timeout: 10))
        #expect(client.refusals.map(\.reason) == [.busy, .busy, .busy])
        #expect(!client.acks.contains(sent[3]))
    }
}
