import Darwin
import Foundation
import PliDesign
import PliProtocol
import Testing

/// What a helper tells a program about its colors (SPEC 8.6). A program's queries are answered from the colors the
/// app sent last, and the helper starts on Graphite's until it hears from an app.
@Suite(.timeLimit(.minutes(2))) struct HelperAppearanceTests {
    private func session(_ home: String) throws -> (RunningHelper, TestClient) {
        let helper = try RunningHelper.shell(home: home)
        #expect(helper.waitUntilReady())
        let client = try TestClient(helper, role: .interactive)
        try client.attach()
        return (helper, client)
    }

    /// Asks the terminal with `query` and reads the `count` bytes that come back through the PTY.
    private func ask(_ client: TestClient, _ query: String, count: Int, round: Int) throws -> String? {
        try readBack(client, modes: query, count: count, round: round)
        return try readBytes(client, round: round)
    }

    private func answerOf(_ client: TestClient, code: String, _ value: SRGB, round: Int) throws -> Bool {
        let expected = colorReply(code, value)
        let query = "\\033]\(code);?\\007"
        return try ask(client, query, count: expected.utf8.count, round: round) == hex(expected)
    }

    @Test func theHelperAnswersWithGraphiteUntilAnAppAppears() throws {
        let home = try TestPaths.scratch("home")
        defer { TestPaths.remove(home) }
        let (helper, client) = try session(home)
        defer { helper.end() }
        let graphite = Appearance.graphite
        #expect(try answerOf(client, code: "10", graphite.colors.text, round: 1))
        #expect(try answerOf(client, code: "11", graphite.colors.surface, round: 2))
        #expect(try answerOf(client, code: "12", graphite.terminal.cursor, round: 3))
        #expect(try ask(client, "\\033[?996n", count: 9, round: 4) == hex("\u{1b}[?997;1n"))
    }

    @Test func theAnswerToOSCElevenChangesFromGraphitesSurfaceToDays() throws {
        let home = try TestPaths.scratch("home")
        defer { TestPaths.remove(home) }
        let (helper, client) = try session(home)
        defer { helper.end() }
        #expect(try answerOf(client, code: "11", Appearance.graphite.colors.surface, round: 1))
        try client.send(colors: terminalColors(.day))
        #expect(try answerOf(client, code: "11", Appearance.day.colors.surface, round: 2))
        #expect(try answerOf(client, code: "10", Appearance.day.colors.text, round: 3))
        #expect(try answerOf(client, code: "12", Appearance.day.terminal.cursor, round: 4))
        try client.send(colors: terminalColors(.graphite))
        #expect(try answerOf(client, code: "11", Appearance.graphite.colors.surface, round: 5))
    }

    @Test func theSchemeQueryAnswersDarkThenLightAfterTheAppSendsDay() throws {
        let home = try TestPaths.scratch("home")
        defer { TestPaths.remove(home) }
        let (helper, client) = try session(home)
        defer { helper.end() }
        try client.send(colors: terminalColors(.day))
        #expect(try ask(client, "\\033[?996n", count: 9, round: 1) == hex("\u{1b}[?997;2n"))
        try client.send(colors: terminalColors(.graphite))
        #expect(try ask(client, "\\033[?996n", count: 9, round: 2) == hex("\u{1b}[?997;1n"))
    }

    @Test func thePaletteQueryAnswersTheAnsiColorsAndTheSharedCube() throws {
        let home = try TestPaths.scratch("home")
        defer { TestPaths.remove(home) }
        let (helper, client) = try session(home)
        defer { helper.end() }
        try client.send(colors: terminalColors(.day))
        let red = Appearance.day.terminal.ansi[1]
        let pure = SRGB(hex: 0xFF0000)
        let day = colorReply("4;1", red)
        let cube = colorReply("4;196", pure)
        #expect(try ask(client, "\\033]4;1;?\\007", count: day.utf8.count, round: 1) == hex(day))
        #expect(try ask(client, "\\033]4;196;?\\007", count: cube.utf8.count, round: 2) == hex(cube))
    }

    @Test func aViewerMayNotChangeTheColors() throws {
        let home = try TestPaths.scratch("home")
        defer { TestPaths.remove(home) }
        let (helper, client) = try session(home)
        defer { helper.end() }
        let viewer = try TestClient(helper, role: .viewer)
        try viewer.send(colors: terminalColors(.day))
        #expect(try viewer.pump(until: { !$0.refusals.isEmpty }))
        #expect(viewer.refusals.map(\.reason) == [.role])
        #expect(try answerOf(client, code: "11", Appearance.graphite.colors.surface, round: 1))
    }

    @Test func anAppearanceBeforeHelloIsRefusedForItsOrder() throws {
        let home = try TestPaths.scratch("home")
        defer { TestPaths.remove(home) }
        let helper = try RunningHelper.shell(home: home)
        defer { helper.end() }
        #expect(helper.waitUntilReady())
        let early = try TestClient(helper, role: .interactive, handshake: false)
        try early.send(colors: terminalColors(.day), writesPreface: true)
        #expect(try early.pump(until: { !$0.refusals.isEmpty }))
        #expect(early.refusals.map(\.reason) == [.order])
    }

    @Test func anAppearanceThatDoesNotReadIsRefusedAndKeepsTheColors() throws {
        let home = try TestPaths.scratch("home")
        defer { TestPaths.remove(home) }
        let (helper, client) = try session(home)
        defer { helper.end() }
        try client.send(colors: terminalColors(.day))
        try client.sendAppearance(payload: Array("{\"scheme\":\"dark\"}".utf8))
        #expect(try client.pump(until: { !$0.refusals.isEmpty }))
        #expect(client.refusals.map(\.reason) == [.malformed])
        #expect(client.unsupported.isEmpty)
        #expect(try answerOf(client, code: "11", Appearance.day.colors.surface, round: 1))
    }

    @Test func anEventsLinkMayChangeTheColorsForAnOffCanvasSession() throws {
        let home = try TestPaths.scratch("home")
        defer { TestPaths.remove(home) }
        let (helper, client) = try session(home)
        defer { helper.end() }
        let events = try TestClient(helper, role: .events)
        try events.attach(output: false, formats: [])
        try events.send(colors: terminalColors(.day))
        try events.drain(for: 0.2)
        #expect(events.refusals.isEmpty)
        #expect(try answerOf(client, code: "11", Appearance.day.colors.surface, round: 1))
    }
}
