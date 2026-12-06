import Foundation
import PliDesign
import PliProtocol
import Testing

/// Mode 2031 and the report that follows an appearance change, against the helper executable and a scripted
/// program (SPEC 8.6).
@Suite(.serialized, .timeLimit(.minutes(3))) struct HelperSchemeReportTests {
    private func session(_ home: String) throws -> (BuiltHelper, TestClient) {
        let helper = try BuiltHelper(home: home)
        #expect(helper.program.readToEnd())
        let client = try helper.connect(role: .interactive)
        try client.attach()
        return (helper, client)
    }

    /// Starts a shell loop that sets `modes`, then prints each byte it reads as hex until it reads `q`. Returns once
    /// the program says it is ready.
    private func listen(_ client: TestClient, modes: String) throws {
        let script = "stty raw -echo; printf '\(modes)'; echo ready-$((20+22)); "
            + "while :; do c=$(dd bs=1 count=1 2>/dev/null | od -An -tx1); set -- $c; printf 'h%s;' \"$1\"; [ \"$1\" = 71 ] && break; done; stty sane; echo done-$((1+1))\n"
        try client.type(script)
        #expect(try client.pump(untilText: "ready-42"))
    }

    private func finish(_ client: TestClient) throws -> String {
        try client.type("q")
        #expect(try client.pump(untilText: "done-2", timeout: 5), "\(client.text)")
        let text = client.text
        guard let start = text.range(of: "ready-42"), let end = text.range(of: "done-2", options: .backwards),
              start.upperBound <= end.lowerBound
        else { return "" }
        return text[start.upperBound ..< end.lowerBound].filter { !$0.isWhitespace }
    }

    private func report(_ scheme: String) -> String {
        "h1b;h5b;h3f;h39;h39;h37;h3b;h\(scheme);h6e;"
    }

    @Test func aProgramThatSetModeTwentyThirtyOneHearsEachChange() throws {
        let home = try TestPaths.scratch("report")
        defer { TestPaths.remove(home) }
        let (helper, client) = try session(home)
        try listen(client, modes: "\\033[?2031h")
        try client.send(colors: terminalColors(.day))
        try client.send(colors: terminalColors(.graphite))
        let heard = try finish(client)
        #expect(heard.hasPrefix(report("32") + report("31")), "\(heard)")
        try client.send(.close)
        #expect(helper.program.wait() != nil)
    }

    @Test func aProgramThatNeverSetTheModeHearsNothing() throws {
        let home = try TestPaths.scratch("report")
        defer { TestPaths.remove(home) }
        let (helper, client) = try session(home)
        try listen(client, modes: "")
        try client.send(colors: terminalColors(.day))
        try client.send(colors: terminalColors(.graphite))
        let heard = try finish(client)
        #expect(heard == "h71;", "\(heard)")
        try client.send(.close)
        #expect(helper.program.wait() != nil)
    }

    @Test func aProgramThatTurnedTheModeOffHearsNothingMore() throws {
        let home = try TestPaths.scratch("report")
        defer { TestPaths.remove(home) }
        let (helper, client) = try session(home)
        try listen(client, modes: "\\033[?2031h\\033[?2031l")
        try client.send(colors: terminalColors(.day))
        let heard = try finish(client)
        #expect(heard == "h71;", "\(heard)")
        try client.send(.close)
        #expect(helper.program.wait() != nil)
    }

    @Test func theSameColorsSentAgainAreNotAChange() throws {
        let home = try TestPaths.scratch("report")
        defer { TestPaths.remove(home) }
        let (helper, client) = try session(home)
        try listen(client, modes: "\\033[?2031h")
        try client.send(colors: terminalColors(.graphite))
        try client.send(colors: terminalColors(.day))
        try client.send(colors: terminalColors(.day))
        let heard = try finish(client)
        #expect(heard.hasPrefix(report("32") + "h71;"), "\(heard)")
        try client.send(.close)
        #expect(helper.program.wait() != nil)
    }

    @Test func aNewConnectionThatRepeatsTheColorsDoesNotRepeatTheReport() throws {
        let home = try TestPaths.scratch("report")
        defer { TestPaths.remove(home) }
        let (helper, client) = try session(home)
        try listen(client, modes: "\\033[?2031h")
        try client.send(colors: terminalColors(.day))
        let again = try helper.connect(role: .events)
        try again.attach(output: false, formats: [])
        try again.send(colors: terminalColors(.day))
        try again.drain(for: 0.2)
        let heard = try finish(client)
        #expect(heard == report("32") + "h71;", "\(heard)")
        try client.send(.close)
        #expect(helper.program.wait() != nil)
    }
}
