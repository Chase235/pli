import Foundation
import PliProtocol
import PliState
@testable import PliUI
import Testing

@MainActor @Suite struct RemoteControlTests {
    @MainActor private final class World {
        var agents: [SessionID: AgentState] = [:]
        var claude: Set<SessionID> = []
        var sent: [(SessionID, String)] = []
        var number = 2
        lazy var control = RemoteControl(
            agent: { [unowned self] in agents[$0] },
            summary: { [unowned self] id in
                SessionSummary(
                    id: id, number: number, repository: "atlas", worktree: "fix", isOnCanvas: true, isActive: false, mark: .smallDimDot,
                    folder: nil)
            },
            isClaude: { [unowned self] in claude.contains($0) }, send: { [unowned self] in sent.append(($0, $1)) })
    }

    @Test func anIdleClaudeSessionIsAskedAtOnceInTheSpecsWords() {
        let world = World(), id = SessionID()
        world.agents[id] = .idle
        world.claude = [id]
        world.control.connect(id)
        #expect(world.sent.map(\.1) == ["/remote-control atlas/fix frame 2"])
        #expect(!world.control.isWaiting(id))
    }

    @Test func aDoneSessionIsAskedToo() {
        let world = World(), id = SessionID()
        world.agents[id] = .done(seen: true)
        world.claude = [id]
        world.control.connect(id)
        #expect(world.sent.count == 1)
    }

    @Test func aWorkingSessionIsAskedWhenItIsNextIdle() {
        let world = World(), id = SessionID()
        world.agents[id] = .working
        world.claude = [id]
        world.control.connect(id)
        #expect(world.sent.isEmpty && world.control.isWaiting(id))
        world.agents[id] = .blocked(.unspecified)
        world.control.sessionsChanged()
        #expect(world.sent.isEmpty, "blocked on the user is not idle")
        world.agents[id] = .idle
        world.control.sessionsChanged()
        #expect(world.sent.count == 1 && !world.control.isWaiting(id))
        world.control.sessionsChanged()
        #expect(world.sent.count == 1, "one request is one line")
    }

    @Test func aShellSessionAndAnExitedOneCannotBeAsked() {
        let world = World(), shell = SessionID(), gone = SessionID()
        world.agents[shell] = .idle
        world.agents[gone] = .exited(.code(0))
        world.claude = [gone]
        #expect(!world.control.canConnect(shell))
        #expect(!world.control.canConnect(gone))
        world.control.connect(shell)
        world.control.connect(gone)
        #expect(world.sent.isEmpty && !world.control.isWaiting(shell) && !world.control.isWaiting(gone))
    }

    @Test func aRequestEndsWhenItsSessionExitsWhileWaiting() {
        let world = World(), id = SessionID()
        world.agents[id] = .working
        world.claude = [id]
        world.control.connect(id)
        world.agents[id] = .exited(.code(0))
        world.control.sessionsChanged()
        #expect(!world.control.isWaiting(id))
        world.agents[id] = .idle
        world.control.sessionsChanged()
        #expect(world.sent.isEmpty)
    }
}
