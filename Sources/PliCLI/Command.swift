import PliProtocol

/// One invocation of `pli`.
enum CLICommand: Equatable {
    case help
    case version
    case list
    /// `id` is a short id or a prefix of one, lowercase.
    case attach(id: String, write: Bool)
    /// A folder as typed, which `main` makes absolute against the working folder. `room` counts from 1 on the switch.
    case open(folder: String, claude: Bool, room: Int?)
    case favorite(folders: [String], remove: Bool)
    case room(number: Int, name: String)
    case key(room: Int)
    case grokKey
    case grokBot(name: String, role: String, mark: String?)
    case grokBots

    struct UsageError: Error, Equatable {
        let message: String
    }

    static let maxRoomName = 64

    static let usage = """
        usage: pli list
               pli attach [--write] <id>
               pli open [--claude] [--room <number>] <folder>
               pli favorite [--remove] <folder>...
               pli room <number> --name <name>
               pli key <room number>
               pli grok key
               pli grok bot <name> <role> [--mark <mark>]
               pli grok bots
               pli version

        list      shows each live session: its short id, kind, state and worktree
        attach    shows a session here; --write sends what you type, Ctrl-\\ detaches
        open      opens a frame in the folder, in the room pli shows or the one numbered, or brings forward the one open there; --claude opens Claude Code
        favorite  adds the folders to the favorites Cmd-T lists; --remove takes them off
        room      renames the room numbered on the switch
        key       keeps a provider's key for the room in the Keychain, with your typing hidden
        grok      key keeps a Grok Build key in the Keychain, pasted at its prompt or piped in; bot names a Grok Bot and
                  its role, with a mark if you choose one; bots lists the bots the Grok room shows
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
            return parseOpen(rest)
        case "favorite":
            let remove = rest.first == "--remove"
            let folders = remove ? Array(rest.dropFirst()) : rest
            guard (1 ... 9).contains(folders.count), !folders.contains(where: \.isEmpty) else {
                return .failure(UsageError(message: "favorite takes one to nine folders"))
            }
            return .success(.favorite(folders: folders, remove: remove))
        case "room":
            guard rest.count == 3, rest[1] == "--name", let number = roomNumber(rest[0]), isRoomName(rest[2]) else {
                return .failure(UsageError(message: "room takes a number from 1 to 9 and --name with a name"))
            }
            return .success(.room(number: number, name: rest[2]))
        case "key":
            guard rest.count == 1, let room = roomNumber(rest[0]) else {
                return .failure(UsageError(message: "key takes one room number"))
            }
            return .success(.key(room: room))
        case "grok":
            return parseGrok(rest)
        default:
            return .failure(UsageError(message: "unknown command \(verb)"))
        }
    }

    /// Flags in any order, then one folder.
    private static func parseOpen(_ rest: [String]) -> Result<CLICommand, UsageError> {
        var claude = false
        var room: Int?
        var folders: [String] = []
        var words = rest[...]
        while let word = words.popFirst() {
            switch word {
            case "--claude":
                claude = true
            case "--room":
                guard room == nil, let next = words.popFirst(), let number = roomNumber(next) else {
                    return .failure(UsageError(message: "--room takes a number from 1 to 9"))
                }
                room = number
            default:
                folders.append(word)
            }
        }
        guard folders.count == 1, !folders[0].isEmpty else { return .failure(UsageError(message: "open takes one folder")) }
        return .success(.open(folder: folders[0], claude: claude, room: room))
    }

    /// The key never comes as an argument, so `grok key` takes none.
    private static func parseGrok(_ rest: [String]) -> Result<CLICommand, UsageError> {
        switch rest.first {
        case "key" where rest.count == 1:
            return .success(.grokKey)
        case "bots" where rest.count == 1:
            return .success(.grokBots)
        case "bot":
            var mark: String?
            var words: [String] = []
            var rest = rest.dropFirst()
            while let word = rest.popFirst() {
                guard word == "--mark" else {
                    words.append(word)
                    continue
                }
                guard mark == nil, let next = rest.popFirst(), !next.isEmpty else {
                    return .failure(UsageError(message: "--mark takes one mark"))
                }
                mark = next
            }
            guard words.count == 2 else { return .failure(UsageError(message: "grok bot takes a name and a role")) }
            if let problem = GrokBotRules.nameProblem(words[0]) ?? GrokBotRules.roleProblem(words[1]) {
                return .failure(UsageError(message: problem))
            }
            return .success(.grokBot(name: words[0], role: words[1], mark: mark))
        default:
            return .failure(UsageError(message: "grok takes key, bot or bots"))
        }
    }

    private static func roomNumber(_ text: String) -> Int? {
        guard text.count == 1, let number = Int(text), (1 ... 9).contains(number) else { return nil }
        return number
    }

    private static func isRoomName(_ name: String) -> Bool {
        !name.isEmpty && name.count <= maxRoomName
            && !name.unicodeScalars.contains { $0.value < 0x20 || (0x7F ... 0x9F).contains($0.value) }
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
