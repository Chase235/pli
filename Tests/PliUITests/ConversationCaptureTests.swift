import Darwin
import Foundation
import PliProtocol
import PliState
@testable import PliUI
import Testing

/// SPEC 6.5: the Claude Code conversation running in a frame is kept on its record for a reboot to resume, and the
/// shell taking the terminal back clears it.
@MainActor @Suite struct ConversationCaptureTests {
    private struct Rig {
        let harness: Harness
        let fake: FakeHelper
        let claude: Process
        let running: Conversation
    }

    /// A frame whose helper answers, and a stand-in Claude Code process that Claude Code's `sessions/<pid>.json` and the
    /// frame's `PLI_SESSION` tie to it, as `claude` typed into a shell frame is.
    private func rig(saved: Conversation? = nil) throws -> Rig {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("pli-conversation-\(UUID().uuidString)", isDirectory: true)
        let claude = Process()
        claude.executableURL = URL(fileURLWithPath: "/bin/sleep")
        claude.arguments = ["30"]
        try claude.run()
        let pid = claude.processIdentifier
        let frame = SessionID()
        let running = Conversation(session: UUID(), folder: "/src/atlas/pricing")
        let live = #"{"pid":\#(pid),"sessionId":"\#(running.session.uuidString.lowercased())","cwd":"\#(running.folder)","startedAt":1,"updatedAt":2}"#
        let file = home.appendingPathComponent(".claude/sessions/\(pid).json")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(live.utf8).write(to: file)
        let harness = try Harness(home: home.path, claudeSessions: ClaudeSessions { $0 == pid ? frame.description : nil })
        let fake = try FakeHelper(runtime: harness.test.runtime, worktree: "/tmp", session: frame)
        var record = SessionRecord(id: frame, kind: .shell, worktree: "/tmp", repository: "/tmp", name: "tmp", created: .now())
        record.conversation = saved
        try harness.store.save(AppState(canvas: [frame], sessions: [record]))
        harness.manager.start()
        return Rig(harness: harness, fake: fake, claude: claude, running: running)
    }

    @Test func claudeComingToTheFrontIsKeptOnTheRecordAndSaved() async throws {
        let rig = try rig()
        defer { rig.claude.terminate() }
        let manager = rig.harness.manager
        let id = rig.fake.session
        #expect(await eventually { manager.status(for: id) == .live })
        rig.fake.push(foreground: "2.1.349")
        #expect(await eventually { manager.record(for: id)?.conversation == rig.running })
        manager.flushSave()
        #expect(try rig.harness.store.load().state.sessions.first { $0.id == id }?.conversation == rig.running)
    }

    @Test func theShellTakingTheTerminalBackClearsIt() async throws {
        let rig = try rig()
        defer { rig.claude.terminate() }
        let manager = rig.harness.manager
        let id = rig.fake.session
        #expect(await eventually { manager.status(for: id) == .live })
        rig.fake.push(foreground: "2.1.349")
        #expect(await eventually { manager.record(for: id)?.conversation == rig.running })
        rig.fake.push(foreground: "vim")
        try await Task.sleep(for: .milliseconds(100))
        #expect(manager.record(for: id)?.conversation == rig.running, "another program in front leaves it")
        rig.fake.push(foreground: nil)
        #expect(await eventually { manager.record(for: id)?.conversation == nil })
        manager.flushSave()
        #expect(try rig.harness.store.load().state.sessions.first { $0.id == id }?.conversation == nil)
    }

    /// A frame a reboot started again attaches with its shell in front, before `claude --resume` runs: the conversation
    /// it is about to resume must outlast that, or a second reboot would find nothing.
    @Test func aFrameThatAttachesWithTheShellInFrontKeepsItsConversation() async throws {
        let saved = Conversation(session: UUID(), folder: "/src/atlas")
        let rig = try rig(saved: saved)
        defer { rig.claude.terminate() }
        let manager = rig.harness.manager
        let id = rig.fake.session
        #expect(await eventually { manager.status(for: id) == .live })
        try await Task.sleep(for: .milliseconds(150))
        #expect(manager.record(for: id)?.conversation == saved)
    }
}
