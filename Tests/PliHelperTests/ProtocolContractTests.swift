import PliProtocol
import PliTerminal
import Testing

/// What SPEC 7.3 and PliProtocol's docs promise a client, checked against a running helper.
@Suite(.timeLimit(.minutes(2))) struct ProtocolContractTests {
    @Test func theStateBeforeASnapshotGivesTheGridItWasTakenAt() throws {
        let home = try TestPaths.scratch("home")
        defer { TestPaths.remove(home) }
        let helper = try RunningHelper.shell(home: home)
        defer { helper.end() }
        #expect(helper.waitUntilReady())

        let owner = try TestClient(helper, role: .interactive)
        try owner.attach()
        let wide = try #require(TerminalSize(columns: 100, rows: 30, cellWidth: 8, cellHeight: 16))
        try owner.send(.resize(wide))
        try owner.type("i=0; while [ $i -lt 40 ]; do echo row $i; i=$((i+1)); done; printf '%090d\\n' 0; echo done-$((2+3))\n")
        #expect(try owner.pump(until: { $0.text.contains("\r\ndone-5\r\n") && $0.text.hasSuffix("$ ") }))

        let late = try TestClient(helper, role: .viewer)
        try late.attach(formats: [.vtReplay])
        let first = try #require(late.log.firstIndex { if case .snapshot = $0 { true } else { false } })
        #expect(late.log[..<first] == [.state])
        let size = try #require(late.states.first?.size)
        #expect(size == wide)
        let replayed = try Terminal(columns: Int(size.columns), rows: Int(size.rows), scrollbackLimitBytes: 10 << 20)
        replayed.write(try #require(late.snapshots.first).data)

        let native = try TestClient(helper, role: .viewer)
        try native.attach(formats: [.ghosttySnapshot], ghosttyBuild: Terminal.libraryVersion)
        let restored = try Terminal(snapshot: try #require(native.snapshots.first).data, scrollbackLimitBytes: 10 << 20)
        #expect(try replayed.screenText() == restored.screenText())
        #expect(try replayed.screenText().contains("done-5"))
    }

    @Test func aSequenceBelongsToTheConnectionThatSendsIt() throws {
        let home = try TestPaths.scratch("home")
        defer { TestPaths.remove(home) }
        let helper = try RunningHelper.shell(home: home)
        defer { helper.end() }
        #expect(helper.waitUntilReady())

        let first = try TestClient(helper, role: .interactive)
        try first.attach()
        let second = try TestClient(helper, role: .interactive)
        try second.attach(output: false)
        #expect(try first.type("echo one-$((1+1))\n") == 1)
        #expect(try second.type("echo two-$((2+2))\n") == 1)
        #expect(try second.pump(until: { $0.acks == [1] }))
        #expect(try first.pump(until: { $0.text.contains("\r\ntwo-4\r\n") }))
        #expect(first.acks == [1])

        try first.send(.input(Input(sequence: 1, bytes: Array("echo one-$((1+1))\n".utf8))))
        #expect(try first.pump(until: { $0.text.components(separatedBy: "\r\none-2\r\n").count == 3 }))
        #expect(first.acks == [1, 1])
    }
}
