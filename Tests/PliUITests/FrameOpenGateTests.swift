import Foundation
import PliDesign
import PliProtocol
import PliState
@testable import PliUI
import Testing

/// A room may ask its owner something before a frame opens (SPEC 6.2): what it answers rides into the frame's record,
/// and declining opens nothing. A room may also add a detail to its rows, between repository and state.
@MainActor @Suite(.serialized) struct FrameOpenGateTests {
    final class TestGate: FrameOpenGate {
        var answer: [String: JSONValue]?
        private(set) var requests: [FrameRequest] = []
        init(answer: [String: JSONValue]?) { self.answer = answer }
        func prepare(_ request: FrameRequest, done: @escaping @MainActor ([String: JSONValue]?) -> Void) {
            requests.append(request)
            done(answer)
        }
    }

    static func install(gate: TestGate?, detail: (@MainActor (SessionRecord) -> String?)? = nil) {
        RoomCatalog.install([
            .work,
            RoomSpec(room: .personal, name: "Personal", appearance: .graphite, gate: gate, detail: detail),
        ])
    }

    @Test func aRoomThatRefusesALaunchFailsTheFrameWithItsReason() throws {
        var asked: [SessionRecord] = []
        RoomCatalog.install([
            .work,
            RoomSpec(room: .personal, name: "Personal", appearance: .graphite, refusal: { launch in
                asked.append(launch.record!)
                return "No key"
            }),
        ])
        defer { RoomCatalog.install(RoomCatalog.publicRooms) }
        let harness = try Harness()
        harness.manager.start()
        harness.manager.requestLeaf(.claude)
        let id = try #require(harness.manager.canvas.leaves.first)
        #expect(asked.map(\.id) == [id], "the room is asked with the frame's record")
        #expect(harness.manager.status(for: id) == .failed(.refused("No key")), "the frame never starts its program")
        #expect(harness.screen(id)?.contains("No key") == true, "the frame says why on its own screen")
    }

    @Test func aRoomsHeldVariablesTravelWithItsFrames() throws {
        let harness = try Harness()
        let record = SessionRecord(
            id: SessionID(), kind: .claude(session: UUID()), worktree: "/tmp", repository: "/tmp", name: "tmp", created: .now())
        let room = RoomSpec(room: .personal, name: "Personal", appearance: .graphite, held: ["ANTHROPIC_API_KEY"])
        let size = try #require(TerminalSize(columns: 80, rows: 24))
        let spec = SessionManager.launchSpec(record, size: size, resume: false, environment: harness.manager.environment, room: room)
        #expect(spec.held == ["ANTHROPIC_API_KEY"] && spec.kind == .claude)
        #expect(SessionManager.launchSpec(record, size: size, resume: false, environment: harness.manager.environment, room: .personal).held.isEmpty)
    }

    @Test func withNoGateAFrameOpensAtOnce() throws {
        let harness = try Harness()
        harness.manager.start()
        harness.manager.requestLeaf(.shell)
        #expect(harness.manager.canvas.leaves.count == 1)
    }

    @Test func aGateThatDeclinesOpensNothing() throws {
        let gate = TestGate(answer: nil)
        Self.install(gate: gate)
        defer { RoomCatalog.install(RoomCatalog.publicRooms) }
        let harness = try Harness()
        harness.manager.start()
        harness.manager.requestLeaf(.claude)
        #expect(harness.manager.canvas.leaves.isEmpty)
        #expect(gate.requests.map(\.kind) == [.claude] && gate.requests.first?.room == .personal)
    }

    @Test func aGatesExtrasLandInTheRecord() throws {
        let gate = TestGate(answer: ["chosen": .object(["id": .string("m"), "name": .string("M")])])
        Self.install(gate: gate)
        defer { RoomCatalog.install(RoomCatalog.publicRooms) }
        let harness = try Harness()
        harness.manager.start()
        harness.manager.requestLeaf(.shell)
        let id = try #require(harness.manager.canvas.leaves.first)
        #expect(harness.manager.record(for: id)?.extras["chosen"]?["name"]?.string == "M")
    }

    @Test func pliOpenAsksTheGateWithoutAnOwner() throws {
        let gate = TestGate(answer: [:])
        Self.install(gate: gate)
        defer { RoomCatalog.install(RoomCatalog.publicRooms) }
        let harness = try Harness()
        harness.manager.start()
        harness.manager.openFrame(at: SessionPlace(worktree: "/tmp", repository: "/tmp"), interactive: false)
        #expect(gate.requests.map(\.interactive) == [false])
        harness.manager.openFrame(at: SessionPlace(worktree: "/tmp", repository: "/tmp"))
        #expect(gate.requests.map(\.interactive) == [false, true])
    }

    @Test func aDetailStaysOffTheSecondLine() throws {
        Self.install(gate: nil) { record in record.extras["chosen"]?["name"]?.string }
        defer { RoomCatalog.install(RoomCatalog.publicRooms) }
        let summary = SessionSummary(
            id: SessionID(), number: 1, repository: "atlas", worktree: "w", isOnCanvas: true, isActive: true, mark: .smallDimDot,
            folder: nil, detail: "Model 2", model: "Model 2")
        #expect(SidebarRowLayer.secondLine(summary) == "atlas \u{B7} idle", "the model rides line one's pill")
        let plain = SessionSummary(
            id: SessionID(), number: 1, repository: "atlas", worktree: "w", isOnCanvas: true, isActive: true, mark: .smallDimDot, folder: nil)
        #expect(SidebarRowLayer.secondLine(plain) == "atlas \u{B7} idle")
    }
}
