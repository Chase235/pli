import Testing
import PliProtocol
import PliState

enum Step: Sendable, CustomStringConvertible {
    case input(AgentInput)
    case ackSeen
    case ackStale

    var description: String {
        switch self {
        case .input(let input): "\(input)"
        case .ackSeen: "ack(seen)"
        case .ackStale: "ack(stale)"
        }
    }
}

private func report(_ state: ProgramStatus.State, _ id: String = "") -> Step {
    .input(.report(ProgramStatus(state, id: id)))
}

private let working = report(.working)
private let done = report(.done)
private let idle = report(.idle)
private let failed = report(.error)
private let clearAll = report(.clear)
private let bell = Step.input(.bell)
private let notification = Step.input(.notification)
private let shell = Step.input(.foreground(.shell))
private let program = Step.input(.foreground(.program))
private let prompt = Step.input(.promptStart)
private let programExit = Step.input(.programExit)

private func blocked(_ kind: BlockedKind = .permission, _ id: String = "") -> Step {
    report(.blocked(kind), id)
}

private func exit(_ status: ProcessExit = .code(0)) -> Step {
    .input(.exit(status))
}

private let noon = Timestamp(milliseconds: 1_763_726_400_000)

private func at(_ seconds: Int64) -> Timestamp {
    Timestamp(milliseconds: noon.milliseconds + seconds * 1000)
}

@discardableResult
private func run(_ steps: [Step], on reducer: inout AgentReducer) -> [Bool] {
    steps.map { step in
        switch step {
        case .input(let input): reducer.apply(input, at: noon)
        case .ackSeen: reducer.apply(.ack(revision: reducer.revision), at: noon)
        case .ackStale: reducer.apply(.ack(revision: reducer.revision &- 1), at: noon)
        }
    }
}

private func state(after steps: [Step]) -> AgentState {
    var reducer = AgentReducer(since: noon)
    run(steps, on: &reducer)
    return reducer.state
}

struct Row: Sendable, CustomTestStringConvertible {
    let name: String
    let steps: [Step]
    let expected: AgentState
    var testDescription: String { name }
}

private let reportRows: [Row] = [
    Row(name: "starts idle", steps: [], expected: .idle),
    Row(name: "working", steps: [working], expected: .working),
    Row(name: "blocked on permission", steps: [working, blocked(.permission)], expected: .blocked(.permission)),
    Row(name: "blocked on a question", steps: [blocked(.question)], expected: .blocked(.question)),
    Row(name: "blocked on auth", steps: [blocked(.auth)], expected: .blocked(.auth)),
    Row(name: "blocked for no stated reason", steps: [blocked(.unspecified)], expected: .blocked(.unspecified)),
    Row(name: "blocked kind changes", steps: [blocked(.permission), blocked(.question)], expected: .blocked(.question)),
    Row(name: "unblocked by working", steps: [blocked(), working], expected: .working),
    Row(name: "done is unseen", steps: [working, done], expected: .done(seen: false)),
    Row(name: "seen done", steps: [working, done, .ackSeen], expected: .done(seen: true)),
    Row(name: "a repeated done stays seen", steps: [working, done, .ackSeen, done], expected: .done(seen: true)),
    Row(name: "a new turn's done is unseen", steps: [done, .ackSeen, working, done], expected: .done(seen: false)),
    Row(name: "error is unseen", steps: [working, failed], expected: .error(seen: false)),
    Row(name: "seen error", steps: [failed, .ackSeen], expected: .error(seen: true)),
    Row(name: "a repeated error stays seen", steps: [failed, .ackSeen, failed], expected: .error(seen: true)),
    Row(name: "interrupted turn reports idle", steps: [working, idle], expected: .idle),
    Row(name: "done before working", steps: [done], expected: .done(seen: false)),
    Row(name: "done before working, then working", steps: [done, working], expected: .working),
    Row(name: "ack before done does not pre-clear it", steps: [working, .ackSeen, done], expected: .done(seen: false)),
    Row(name: "ack on an idle leaf changes nothing", steps: [.ackSeen], expected: .idle),
    Row(name: "ack never clears blocked", steps: [blocked(), .ackSeen], expected: .blocked(.permission)),
    Row(name: "ack never clears working", steps: [working, .ackSeen], expected: .working),
    Row(name: "a stale ack is ignored", steps: [working, done, failed, .ackStale], expected: .error(seen: false)),
    Row(name: "clear removes every record", steps: [blocked(), clearAll], expected: .idle),
    Row(name: "clear after done falls back to the process", steps: [program, done, clearAll], expected: .working),
]

private let childRows: [Row] = [
    Row(name: "a working child outranks an idle root", steps: [idle, report(.working, "task")], expected: .working),
    Row(name: "a blocked child outranks a done root", steps: [done, blocked(.question, "agent/1")], expected: .blocked(.question)),
    Row(name: "an unseen error outranks working", steps: [working, report(.error, "us-east")], expected: .error(seen: false)),
    Row(name: "working outranks an unseen done", steps: [report(.done, "a"), report(.working, "b")], expected: .working),
    Row(name: "an unseen done outranks a seen error", steps: [failed, .ackSeen, report(.done, "b")], expected: .done(seen: false)),
    Row(name: "the root wins a tie", steps: [blocked(.auth, "x"), blocked(.question)], expected: .blocked(.question)),
    Row(name: "the older record wins a tie between children", steps: [blocked(.auth, "x"), blocked(.question, "y")], expected: .blocked(.auth)),
    Row(name: "clearing a parent clears its children", steps: [idle, blocked(.permission, "build/test"), report(.clear, "build")], expected: .idle),
    Row(name: "clearing a name spares its prefix siblings", steps: [idle, blocked(.permission, "build2"), report(.clear, "build")], expected: .blocked(.permission)),
    Row(name: "clearing a child spares the root", steps: [working, blocked(.permission, "a"), report(.clear, "a")], expected: .working),
    Row(name: "ack marks every finished record seen", steps: [report(.done, "a"), report(.error, "b"), .ackSeen], expected: .error(seen: true)),
]

private let fallbackRows: [Row] = [
    Row(name: "a program in front is working", steps: [program], expected: .working),
    Row(name: "the shell in front is idle", steps: [program, shell], expected: .idle),
    Row(name: "an unknown foreground is idle", steps: [shell], expected: .idle),
    Row(name: "a bell needs the user", steps: [bell], expected: .alerted),
    Row(name: "a notification needs the user", steps: [program, notification], expected: .alerted),
    Row(name: "a seen bell shows the shell", steps: [bell, .ackSeen], expected: .idle),
    Row(name: "a seen bell shows the program still running", steps: [program, bell, .ackSeen], expected: .working),
    Row(name: "an alert outlives the program that rang it", steps: [program, bell, shell, programExit], expected: .alerted),
    Row(name: "an alert outlives a prompt", steps: [bell, prompt], expected: .alerted),
    Row(name: "a stale ack leaves the alert", steps: [program, bell, shell, programExit, .ackStale], expected: .alerted),
    Row(name: "reports override the process", steps: [program, idle], expected: .idle),
    Row(name: "a report replaces an alert", steps: [bell, working], expected: .working),
    Row(name: "an alert does not come back when reports clear", steps: [bell, working, clearAll], expected: .idle),
    Row(name: "bells are ignored while the program reports", steps: [working, bell], expected: .working),
    Row(name: "notifications are ignored while the program reports", steps: [done, notification], expected: .done(seen: false)),
    Row(name: "a program fact does not override reports", steps: [blocked(), program], expected: .blocked(.permission)),
]

/// libghostty-vt 1.0.1 `ghostty/vt/terminal.h:1412-1417`: a prompt start or the program's exit removes working and
/// blocked records every time. Under SPEC 6.2's `-c` wrapper the shell's own group stays in front while Claude runs,
/// so every foreground sample reads the shell and none of them may drop a record.
private let promptRows: [Row] = [
    Row(name: "a prompt start drops working whatever came before", steps: [shell, working, prompt], expected: .idle),
    Row(name: "a prompt start drops working with no foreground fact", steps: [working, prompt], expected: .idle),
    Row(name: "a prompt after a killed program drops its blocked record", steps: [shell, blocked(), shell, prompt], expected: .idle),
    Row(name: "a prompt start drops idle records", steps: [program, report(.idle, "x"), prompt], expected: .working),
    Row(name: "a prompt start drops children too", steps: [blocked(.question, "agent/1"), report(.working, "task"), prompt], expected: .idle),
    Row(name: "a prompt start keeps an unseen done", steps: [working, done, prompt], expected: .done(seen: false)),
    Row(name: "a prompt start keeps an unseen error", steps: [failed, prompt], expected: .error(seen: false)),
    Row(name: "a repeated prompt start is harmless", steps: [done, prompt, prompt], expected: .done(seen: false)),
    Row(name: "the program exiting drops working", steps: [program, working, shell, programExit], expected: .idle),
    Row(name: "the program exiting drops blocked", steps: [program, blocked(), shell, programExit], expected: .idle),
    Row(name: "a program exit drops blocked with no foreground fact", steps: [blocked(), programExit], expected: .idle),
    Row(name: "the next program in front reads as working", steps: [program, working, programExit], expected: .working),
    Row(name: "the program exiting keeps an unseen done", steps: [program, done, shell, programExit], expected: .done(seen: false)),
    Row(name: "the program exiting keeps an unseen error", steps: [program, failed, shell, programExit], expected: .error(seen: false)),
    Row(name: "a shell sample never drops reports", steps: [shell, working, shell], expected: .working),
    Row(name: "a shell sample after a program sample keeps reports", steps: [program, blocked(), shell], expected: .blocked(.permission)),
    Row(name: "reports after a prompt rule again", steps: [working, prompt, blocked(.auth)], expected: .blocked(.auth)),
]

/// A finished record outlives its program only until the user sees it. A seen one stays only while its program is
/// in front, the one case where a repeated report must stay seen.
private let seenRows: [Row] = [
    Row(name: "a seen done leaves with its program", steps: [program, done, .ackSeen, shell, programExit], expected: .idle),
    Row(name: "a seen error leaves with its program", steps: [program, failed, .ackSeen, shell, programExit], expected: .idle),
    Row(name: "a seen done leaves at a prompt", steps: [done, .ackSeen, prompt], expected: .idle),
    Row(name: "a done after a prompt is unseen", steps: [done, .ackSeen, prompt, done], expected: .done(seen: false)),
    Row(name: "an ack removes a done its program left", steps: [program, done, shell, programExit, .ackSeen], expected: .idle),
    Row(name: "an ack removes an error its program left", steps: [failed, prompt, .ackSeen], expected: .idle),
    Row(name: "an ack after a prompt keeps the fallback", steps: [program, failed, prompt, .ackSeen], expected: .working),
    Row(name: "a left done outranks the next program", steps: [program, done, shell, programExit, program], expected: .done(seen: false)),
    Row(name: "the next program reads as working", steps: [program, done, .ackSeen, shell, programExit, program], expected: .working),
    Row(name: "the next program's bell counts", steps: [program, done, .ackSeen, shell, programExit, program, bell], expected: .alerted),
    Row(name: "a bell counts beside a left done", steps: [done, prompt, bell, report(.clear)], expected: .alerted),
    Row(name: "a stale ack keeps a left done", steps: [done, prompt, report(.working, "x"), .ackStale, report(.clear, "x")], expected: .done(seen: false)),
    Row(name: "the next run replaces a left done", steps: [done, prompt, working], expected: .working),
]

private let exitRows: [Row] = [
    Row(name: "exit", steps: [exit(.code(0))], expected: .exited(.code(0))),
    Row(name: "exit while blocked", steps: [working, blocked(), exit(.code(1))], expected: .exited(.code(1))),
    Row(name: "exit by signal", steps: [program, exit(.signal(9))], expected: .exited(.signal(9))),
    Row(name: "exit while alerted", steps: [bell, exit()], expected: .exited(.code(0))),
    Row(name: "exit over an unseen done", steps: [done, exit()], expected: .exited(.code(0))),
    Row(name: "nothing after exit counts", steps: [exit(), working, bell, program, .ackSeen, blocked()], expected: .exited(.code(0))),
    Row(name: "the first exit wins", steps: [exit(.code(3)), exit(.signal(15))], expected: .exited(.code(3))),
]

@Suite struct AgentReducerTableTests {
    @Test(arguments: reportRows)
    func programStatusReports(row: Row) {
        #expect(state(after: row.steps) == row.expected)
    }

    @Test(arguments: childRows)
    func childRecords(row: Row) {
        #expect(state(after: row.steps) == row.expected)
    }

    @Test(arguments: fallbackRows)
    func processFactsBellsAndNotifications(row: Row) {
        #expect(state(after: row.steps) == row.expected)
    }

    @Test(arguments: promptRows)
    func promptStartsAndProgramExits(row: Row) {
        #expect(state(after: row.steps) == row.expected)
    }

    @Test(arguments: seenRows)
    func seenRecords(row: Row) {
        #expect(state(after: row.steps) == row.expected)
    }

    @Test(arguments: exitRows)
    func exits(row: Row) {
        #expect(state(after: row.steps) == row.expected)
    }
}

@Suite struct AgentReducerTests {
    @Test func revisionMovesOnlyWhenTheStateChanges() {
        var reducer = AgentReducer(since: noon)
        #expect(reducer.revision == 0)
        let changes = run([working, working, report(.idle, "child"), blocked(), .ackSeen, done, .ackSeen, .ackSeen], on: &reducer)
        #expect(changes == [true, false, false, true, false, true, true, false])
        #expect(reducer.revision == 4)
        #expect(reducer.state == .done(seen: true))
    }

    @Test func anAckCrossingANewerEventIsIgnored() {
        var reducer = AgentReducer(since: noon)
        run([working, done], on: &reducer)
        let seenRevision = reducer.revision
        run([working, done], on: &reducer)
        let crossed = reducer.apply(.ack(revision: seenRevision), at: noon)
        #expect(!crossed)
        #expect(reducer.state == .done(seen: false))
        let current = reducer.apply(.ack(revision: reducer.revision), at: noon)
        #expect(current)
        #expect(reducer.state == .done(seen: true))
    }

    @Test func aKilledSessionLeavesTheAttentionQueueAtItsNextPrompt() {
        var reducer = AgentReducer(since: noon)
        run([shell, blocked(), shell], on: &reducer)
        let killed = SessionID(), other = SessionID()
        var queue = AttentionQueue()
        queue.update(killed, to: reducer.state, since: reducer.since)
        #expect(queue.next(from: other) == killed)
        run([prompt], on: &reducer)
        queue.update(killed, to: reducer.state, since: reducer.since)
        #expect(queue.next(from: other) == nil)
    }

    @Test func anAckDoesNotClearADoneThatArrivedAfterIt() {
        var reducer = AgentReducer(since: noon)
        run([report(.error, "us-east")], on: &reducer)
        let shown = reducer.revision
        #expect(reducer.state == .error(seen: false))
        let moved = reducer.apply(.report(ProgramStatus(.done)), at: noon)
        #expect(moved)
        #expect(reducer.revision == shown + 1)
        #expect(reducer.state == .error(seen: false))
        let crossed = reducer.apply(.ack(revision: shown), at: noon)
        #expect(!crossed)
        run([report(.clear, "us-east")], on: &reducer)
        #expect(reducer.state == .done(seen: false))
    }

    @Test(arguments: [
        Row(name: "a done beneath a blocked record", steps: [blocked(.question, "a"), done], expected: .blocked(.question)),
        Row(name: "an error beneath an unseen error", steps: [report(.error, "a"), report(.error, "b")], expected: .error(seen: false)),
        Row(name: "a new turn's done beneath a child", steps: [blocked(.auth, "x"), done, .ackSeen, working, done], expected: .blocked(.auth)),
        Row(name: "the next run's done over a left one", steps: [done, prompt, done], expected: .done(seen: false)),
        Row(name: "a bell beside a left done", steps: [done, prompt, bell], expected: .done(seen: false)),
    ])
    func somethingUnseenMovesTheRevision(row: Row) {
        var reducer = AgentReducer(since: noon)
        run(Array(row.steps.dropLast()), on: &reducer)
        let before = reducer.revision
        let changes = run(Array(row.steps.suffix(1)), on: &reducer)
        #expect(changes == [true])
        #expect(reducer.revision == before + 1)
        #expect(reducer.state == row.expected)
    }

    @Test(arguments: [
        Row(name: "a repeated unseen done", steps: [done, done], expected: .done(seen: false)),
        Row(name: "a repeated seen done", steps: [done, .ackSeen, done], expected: .done(seen: true)),
        Row(name: "a second bell", steps: [bell, bell], expected: .alerted),
        Row(name: "working beneath blocked", steps: [blocked(), report(.working, "x")], expected: .blocked(.permission)),
        Row(name: "a bell while a program reports", steps: [working, bell], expected: .working),
        Row(name: "a repeat beside an equal record", steps: [blocked(.permission, "a"), blocked(.question, "b"), blocked(.permission, "a")], expected: .blocked(.permission)),
    ])
    func nothingNewKeepsTheRevision(row: Row) {
        var reducer = AgentReducer(since: noon)
        run(Array(row.steps.dropLast()), on: &reducer)
        let before = reducer.revision
        let changes = run(Array(row.steps.suffix(1)), on: &reducer)
        #expect(changes == [false])
        #expect(reducer.revision == before)
        #expect(reducer.state == row.expected)
    }

    @Test func repeatsKeepTheLongestWaitingRecordInFront() {
        var reducer = AgentReducer(since: noon)
        run([blocked(.permission, "task/a"), blocked(.question, "task/b")], on: &reducer)
        let revision = reducer.revision
        let changes = run([blocked(.permission, "task/a"), blocked(.question, "task/b"), blocked(.permission, "task/a")], on: &reducer)
        #expect(changes == [false, false, false])
        #expect(reducer.revision == revision)
        #expect(reducer.state == .blocked(.permission))
    }

    @Test func anAckSentBeforeARepeatStillCounts() {
        var reducer = AgentReducer(since: noon)
        run([blocked(.permission, "task/a"), blocked(.question, "task/b"), report(.done, "task/c")], on: &reducer)
        let seen = reducer.revision
        run([blocked(.permission, "task/a")], on: &reducer)
        reducer.apply(.ack(revision: seen), at: noon)
        run([report(.clear, "task/a"), report(.clear, "task/b")], on: &reducer)
        #expect(reducer.state == .done(seen: true))
    }

    @Test func sinceIsWhenTheSessionEnteredItsState() {
        var reducer = AgentReducer(since: at(0))
        #expect(reducer.since == at(0))
        reducer.apply(.report(ProgramStatus(.working)), at: at(10))
        #expect(reducer.since == at(10))
        reducer.apply(.report(ProgramStatus(.working)), at: at(15))
        #expect(reducer.since == at(10))
        reducer.apply(.report(ProgramStatus(.blocked(.permission))), at: at(20))
        #expect(reducer.since == at(20))
        reducer.apply(.report(ProgramStatus(.done)), at: at(40))
        #expect(reducer.since == at(40))
        reducer.apply(.ack(revision: reducer.revision), at: at(50))
        #expect(reducer.state == .done(seen: true))
        #expect(reducer.since == at(50))
        reducer.apply(.exit(.code(0)), at: at(60))
        #expect(reducer.since == at(60))
    }

    @Test func aMoveWithinOneAttentionTierKeepsSince() {
        var reducer = AgentReducer(since: at(0))
        reducer.apply(.report(ProgramStatus(.blocked(.permission))), at: at(10))
        reducer.apply(.report(ProgramStatus(.blocked(.question))), at: at(20))
        #expect(reducer.state == .blocked(.question))
        #expect(reducer.since == at(10))

        var alerted = AgentReducer(since: at(0))
        alerted.apply(.bell, at: at(30))
        alerted.apply(.report(ProgramStatus(.done)), at: at(40))
        #expect(alerted.state == .done(seen: false))
        #expect(alerted.since == at(30))
    }

    @Test func somethingUnseenBeneathKeepsSince() {
        var reducer = AgentReducer(since: at(0))
        reducer.apply(.report(ProgramStatus(.error, id: "us-east")), at: at(10))
        let moved = reducer.apply(.report(ProgramStatus(.done)), at: at(20))
        #expect(moved)
        #expect(reducer.since == at(10))
        reducer.apply(.report(ProgramStatus(.clear, id: "us-east")), at: at(30))
        #expect(reducer.state == .done(seen: false))
        #expect(reducer.since == at(30))
    }

    @Test func aSeenDoneLeavesWithTheProgramThatSentIt() {
        var reducer = AgentReducer(since: noon)
        run([program, done, .ackSeen], on: &reducer)
        #expect(reducer.recordCount == 1)
        run([shell, programExit], on: &reducer)
        #expect(reducer.recordCount == 0)
    }

    @Test func anAckRemovesTheDoneItsProgramLeft() {
        var reducer = AgentReducer(since: noon)
        run([program, done, shell, programExit], on: &reducer)
        #expect(reducer.recordCount == 1)
        run([.ackSeen], on: &reducer)
        #expect(reducer.recordCount == 0)
        #expect(reducer.state == .idle)
    }

    @Test func holdsAtMost256RecordsAndDropsTheOldest() {
        var reducer = AgentReducer(since: noon)
        run([blocked(.auth, "first")], on: &reducer)
        for index in 0 ..< AgentReducer.recordLimit - 1 {
            reducer.apply(.report(ProgramStatus(.idle, id: "child/\(index)")), at: noon)
        }
        #expect(reducer.recordCount == AgentReducer.recordLimit)
        #expect(reducer.state == .blocked(.auth))
        reducer.apply(.report(ProgramStatus(.idle, id: "one-more")), at: noon)
        #expect(reducer.recordCount == AgentReducer.recordLimit)
        #expect(reducer.state == .idle)
    }

    @Test func updatingARecordKeepsItFromEviction() {
        var reducer = AgentReducer(since: noon)
        run([blocked(.auth, "first")], on: &reducer)
        for index in 0 ..< AgentReducer.recordLimit - 1 {
            reducer.apply(.report(ProgramStatus(.idle, id: "child/\(index)")), at: noon)
        }
        reducer.apply(.report(ProgramStatus(.blocked(.auth), id: "first")), at: noon)
        reducer.apply(.report(ProgramStatus(.idle, id: "one-more")), at: noon)
        #expect(reducer.state == .blocked(.auth))
    }

    @Test func refusesIdsOver128Bytes() {
        var reducer = AgentReducer(since: noon)
        let tooLong = reducer.apply(.report(ProgramStatus(.working, id: String(repeating: "x", count: 129))), at: noon)
        #expect(!tooLong)
        #expect(reducer.recordCount == 0)
        let longest = reducer.apply(.report(ProgramStatus(.working, id: String(repeating: "x", count: 128))), at: noon)
        #expect(longest)
    }

    @Test func randomInputsNeverBreakTheInvariants() {
        var rng = SeededGenerator(seed: 7501)
        let ids = ["", "a", "a/b", "b", "build", "build/test", "build2"]
        let states: [ProgramStatus.State] = [.idle, .working, .done, .error, .clear, .blocked(.permission), .blocked(.question)]
        for _ in 0 ..< 200 {
            var reducer = AgentReducer(since: noon)
            var exited = false
            for _ in 0 ..< 60 {
                let before = (reducer.state, reducer.revision)
                let input: AgentInput
                switch Int.random(in: 0 ..< 10, using: &rng) {
                case 0: input = .bell
                case 1: input = .foreground(Bool.random(using: &rng) ? .shell : .program)
                case 2: input = .ack(revision: Bool.random(using: &rng) ? reducer.revision : UInt64.random(in: 0 ... 5, using: &rng))
                case 3 where Int.random(in: 0 ..< 8, using: &rng) == 0: input = .exit(.code(1))
                case 4: input = .promptStart
                case 5: input = .programExit
                default:
                    input = .report(ProgramStatus(states.randomElement(using: &rng) ?? .idle, id: ids.randomElement(using: &rng) ?? ""))
                }
                let changed = reducer.apply(input, at: noon)
                if before.0 != reducer.state {
                    #expect(changed)
                }
                #expect(reducer.revision == before.1 + (changed ? 1 : 0))
                #expect(reducer.recordCount <= AgentReducer.recordLimit)
                if exited {
                    #expect(!changed)
                }
                if case .exited = reducer.state { exited = true }
            }
        }
    }
}

struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476C_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
