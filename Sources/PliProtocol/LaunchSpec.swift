import Foundation

/// What the app hands `pli-helper` to start one session, as JSON on the helper's standard input.
///
/// Keys: `session`, `kind` (`claude` or `shell`), `worktree`, `columns`, `rows`, and optionally `cellWidth` and
/// `cellHeight` in pixels, `scrollback` in bytes, `claudeSession`, `resume`, `name`, `environment`, `held` and
/// `claudeArguments`. A Claude session needs `claudeSession`, which goes to `--session-id`, or to `--resume` when
/// `resume` is true. `claudeArguments` follow on a new Claude session only, never on a resume.
/// `environment` is the one the session starts from, which the helper adjusts for the child as SPEC 6.2 asks;
/// without it the helper starts from its own.
public struct LaunchSpec: Hashable, Sendable {
    public enum Kind: String, Codable, Hashable, Sendable {
        case claude
        case shell
    }

    public enum Problem: Error, Hashable, Sendable {
        case tooLarge(bytes: Int)
        case undecodable(String)
        case relativeWorktree(String)
        case invalidText(field: String)
        case nameTooLong(bytes: Int)
        case invalidScrollback(Int)
        case missingClaudeSession
        case invalidEnvironment(name: String)
        case claudeArgumentsNotAllowed
    }

    public static let defaultScrollbackBytes = 10 << 20
    public static let maxScrollbackBytes = 1 << 30
    public static let maxNameBytes = 256
    public static let maxBytes = 1 << 20

    public var session: SessionID
    public var kind: Kind
    public var worktree: String
    public var size: TerminalSize
    public var scrollbackBytes: Int
    public var claudeSession: UUID?
    public var resume: Bool
    public var name: String
    public var environment: [String: String]?
    /// Variables whose launch values a Claude session's program keeps, whatever the login shell's startup files set:
    /// names alone, the values riding in the environment.
    public var held: [String]
    /// Words Claude Code takes after its session and name, on the session's first start.
    public var claudeArguments: [String]

    public init(
        session: SessionID, kind: Kind, worktree: String, size: TerminalSize,
        scrollbackBytes: Int = LaunchSpec.defaultScrollbackBytes, claudeSession: UUID? = nil, resume: Bool = false,
        name: String = "", environment: [String: String]? = nil, held: [String] = [], claudeArguments: [String] = []
    ) {
        self.held = held
        self.claudeArguments = claudeArguments
        self.session = session
        self.kind = kind
        self.worktree = worktree
        self.size = size
        self.scrollbackBytes = scrollbackBytes
        self.claudeSession = claudeSession
        self.resume = resume
        self.name = name
        self.environment = environment
    }

    public init(json bytes: some Collection<UInt8>) throws(Problem) {
        guard bytes.count <= Self.maxBytes else { throw .tooLarge(bytes: bytes.count) }
        let fields: Fields
        do {
            fields = try JSONDecoder().decode(Fields.self, from: Data(bytes))
        } catch {
            throw .undecodable(Self.describe(error))
        }
        guard let size = TerminalSize(
            columns: fields.columns, rows: fields.rows, cellWidth: fields.cellWidth ?? 0, cellHeight: fields.cellHeight ?? 0)
        else { throw .undecodable(TerminalSize.boundsReason) }
        self.init(
            session: fields.session, kind: fields.kind, worktree: fields.worktree, size: size,
            scrollbackBytes: fields.scrollback ?? Self.defaultScrollbackBytes, claudeSession: fields.claudeSession,
            resume: fields.resume ?? false, name: fields.name ?? "", environment: fields.environment, held: fields.held ?? [],
            claudeArguments: fields.claudeArguments ?? [])
        try validate()
    }

    public func encoded() throws(Problem) -> String {
        try validate()
        let fields = Fields(
            session: session, kind: kind, worktree: worktree, columns: size.columns, rows: size.rows,
            cellWidth: size.cellWidth, cellHeight: size.cellHeight, scrollback: scrollbackBytes,
            claudeSession: claudeSession, resume: resume, name: name, environment: environment, held: held.isEmpty ? nil : held,
            claudeArguments: claudeArguments.isEmpty ? nil : claudeArguments)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        do {
            return String(decoding: try encoder.encode(fields), as: UTF8.self)
        } catch {
            throw .undecodable(String(String(describing: error).prefix(300)))
        }
    }

    public func validate() throws(Problem) {
        guard !worktree.utf8.contains(0) else { throw .invalidText(field: "worktree") }
        guard worktree.hasPrefix("/") else { throw .relativeWorktree(worktree) }
        guard !name.unicodeScalars.contains(where: isControl) else { throw .invalidText(field: "name") }
        guard name.utf8.count <= Self.maxNameBytes else { throw .nameTooLong(bytes: name.utf8.count) }
        guard (0 ... Self.maxScrollbackBytes).contains(scrollbackBytes) else { throw .invalidScrollback(scrollbackBytes) }
        if kind == .claude, claudeSession == nil { throw .missingClaudeSession }
        if let environment, let name = environment.keys.sorted().first(where: { name in
            name.isEmpty || name.utf8.contains(UInt8(ascii: "=")) || name.utf8.contains(0)
                || environment[name]?.utf8.contains(0) == true
        }) {
            throw .invalidEnvironment(name: name)
        }
        // Held names go into the shell command, so each is a plain shell name.
        if let name = held.first(where: { !Self.isShellName($0) }) { throw .invalidEnvironment(name: name) }
        if !claudeArguments.isEmpty, kind == .shell || resume { throw .claudeArgumentsNotAllowed }
        guard !claudeArguments.contains(where: { $0.unicodeScalars.contains(where: isControl) }) else {
            throw .invalidText(field: "claudeArguments")
        }
    }

    static func isShellName(_ name: String) -> Bool {
        guard let first = name.utf8.first, !(UInt8(ascii: "0") ... UInt8(ascii: "9")).contains(first) else { return false }
        return name.utf8.allSatisfy { byte in
            (UInt8(ascii: "a") ... UInt8(ascii: "z")).contains(byte) || (UInt8(ascii: "A") ... UInt8(ascii: "Z")).contains(byte)
                || (UInt8(ascii: "0") ... UInt8(ascii: "9")).contains(byte) || byte == UInt8(ascii: "_")
        }
    }

    /// The kind as the protocol names it. Meaningful for a valid spec only.
    public var sessionKind: SessionKind {
        if kind == .claude, let claudeSession { return .claude(session: claudeSession) }
        return .shell
    }

    private struct Fields: Codable {
        var session: SessionID
        var kind: Kind
        var worktree: String
        var columns: UInt16
        var rows: UInt16
        var cellWidth: UInt16?
        var cellHeight: UInt16?
        var scrollback: Int?
        var claudeSession: UUID?
        var resume: Bool?
        var name: String?
        var environment: [String: String]?
        var held: [String]?
        var claudeArguments: [String]?
    }
}

extension LaunchSpec {
    fileprivate static func describe(_ error: any Error) -> String {
        guard let error = error as? DecodingError else { return "not JSON" }
        func path(_ context: DecodingError.Context) -> String {
            context.codingPath.map(\.stringValue).joined(separator: ".")
        }
        switch error {
        case .keyNotFound(let key, _): return "missing \(key.stringValue)"
        case .valueNotFound(_, let context): return "missing a value for \(path(context))"
        case .typeMismatch(_, let context): return "the wrong type for \(path(context))"
        case .dataCorrupted(let context):
            return context.codingPath.isEmpty ? "not JSON" : "an invalid value for \(path(context))"
        @unknown default: return "unreadable"
        }
    }
}

extension LaunchSpec.Problem: CustomStringConvertible {
    public var description: String {
        switch self {
        case .tooLarge(let bytes): "the spec is \(bytes) bytes, over \(LaunchSpec.maxBytes)"
        case .undecodable(let reason): reason
        case .relativeWorktree(let path): "the worktree \(path) is not an absolute path"
        case .invalidText(let field): "\(field) holds a character it cannot"
        case .nameTooLong(let bytes): "the name is \(bytes) bytes, over \(LaunchSpec.maxNameBytes)"
        case .invalidScrollback(let bytes): "scrollback \(bytes) is out of range"
        case .missingClaudeSession: "a claude session needs claudeSession"
        case .invalidEnvironment(let name): "no process can take the environment entry \(name.debugDescription)"
        case .claudeArgumentsNotAllowed: "only a new claude session takes claudeArguments"
        }
    }
}

private func isControl(_ scalar: Unicode.Scalar) -> Bool {
    scalar.value < 0x20 || (0x7F ... 0x9F).contains(scalar.value)
}
