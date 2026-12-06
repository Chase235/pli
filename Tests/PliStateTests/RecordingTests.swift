import Foundation
import Testing
import PliProtocol
import PliState

/// The recordings in `Recordings/` hold what a helper learns from a real Claude Code session, run on a PTY the way
/// SPEC 6.2 starts a leaf: `zsh -l -c "claude --session-id <uuid>; exec zsh -l"`, with a prompt that marks itself
/// with OSC 133;A. Each line is one fact in arrival order. `foreground` is tcgetpgrp at a read that carried an event
/// or changed it. `report` and `prompt` come from libghostty-vt's callbacks. `program-exit` is the shell's exec, or
/// the foreground group leaving a program. `ack` is the user typing into the leaf, where the app sends Ack. Ids are
/// percent-encoded, and titles and messages are not kept.
private enum Recorded: Sendable {
    case input(AgentInput)
    case ack
}

private enum RecordingError: Error, CustomStringConvertible {
    case missing(String)
    case unreadable(String, line: Int, text: String)

    var description: String {
        switch self {
        case .missing(let name): "no recording named \(name)"
        case .unreadable(let name, let line, let text): "\(name).txt line \(line) does not read: \(text)"
        }
    }
}

private func load(_ name: String) throws -> [Recorded] {
    guard let url = Bundle.module.url(forResource: name, withExtension: "txt", subdirectory: "Recordings") else {
        throw RecordingError.missing(name)
    }
    let text = try String(contentsOf: url, encoding: .utf8)
    var steps: [Recorded] = []
    for (index, line) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated()
    where !line.isEmpty && !line.hasPrefix("#") {
        guard let step = parse(line) else { throw RecordingError.unreadable(name, line: index + 1, text: String(line)) }
        steps.append(step)
    }
    return steps
}

private func parse(_ line: Substring) -> Recorded? {
    let words = line.split(separator: " ")
    switch (words.first ?? "", words.count) {
    case ("ack", 1): return .ack
    case ("prompt", 1): return .input(.promptStart)
    case ("program-exit", 1): return .input(.programExit)
    case ("bell", 1): return .input(.bell)
    case ("notification", 1): return .input(.notification)
    case ("foreground", 2) where words[1] == "shell": return .input(.foreground(.shell))
    case ("foreground", 2) where words[1] == "program": return .input(.foreground(.program))
    case ("exit", 3):
        guard let value = Int32(words[2]) else { return nil }
        if words[1] == "code" { return .input(.exit(.code(value))) }
        if words[1] == "signal" { return .input(.exit(.signal(value))) }
        return nil
    case ("report", 2...): return report(words.dropFirst())
    default: return nil
    }
}

private func report(_ words: ArraySlice<Substring>) -> Recorded? {
    guard let name = words.first else { return nil }
    var kind: BlockedKind?
    var id = ""
    for word in words.dropFirst() {
        if word.hasPrefix("kind="), let parsed = BlockedKind(rawValue: String(word.dropFirst(5))) {
            kind = parsed
        } else if word.hasPrefix("id="), let decoded = String(word.dropFirst(3)).removingPercentEncoding {
            id = decoded
        } else {
            return nil
        }
    }
    let state: ProgramStatus.State
    switch name {
    case "blocked": state = .blocked(kind ?? .unspecified)
    case _ where kind != nil: return nil
    case "idle": state = .idle
    case "working": state = .working
    case "done": state = .done
    case "error": state = .error
    case "clear": state = .clear
    default: return nil
    }
    return .input(.report(ProgramStatus(state, id: id)))
}

private let start = Timestamp(milliseconds: 1_763_726_400_000)

private func apply(_ step: Recorded, at index: Int, to reducer: inout AgentReducer) {
    let time = Timestamp(milliseconds: start.milliseconds + Int64(index) * 100)
    switch step {
    case .input(let input): reducer.apply(input, at: time)
    case .ack: reducer.apply(.ack(revision: reducer.revision), at: time)
    }
}

/// Every state the leaf shows, in order, with repeats folded.
private func shown(by steps: [Recorded]) -> (AgentReducer, [AgentState]) {
    var reducer = AgentReducer(since: start)
    var states = [reducer.state]
    for (index, step) in steps.enumerated() {
        apply(step, at: index, to: &reducer)
        if states.last != reducer.state {
            states.append(reducer.state)
        }
    }
    return (reducer, states)
}

struct RecordedSession: Sendable, CustomTestStringConvertible {
    let name: String
    let shows: [AgentState]
    var testDescription: String { name }
}

private let sessions: [RecordedSession] = [
    RecordedSession(name: "permission-answered", shows: [
        .idle, .working, .blocked(.permission), .working, .done(seen: false), .done(seen: true), .working, .idle,
        .exited(.code(0)),
    ]),
    RecordedSession(name: "esc-interrupt", shows: [.idle, .working, .idle, .working, .idle, .exited(.code(0))]),
    RecordedSession(name: "subagent", shows: [
        .idle, .working, .done(seen: false), .done(seen: true), .working, .idle, .exited(.code(0)),
    ]),
    RecordedSession(name: "kill-at-permission", shows: [.idle, .working, .blocked(.permission), .idle, .exited(.code(0))]),
    RecordedSession(name: "kill-mid-turn", shows: [.idle, .working, .idle, .exited(.code(0))]),
    RecordedSession(name: "startup-dialog", shows: [.idle, .blocked(.unspecified), .idle, .working, .idle, .exited(.code(0))]),
    RecordedSession(name: "kill-after-seen-done", shows: [
        .idle, .working, .done(seen: false), .done(seen: true), .idle, .working, .alerted, .idle, .exited(.code(0)),
    ]),
]

@Suite struct RecordedSessionTests {
    @Test(arguments: sessions)
    func theLeafShowsWhatTheSessionDid(session: RecordedSession) throws {
        let steps = try load(session.name)
        #expect(shown(by: steps).1 == session.shows)
    }

    @Test(arguments: sessions)
    func noRecordOutlivesTheProgram(session: RecordedSession) throws {
        var steps = try load(session.name)
        guard case .input(.exit) = steps.last else {
            Issue.record("\(session.name) does not end with the shell's exit")
            return
        }
        steps.removeLast()
        let (reducer, _) = shown(by: steps)
        #expect(reducer.recordCount == 0)
        #expect(reducer.state == .idle)
    }

    @Test func everySampleReadsTheShellWhileClaudeRuns() throws {
        for session in sessions {
            let steps = try load(session.name)
            let claudeRun = steps.prefix { $0 != .input(.programExit) }
            #expect(claudeRun.count < steps.count, "\(session.name) never reaches the login shell")
            for case .input(.foreground(let sample)) in claudeRun {
                #expect(sample == .shell, "\(session.name)")
            }
        }
    }

    @Test func aKilledSessionLeavesTheAttentionQueueAtTheShellsPrompt() throws {
        let killed = SessionID(), other = SessionID()
        var reducer = AgentReducer(since: start)
        var queue = AttentionQueue()
        var queued: [Bool] = []
        for (index, step) in try load("kill-at-permission").enumerated() {
            if case .input(.exit) = step { break }
            apply(step, at: index, to: &reducer)
            queue.update(killed, to: reducer.state, since: reducer.since)
            queued.append(queue.tier(of: killed) != nil)
        }
        #expect(queued.contains(true))
        #expect(queued.last == false)
        #expect(queue.next(from: other) == nil)
    }

    @Test func aSubagentArrivesAsAChildRecordAndClears() throws {
        let reports = try load("subagent").compactMap { step -> ProgramStatus? in
            guard case .input(.report(let report)) = step else { return nil }
            return report
        }
        let child = try #require(reports.first { !$0.id.isEmpty })
        #expect(child.state == .working)
        #expect(reports.contains(ProgramStatus(.clear, id: child.id)))
    }

    @Test func malformedLinesAreRefused() {
        let lines = [
            "report", "report dreaming", "report idle kind=permission", "report blocked kind=payment",
            "report working colour=red", "foreground", "foreground editor", "exit code", "exit code x",
            "exit status 1", "ack ack", "prompt now", "teleport",
        ]
        for line in lines {
            #expect(parse(line[...]) == nil, "\(line)")
        }
        #expect(parse("report blocked id=build%2Ftest")?.reportID == "build/test")
    }
}

extension Recorded {
    fileprivate var reportID: String? {
        guard case .input(.report(let report)) = self else { return nil }
        return report.id
    }
}

extension Recorded: Equatable {}
