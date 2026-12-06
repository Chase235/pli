import PliClient
import PliProtocol

enum Listing {
    struct Row: Equatable {
        var session: SessionID
        var kind: SessionKind
        var state: AgentState
        var worktree: String
    }

    enum MatchError: Error, Equatable, CustomStringConvertible {
        case notFound(String)
        case ambiguous([String])

        var description: String {
            switch self {
            case .notFound(let id): "no live session starts with \(id)"
            case .ambiguous(let ids): "more than one session starts with that id: " + ids.joined(separator: ", ")
            }
        }
    }

    static func run(_ runtime: RuntimeDirectory) -> Int32 {
        let rows = SessionDirectory.live(in: runtime).map { live in
            Row(session: live.info.session, kind: live.info.kind, state: live.state.agent, worktree: live.info.worktree)
        }
        for line in lines(rows) {
            print(line)
        }
        return 0
    }

    static func lines(_ rows: [Row]) -> [String] {
        let states = rows.map { describe($0.state) }
        let width = states.map(\.count).max() ?? 0
        return zip(rows, states).map { row, state in
            let kind = switch row.kind {
            case .claude: "claude"
            case .shell: "shell "
            }
            return row.session.short + "  " + kind + "  " + state + String(repeating: " ", count: width - state.count) + "  "
                + printable(row.worktree)
        }
    }

    static func describe(_ state: AgentState) -> String {
        switch state {
        case .idle: "idle"
        case .working: "working"
        case .blocked(.unspecified): "blocked"
        case .blocked(let kind): "blocked: \(kind.rawValue)"
        case .done(let seen): seen ? "done, seen" : "done"
        case .error(let seen): seen ? "error, seen" : "error"
        case .alerted: "needs you"
        case .exited(.code(let code)): "exited \(code)"
        case .exited(.signal(let signal)): "killed by signal \(signal)"
        }
    }

    static func match(_ prefix: String, in sessions: [SessionID]) -> Result<SessionID, MatchError> {
        let found = sessions.filter { $0.short.hasPrefix(prefix) }
        if let exact = found.first(where: { $0.short == prefix }) { return .success(exact) }
        switch found.count {
        case 0: return .failure(.notFound(prefix))
        case 1: return .success(found[0])
        default: return .failure(.ambiguous(found.map(\.short).sorted()))
        }
    }

    /// A worktree path is text from the filesystem, so its control characters never reach the terminal.
    private static func printable(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.map { scalar in
            scalar.value < 0x20 || (0x7F ... 0x9F).contains(scalar.value) ? "?" : scalar
        }))
    }
}
