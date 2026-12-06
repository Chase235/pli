/// One invocation of `pli`.
enum CLICommand: Equatable {
    case help
    case version
    case list
    /// `id` is a short id or a prefix of one, lowercase.
    case attach(id: String, write: Bool)
    /// A folder as typed, which `main` makes absolute against the working folder.
    case open(folder: String)

    struct UsageError: Error, Equatable {
        let message: String
    }

    static let usage = """
        usage: pli list
               pli attach [--write] <id>
               pli open <folder>
               pli version

        list     shows each live session: its short id, kind, state and worktree
        attach   shows a session here; --write sends what you type, Ctrl-\\ detaches
        open     opens a frame in the folder, in the room pli shows, or brings forward the one open there
        """

    static func parse(_ arguments: [String]) -> Result<CLICommand, UsageError> {
        guard let verb = arguments.first else { return .success(.help) }
        let rest = Array(arguments.dropFirst())
        switch verb {
        case "help", "--help", "-h":
            return rest.isEmpty ? .success(.help) : .failure(UsageError(message: "help takes no arguments"))
        case "version", "--version":
            return rest.isEmpty ? .success(.version) : .failure(UsageError(message: "version takes no arguments"))
        case "list":
            return rest.isEmpty ? .success(.list) : .failure(UsageError(message: "list takes no arguments"))
        case "attach":
            let write = rest.contains("--write") || rest.contains("-w")
            let ids = rest.filter { $0 != "--write" && $0 != "-w" }
            guard ids.count == 1, let id = shortID(ids[0]) else {
                return .failure(UsageError(message: "attach takes one session id"))
            }
            return .success(.attach(id: id, write: write))
        case "open":
            guard rest.count == 1, !rest[0].isEmpty else { return .failure(UsageError(message: "open takes one folder")) }
            return .success(.open(folder: rest[0]))
        default:
            return .failure(UsageError(message: "unknown command \(verb)"))
        }
    }

    /// A full session UUID reads as its short id. Otherwise one to eight hex digits.
    private static func shortID(_ text: String) -> String? {
        let lower = text.lowercased()
        if lower.count == 36, let first = lower.split(separator: "-").first, first.count == 8, isHex(first) {
            return String(first)
        }
        guard (1 ... 8).contains(lower.count), isHex(lower[...]) else { return nil }
        return lower
    }

    private static func isHex(_ text: Substring) -> Bool {
        text.utf8.allSatisfy { (UInt8(ascii: "0") ... UInt8(ascii: "9")).contains($0) || (UInt8(ascii: "a") ... UInt8(ascii: "f")).contains($0) }
    }
}
