import PliProtocol
import PliState

/// SPEC 14: Connect Frame to Remote Control sends `/remote-control <repo>/<worktree> frame N` to a Claude session
/// that is idle or done, and waits for one otherwise. A request lives only until it is sent or its session goes.
@MainActor
final class RemoteControl {
    private var waiting: Set<SessionID> = []
    private let agent: (SessionID) -> AgentState?
    private let summary: (SessionID) -> SessionSummary?
    private let isClaude: (SessionID) -> Bool
    private let send: (SessionID, String) -> Void

    init(
        agent: @escaping (SessionID) -> AgentState?, summary: @escaping (SessionID) -> SessionSummary?,
        isClaude: @escaping (SessionID) -> Bool, send: @escaping (SessionID, String) -> Void
    ) {
        self.agent = agent
        self.summary = summary
        self.isClaude = isClaude
        self.send = send
    }

    /// The line typed into the session, as SPEC 14 words it.
    static func line(for summary: SessionSummary) -> String {
        "/remote-control \(summary.repository)/\(summary.worktree) frame \(summary.number)"
    }

    /// Whether the frame can be asked: a Claude session that has not exited.
    func canConnect(_ id: SessionID) -> Bool {
        guard isClaude(id), let state = agent(id) else { return false }
        if case .exited = state { return false }
        return true
    }

    func isWaiting(_ id: SessionID) -> Bool { waiting.contains(id) }

    /// Sends now when the session is idle or done, and otherwise when it next is.
    func connect(_ id: SessionID) {
        guard canConnect(id) else { return }
        waiting.insert(id)
        sendReady()
    }

    /// Called after sessions change.
    func sessionsChanged() {
        waiting = waiting.filter { canConnect($0) }
        sendReady()
    }

    private func sendReady() {
        for id in waiting.sorted() {
            guard let state = agent(id), state == .idle || state.isDone, let summary = summary(id) else { continue }
            waiting.remove(id)
            send(id, Self.line(for: summary))
        }
    }
}

private extension AgentState {
    var isDone: Bool {
        if case .done = self { true } else { false }
    }
}
