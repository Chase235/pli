import Foundation
import Testing
import PliProtocol
import PliState

private func id(_ digit: UInt8) -> SessionID {
    SessionID(UUID(uuid: (digit, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)))
}

private let a = id(1), b = id(2), c = id(3), d = id(4), e = id(5), f = id(6), x = id(8), y = id(9)

private func t(_ seconds: Int64) -> Timestamp {
    Timestamp(milliseconds: 1_763_726_400_000 + seconds * 1000)
}

/// SPEC 9.2's mark table, a row each: the mark's name and Means cell as the page writes them, and the states the
/// row names. A bell or notification needs the user (9.1), so alerted takes the ring.
private let specMarks: [(mark: Mark, name: String, means: String, states: [AgentState])] = [
    (.filledDot, "Filled dot", "working", [.working]),
    (.ring, "Ring", "needs you: blocked, or a done or error not yet seen",
     BlockedKind.allCases.map(AgentState.blocked) + [.done(seen: false), .error(seen: false), .alerted]),
    (.smallDimDot, "Small dim dot", "idle, or a done or error already seen", [.idle, .done(seen: true), .error(seen: true)]),
    (.dash, "Dash", "exited", [.exited(.code(0)), .exited(.signal(9))]),
]

@Suite struct MarkTests {
    @Test func theTableIsSection92s() throws {
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let text = try String(contentsOf: root.appending(path: "docs/SPEC.md"), encoding: .utf8)
        let section = try #require(text.components(separatedBy: "\n### 9.2 ").dropFirst().first)
        let rows = section.components(separatedBy: "\n### 9.3 ")[0].split(separator: "\n").filter { $0.hasPrefix("| ") }.dropFirst()
        let cells = rows.map { $0.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) } }
        #expect(cells.map(\.first) == specMarks.map(\.name))
        #expect(cells.map(\.last) == specMarks.map(\.means))
    }

    @Test(arguments: specMarks.flatMap { row in row.states.map { ($0, row.mark) } })
    func eachStateHasOneMark(state: AgentState, mark: Mark) {
        #expect(Mark(state) == mark)
        #expect((mark == .ring) == (state.attentionTier != nil))
    }

    @Test func attentionTiers() {
        #expect(AgentState.blocked(.auth).attentionTier == .blocked)
        #expect(AgentState.error(seen: false).attentionTier == .error)
        #expect(AgentState.done(seen: false).attentionTier == .done)
        #expect(AgentState.alerted.attentionTier == .done)
        #expect(AttentionTier.blocked < .error)
        #expect(AttentionTier.error < .done)
    }
}

@Suite struct AttentionQueueOrderTests {
    @Test func blockedThenErrorThenDoneOldestFirstWithinEach() {
        var queue = AttentionQueue()
        queue.update(a, to: .done(seen: false), since: t(1))
        queue.update(b, to: .error(seen: false), since: t(2))
        queue.update(c, to: .blocked(.permission), since: t(3))
        queue.update(d, to: .alerted, since: t(4))
        queue.update(e, to: .blocked(.question), since: t(5))
        queue.update(f, to: .error(seen: false), since: t(6))
        #expect(queue.order == [c, e, b, f, a, d])
        #expect(queue.tier(of: c) == .blocked)
        #expect(queue.tier(of: x) == nil)
    }

    @Test(arguments: [AgentState.working, .idle, .done(seen: true), .error(seen: true), .exited(.code(0))])
    func sessionsThatNoLongerNeedTheUserLeave(state: AgentState) {
        var queue = AttentionQueue()
        queue.update(a, to: .blocked(.permission), since: t(7))
        queue.update(b, to: .done(seen: false), since: t(8))
        queue.update(a, to: state, since: t(9))
        #expect(queue.order == [b])
    }

    @Test func stayingInATierKeepsItsPlace() {
        var queue = AttentionQueue()
        queue.update(a, to: .blocked(.permission), since: t(10))
        queue.update(b, to: .blocked(.permission), since: t(11))
        queue.update(a, to: .blocked(.question), since: t(10))
        #expect(queue.order == [a, b])
    }

    @Test func aNewSinceInTheSameTierStartsANewWait() {
        var queue = AttentionQueue()
        queue.update(a, to: .blocked(.permission), since: t(10))
        queue.update(b, to: .blocked(.permission), since: t(11))
        queue.update(a, to: .blocked(.permission), since: t(12))
        #expect(queue.order == [b, a])
    }

    @Test func theOrderFollowsSinceNotArrival() {
        var queue = AttentionQueue()
        queue.update(a, to: .done(seen: false), since: t(30))
        queue.update(b, to: .done(seen: false), since: t(10))
        queue.update(c, to: .done(seen: false), since: t(20))
        #expect(queue.order == [b, c, a])
    }

    @Test func anEqualSinceKeepsArrivalOrder() {
        var queue = AttentionQueue()
        queue.update(b, to: .error(seen: false), since: t(5))
        queue.update(a, to: .error(seen: false), since: t(5))
        #expect(queue.order == [b, a])
    }

    @Test func oldestFirstSurvivesAnAppRelaunch() {
        var older = AgentReducer(since: t(0))
        older.apply(.report(ProgramStatus(.blocked(.permission))), at: t(10))
        var newer = AgentReducer(since: t(0))
        newer.apply(.report(ProgramStatus(.blocked(.permission))), at: t(20))
        let epoch = Epoch()
        let states = [(b, newer), (a, older)].map { session, reducer in
            SessionState(
                stamp: EventStamp(epoch: epoch, sequence: 7), session: session, agent: reducer.state,
                agentRevision: reducer.revision, agentSince: reducer.since, title: "", workingDirectory: nil,
                progress: nil, foreground: nil, outputOffset: 0, inputAcked: 0, size: nil)
        }
        var relaunched = AttentionQueue()
        for state in states {
            relaunched.update(state.session, to: state.agent, since: state.agentSince)
        }
        #expect(relaunched.order == [a, b])
    }

    @Test func changingTierStartsANewWait() {
        var queue = AttentionQueue()
        queue.update(a, to: .blocked(.permission), since: t(13))
        queue.update(b, to: .blocked(.permission), since: t(14))
        queue.update(a, to: .done(seen: false), since: t(15))
        #expect(queue.order == [b, a])
        queue.update(a, to: .blocked(.permission), since: t(16))
        #expect(queue.order == [b, a])
        queue.update(b, to: .working, since: t(17))
        queue.update(b, to: .blocked(.auth), since: t(18))
        #expect(queue.order == [a, b])
    }

    @Test func removeForgetsTheSession() {
        var queue = AttentionQueue()
        queue.update(a, to: .alerted, since: t(19))
        queue.remove(a)
        queue.remove(x)
        #expect(queue.order.isEmpty)
    }
}

@Suite struct AttentionWalkTests {
    private func blocked(_ sessions: SessionID...) -> AttentionQueue {
        var queue = AttentionQueue()
        for (index, session) in sessions.enumerated() { queue.update(session, to: .blocked(.permission), since: t(Int64(index))) }
        return queue
    }

    @Test func skipsTheActiveLeaf() {
        var queue = blocked(a, b)
        #expect(queue.next(from: a) == b)
    }

    @Test func stepsDownTheQueueAndWraps() {
        var queue = blocked(a, b, c)
        #expect(queue.next(from: x) == a)
        #expect(queue.next(from: a) == b)
        #expect(queue.next(from: b) == c)
        #expect(queue.next(from: c) == a)
    }

    @Test func keepsGoingAsSeenSessionsLeave() {
        var queue = AttentionQueue()
        queue.update(a, to: .done(seen: false), since: t(101))
        queue.update(b, to: .done(seen: false), since: t(102))
        #expect(queue.next(from: x) == a)
        queue.update(a, to: .done(seen: true), since: t(103))
        #expect(queue.next(from: a) == b)
        queue.update(b, to: .done(seen: true), since: t(104))
        #expect(queue.next(from: b) == nil)
    }

    @Test func aSessionArrivingAboveTheWalkComesAfterTheWrap() {
        var queue = AttentionQueue()
        queue.update(a, to: .done(seen: false), since: t(105))
        queue.update(b, to: .done(seen: false), since: t(106))
        #expect(queue.next(from: x) == a)
        queue.update(c, to: .blocked(.permission), since: t(107))
        #expect(queue.next(from: a) == b)
        #expect(queue.next(from: b) == c)
    }

    @Test func nothingElseNeedsTheUser() {
        var empty = AttentionQueue()
        #expect(empty.next(from: x) == nil)
        #expect(empty.next(from: nil) == nil)
        var onlyActive = blocked(a)
        #expect(onlyActive.next(from: a) == nil)
    }

    @Test func aManualFocusChangeRestartsTheWalk() {
        var queue = blocked(a, b, c)
        #expect(queue.next(from: x) == a)
        #expect(queue.next(from: a) == b)
        #expect(queue.next(from: y) == a)
    }

    @Test func walksWithNoActiveLeaf() {
        var queue = blocked(a, b)
        #expect(queue.next(from: nil) == a)
        #expect(queue.next(from: a) == b)
        #expect(queue.back(from: b) == nil)
    }
}

@Suite struct AttentionSwapBackTests {
    private func blocked(_ sessions: SessionID...) -> AttentionQueue {
        var queue = AttentionQueue()
        for (index, session) in sessions.enumerated() { queue.update(session, to: .blocked(.permission), since: t(Int64(index))) }
        return queue
    }

    @Test func returnsToTheLeafActiveBeforeTheWalk() {
        var queue = blocked(a, b)
        #expect(queue.next(from: x) == a)
        #expect(queue.next(from: a) == b)
        #expect(queue.back(from: b) == x)
    }

    @Test func swappingBackIsItsOwnInverse() {
        var queue = blocked(a)
        #expect(queue.next(from: x) == a)
        #expect(queue.back(from: a) == x)
        #expect(queue.back(from: x) == a)
        #expect(queue.back(from: a) == x)
    }

    @Test func nothingToSwapBackTo() {
        var queue = blocked(a)
        #expect(queue.back(from: x) == nil)
    }

    @Test func swappingBackToTheActiveLeafIsNothing() {
        var queue = blocked(a)
        #expect(queue.next(from: x) == a)
        #expect(queue.back(from: x) == nil)
    }

    @Test func aNewWalkRemembersItsOwnStart() {
        var queue = blocked(a, b)
        #expect(queue.next(from: x) == a)
        #expect(queue.next(from: y) == a)
        #expect(queue.back(from: a) == y)
    }

    @Test func swappingBackEndsTheWalk() {
        var queue = blocked(a, b, c)
        #expect(queue.next(from: x) == a)
        #expect(queue.next(from: a) == b)
        #expect(queue.back(from: b) == x)
        #expect(queue.next(from: x) == a)
    }

    @Test func removingTheRememberedLeafForgetsIt() {
        var queue = blocked(a)
        #expect(queue.next(from: x) == a)
        queue.remove(x)
        #expect(queue.back(from: a) == nil)
    }

    @Test func aJumpWithNothingQueuedKeepsTheMemory() {
        var queue = blocked(a)
        #expect(queue.next(from: x) == a)
        #expect(queue.back(from: a) == x)
        queue.update(a, to: .working, since: t(108))
        #expect(queue.next(from: x) == nil)
        #expect(queue.back(from: x) == a)
    }
}
