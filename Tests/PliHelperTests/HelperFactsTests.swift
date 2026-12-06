import Darwin
import Foundation
import PliProtocol
import Testing
@testable import PliHelperCore

private func interactive(_ helper: RunningHelper) throws -> TestClient {
    #expect(helper.waitUntilReady())
    let client = try TestClient(helper, role: .interactive)
    try client.attach()
    return client
}

@Suite(.timeLimit(.minutes(2))) struct SizeHoldTests {
    @Test func aSizeAProgramPutsBackRightAfterAResizeIsRestored() throws {
        let home = try TestPaths.scratch("home")
        defer { TestPaths.remove(home) }
        let helper = try RunningHelper.shell(home: home) { $0.resizeHold = .seconds(60) }
        defer { helper.end() }
        let client = try interactive(helper)

        let narrow = try #require(TerminalSize(columns: 90, rows: 20, cellWidth: 8, cellHeight: 16))
        try client.send(.resize(narrow))
        try client.type("stty rows 30 cols 100; echo s-$((1+1))\n")
        #expect(try client.pump(untilText: "s-2"))
        try client.type("stty size\n")
        #expect(try client.pump(untilText: "20 90"))
        #expect(!waitForLog(helper, "restored the window size", count: 1).isEmpty)
    }

    @Test func afterTheHoldAProgramKeepsTheSizeItSets() throws {
        let home = try TestPaths.scratch("home")
        defer { TestPaths.remove(home) }
        let helper = try RunningHelper.shell(home: home) { $0.resizeHold = .zero }
        defer { helper.end() }
        let client = try interactive(helper)

        let narrow = try #require(TerminalSize(columns: 90, rows: 20, cellWidth: 8, cellHeight: 16))
        try client.send(.resize(narrow))
        try client.type("stty rows 30 cols 100; echo s-$((1+1))\n")
        #expect(try client.pump(untilText: "s-2"))
        try client.type("stty size\n")
        #expect(try client.pump(untilText: "30 100"))
        #expect(logLines(helper, containing: "restored the window size").isEmpty)
    }
}

@Suite(.timeLimit(.minutes(2))) struct CompressionTests {
    @Test func historyCompressesOnceEachTimeOutputStops() throws {
        let home = try TestPaths.scratch("home")
        defer { TestPaths.remove(home) }
        let helper = try RunningHelper.shell(home: home) { $0.compressionDelay = .milliseconds(300) }
        defer { helper.end() }
        let client = try interactive(helper)

        try client.type("seq 1 40000; echo c-$((2+2))\n")
        #expect(try client.pump(untilText: "c-4"))
        func sizes(_ line: String) -> [Int] { line.split(separator: " ").compactMap { Int($0) } }
        let deadline = Date().addingTimeInterval(10)
        var history: [Int]?
        while history == nil, Date() < deadline {
            history = logLines(helper, containing: "compressed history").map(sizes).last { $0.count >= 2 && $0[0] >= 4096 }
            if history == nil { usleep(20_000) }
        }
        let compressed = try #require(history)
        #expect(compressed[1] < compressed[0] / 2, "\(compressed)")
        let settled = logLines(helper, containing: "compressed history").count
        usleep(1_000_000)
        #expect(logLines(helper, containing: "compressed history").count == settled)

        try client.type("echo again-$((1+1))\n")
        #expect(try client.pump(untilText: "again-2"))
        #expect(waitForLog(helper, "compressed history", count: settled + 1).count == settled + 1)
        usleep(1_000_000)
        #expect(logLines(helper, containing: "compressed history").count == settled + 1)
    }
}

extension CompressionTests {
    @Test func aReplaySnapshotIsFollowedByAnotherCompression() throws {
        let home = try TestPaths.scratch("home")
        defer { TestPaths.remove(home) }
        let helper = try RunningHelper.shell(home: home) { $0.compressionDelay = .milliseconds(300) }
        defer { helper.end() }
        let client = try interactive(helper)

        try client.type("seq 1 40000; echo c-$((2+2))\n")
        #expect(try client.pump(untilText: "c-4"))
        usleep(1_000_000)
        let settled = logLines(helper, containing: "compressed history").count
        let viewer = try TestClient(helper, role: .viewer)
        try viewer.attach(formats: [.vtReplay])
        #expect(viewer.snapshots.first.map { $0.data.count > 100_000 } == true)
        let lines = waitForLog(helper, "compressed history", count: settled + 1)
        #expect(lines.count == settled + 1)
        let sizes = lines.last.map { line in line.split(separator: " ").compactMap { Int($0) } } ?? []
        #expect(sizes.count >= 2 && sizes[0] >= 4096 && sizes[1] < sizes[0] / 2, "\(lines)")
    }
}

@Suite(.timeLimit(.minutes(2))) struct ProgramExitTests {
    @Test(arguments: 0 ..< 4)
    func aShellThatReplacesItselfEndsThePreviousProgramsReports(round: Int) throws {
        let home = try TestPaths.scratch("home")
        defer { TestPaths.remove(home) }
        let shell = home + "/wrapper"
        try TestPaths.writeScript(shell, "#!/bin/sh\nprintf '\\033]7501;state=working\\007'\nexec /bin/sh -l\n")
        let helper = try RunningHelper.shell(home: home, shell: shell)
        defer { helper.end() }
        #expect(helper.waitUntilReady())
        let client = try TestClient(helper, role: .events)
        try client.attach(output: false)

        #expect(try client.pump(until: { $0.agentStates.contains(.working) && $0.agentStates.last == .idle }), "\(client.agentStates)")
        try client.drain(for: 0.3)
        #expect(client.agentStates.last == .idle)
    }

    @Test func aPromptStartEndsTheProgramsReports() throws {
        let home = try TestPaths.scratch("home")
        defer { TestPaths.remove(home) }
        let helper = try RunningHelper.shell(home: home)
        defer { helper.end() }
        let client = try interactive(helper)

        try client.type("printf '\\033]7501;state=working\\007'; echo w-$((1+1))\n")
        #expect(try client.pump(until: { $0.outputContains("w-2") && $0.agentStates.last == .working }))
        try client.drain(for: 0.3)
        #expect(client.agentStates.last == .working)
        try client.type("printf '\\033]133;A\\007'; echo p-$((2+2))\n")
        #expect(try client.pump(until: { $0.agentStates.last == .idle }))
    }
}
