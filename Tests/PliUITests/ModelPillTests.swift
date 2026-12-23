import AppKit
import Foundation
import PliDesign
import PliProtocol
import PliState
@testable import PliUI
import Testing

/// SPEC 11.1: a frame row's model pill, and the Claude transcript it reads from.
@MainActor @Suite struct ModelPillTests {
    private func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("pli-model-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func reply(_ model: String, sidechain: Bool = false) -> String {
        #"{"parentUuid":"a","isSidechain":\#(sidechain),"type":"assistant","message":{"model":"\#(model)","role":"assistant","content":[{"type":"text","text":"ok"}]}}"#
    }

    private func prompt(_ text: String) -> String {
        #"{"parentUuid":"a","isSidechain":false,"type":"user","message":{"role":"user","content":"\#(text)"}}"#
    }

    private func write(_ lines: [String], to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try (lines.joined(separator: "\n") + "\n").write(to: url, atomically: true, encoding: .utf8)
    }

    @Test func aModelIdNamesItsFamily() {
        #expect(ClaudeModel.name("claude-opus-5-5") == "Opus")
        #expect(ClaudeModel.name("claude-fable-5-2") == "Fable")
        #expect(ClaudeModel.name("claude-sonnet-5-5[1m]") == "Sonnet")
        #expect(ClaudeModel.name("us.anthropic.claude-haiku-5-5-v1:0") == "Haiku")
        #expect(ClaudeModel.name("vendor/model-a") == nil, "another provider's model names no family")
    }

    @Test func aProjectFolderWritesEveryOtherCharacterAsADash() {
        #expect(ClaudeModel.folder("/Users/owner/src/pli/.claude/worktrees/model_pill") == "-Users-owner-src-pli--claude-worktrees-model-pill")
    }

    @Test func theLastReplyCountsAndSubagentsAndSyntheticRepliesDoNot() throws {
        let url = try folder().appendingPathComponent("t.jsonl")
        try write([
            prompt("hi"), reply("claude-fable-5-2"), prompt("again"), reply("claude-opus-5-5"),
            reply("claude-haiku-5-5", sidechain: true), reply("<synthetic>"), prompt("tool result"),
        ], to: url)
        #expect(ClaudeModel.lastModel(in: url) == "claude-opus-5-5")
    }

    @Test func aReplyFarFromTheEndIsStillFound() throws {
        let url = try folder().appendingPathComponent("t.jsonl")
        let filler = prompt(String(repeating: "x", count: 1000))
        try write([reply("claude-sonnet-5-5")] + Array(repeating: filler, count: 300), to: url)
        #expect(ClaudeModel.lastModel(in: url) == "claude-sonnet-5-5")
    }

    @Test func aSessionWithNoReplyYetHasNoModel() throws {
        let url = try folder().appendingPathComponent("t.jsonl")
        try write([prompt("hi")], to: url)
        #expect(ClaudeModel.lastModel(in: url) == nil)
        #expect(ClaudeModel.lastModel(in: url.deletingLastPathComponent().appendingPathComponent("none.jsonl")) == nil)
    }

    @Test func aFramesModelComesFromItsSessionsTranscript() throws {
        let config = try folder()
        let session = UUID()
        let worktree = "/src/atlas/.claude/worktrees/pricing_v2"
        let file = session.uuidString.lowercased() + ".jsonl"
        try write([reply("claude-opus-5-5")], to: config.appendingPathComponent("projects/\(ClaudeModel.folder(worktree))/\(file)"))
        #expect(ClaudeModel.read(configDirectory: config.path, worktree: worktree, session: session) == "Opus")
        #expect(ClaudeModel.read(configDirectory: config.path, worktree: worktree, session: UUID()) == nil)

        let moved = try folder()
        try write([reply("claude-fable-5-2")], to: moved.appendingPathComponent("projects/-shortened-by-claude-1a2b/\(file)"))
        #expect(
            ClaudeModel.read(configDirectory: moved.path, worktree: worktree, session: session) == "Fable",
            "a folder Claude Code named by another rule is found by the session's file")
    }

    private func child() throws -> Process {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sleep")
        process.arguments = ["30"]
        try process.run()
        return process
    }

    @Test func theStartingEnvironmentIsReadPastTheArguments() {
        var buffer = withUnsafeBytes(of: Int32(2)) { Array($0) }
        for part in ["/usr/local/bin/claude", "", "", "claude", "--resume", "TERM=xterm-256color", "PLI_SESSION=abc-123", ""] {
            buffer += Array(part.utf8) + [0]
        }
        #expect(ClaudeModel.environment(in: buffer, named: "PLI_SESSION") == "abc-123")
        #expect(ClaudeModel.environment(in: buffer, named: "TERM") == "xterm-256color")
        #expect(ClaudeModel.environment(in: buffer, named: "claude") == nil, "an argument is not a variable")
        #expect(ClaudeModel.environment(in: Array(buffer.prefix(3)), named: "PLI_SESSION") == nil)
    }

    @Test func aClaudeTypedIntoAShellFrameIsFoundByItsFrame() throws {
        let frame = SessionID()
        let process = try child()
        defer { process.terminate() }
        let config = try folder()
        let session = UUID()
        let cwd = "/src/atlas/pricing"
        let live = #"{"pid":\#(process.processIdentifier),"sessionId":"\#(session.uuidString.lowercased())","cwd":"\#(cwd)","startedAt":1,"updatedAt":2}"#
        try write([live], to: config.appendingPathComponent("sessions/\(process.processIdentifier).json"))
        try write([reply("claude-sonnet-5-5")], to: config.appendingPathComponent(
            "projects/\(ClaudeModel.folder(cwd))/\(session.uuidString.lowercased()).jsonl"))
        let pid = process.processIdentifier
        let sessions = ClaudeSessions { $0 == pid ? frame.description : nil }
        #expect(sessions.model(configDirectory: config.path, frame: frame, worktree: "/elsewhere", session: nil) == "Sonnet")
        #expect(sessions.model(configDirectory: config.path, frame: SessionID(), worktree: "/elsewhere", session: nil) == nil)
        process.terminate()
        process.waitUntilExit()
        #expect(
            sessions.model(configDirectory: config.path, frame: frame, worktree: "/elsewhere", session: nil) == nil,
            "once claude exits, the shell frame has no model")
    }

    @Test func lineOneKeepsBothWholeWhenTheyFit() {
        let split = SidebarRowLayer.lineOne(room: 200, name: 80, model: 30)
        #expect(split.name == 80)
        #expect(split.pill == 30 + Metrics.CountPill.padding)
    }

    @Test func aTightLineCutsTheNameToHalfThenThePill() {
        let gap = Metrics.Sidebar.pillGap
        let padding = Metrics.CountPill.padding
        let tight = SidebarRowLayer.lineOne(room: 150, name: 110, model: 30)
        #expect(tight.pill == 30 + padding, "the pill stays whole while the name keeps half")
        #expect(tight.name == 150 - gap - tight.pill)
        let wide = SidebarRowLayer.lineOne(room: 150, name: 110, model: 90)
        #expect(wide.name == 75, "the name keeps half the room")
        #expect(wide.pill == 150 - gap - 75, "and the pill cuts its model short")
        let none = SidebarRowLayer.lineOne(room: 40, name: 110, model: 30)
        #expect(none.pill == 0, "a pill narrower than a count's leaves")
        #expect(none.name == 40)
        let bare = SidebarRowLayer.lineOne(room: 150, name: 110, model: nil)
        #expect(bare.name == 110 && bare.pill == 0)
    }

    private func row(model: String?, active: Bool = false, hovered: Bool = false, width: CGFloat = 248) -> (SidebarRowLayer, SessionSummary) {
        let summary = SessionSummary(
            id: SessionID(), number: 3, repository: "atlas", worktree: "pricing-v2", isOnCanvas: true, isActive: active,
            mark: .filledDot, folder: nil, model: model)
        let layer = SidebarRowLayer()
        layer.frame = CGRect(x: 0, y: 0, width: width, height: Metrics.Sidebar.leafRow)
        var drawing = SidebarDrawing(palette: .graphite, scale: 2)
        if hovered { drawing.hoveredRow = .frame(summary.id) }
        layer.update(SidebarRow(id: .frame(summary.id), content: .frame(summary, indented: false)), size: layer.bounds.size, drawing: drawing)
        return (layer, summary)
    }

    @Test func thePillSitsAPillGapAfterTheNameOnLineOne() {
        let (layer, _) = row(model: "Opus")
        let sidebar = Metrics.Sidebar.self
        let textX = sidebar.padding - sidebar.rowInset + Metrics.Mark.diameter + sidebar.markGap
        let name = SidebarText.width("pricing-v2", font: Fonts.name)
        #expect(!layer.pillLayer.isHidden)
        #expect(layer.pillLayer.frame.minX == textX + name + sidebar.pillGap)
        #expect(layer.pillLayer.frame.height == Metrics.CountPill.size.height)
        #expect(layer.pillLayer.frame.midY == sidebar.firstLine)
        #expect(layer.pillLayer.cornerRadius == Metrics.CountPill.radius)
        #expect(layer.pillTextLayer.string as? String == "Opus")
        #expect((layer.pillTextLayer.font as? NSFont)?.fontName == Fonts.data.fontName)
        #expect(layer.pillTextLayer.foregroundColor == Appearance.graphite.tokens[.textDim])
        #expect(layer.titleLayer.frame.width == name)
    }

    @Test func thePillTakesHairlineOnTheActiveAndHoveredRows() {
        let tokens = Appearance.graphite.tokens
        #expect(row(model: "Opus").0.pillLayer.backgroundColor == tokens[.surfaceRaised])
        #expect(row(model: "Opus", active: true).0.pillLayer.backgroundColor == tokens[.hairline])
        #expect(row(model: "Opus", hovered: true).0.pillLayer.backgroundColor == tokens[.hairline])
    }

    @Test func aFrameWithNoModelShowsNoPill() {
        let (layer, _) = row(model: nil)
        #expect(layer.pillLayer.isHidden)
        #expect(layer.pillTextLayer.isHidden)
    }

    @Test func aScreenReaderHearsTheModel() {
        #expect(row(model: "Opus").1.spokenName == "Frame 3, pricing-v2, atlas, Opus, working")
        #expect(row(model: nil).1.spokenName == "Frame 3, pricing-v2, atlas, working")
    }
}
