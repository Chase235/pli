import Darwin
import PliProtocol

/// How a shell reads quoted words. fish treats a backslash inside single quotes as an escape, POSIX shells do not.
enum ShellDialect: Hashable, Sendable {
    case posix
    case fish

    init(shell: String) {
        self = shell.split(separator: "/").last == "fish" ? .fish : .posix
    }
}

enum ShellQuote {
    /// One word that the shell reads back as exactly `text`.
    static func quote(_ text: String, for dialect: ShellDialect) -> String {
        if !text.isEmpty, text.utf8.allSatisfy(isSafe) { return text }
        switch dialect {
        case .posix:
            return "'" + text.replacingOccurrences(of: "'", with: #"'\''"#) + "'"
        case .fish:
            let escaped = text.replacingOccurrences(of: #"\"#, with: #"\\"#).replacingOccurrences(of: "'", with: #"\'"#)
            return "'" + escaped + "'"
        }
    }

    // `=` is left out because zsh expands a leading `=word` to a command path.
    private static func isSafe(_ byte: UInt8) -> Bool {
        switch byte {
        case UInt8(ascii: "a") ... UInt8(ascii: "z"), UInt8(ascii: "A") ... UInt8(ascii: "Z"), UInt8(ascii: "0") ... UInt8(ascii: "9"):
            true
        case UInt8(ascii: "_"), UInt8(ascii: "@"), UInt8(ascii: "%"), UInt8(ascii: "+"), UInt8(ascii: ":"), UInt8(ascii: ","),
             UInt8(ascii: "."), UInt8(ascii: "/"), UInt8(ascii: "-"):
            true
        default:
            false
        }
    }
}

/// The argument vector a session starts with: the user's login shell, which for a Claude session runs Claude Code
/// and then becomes a login shell in the same worktree when Claude exits.
enum LoginCommand {
    static func arguments(for spec: LaunchSpec, shell: String) -> [String] {
        guard spec.kind == .claude, let claude = spec.claudeSession else { return [shell, "-l"] }
        let dialect = ShellDialect(shell: shell)
        var words = ["claude", spec.resume ? "--resume" : "--session-id", claude.uuidString.lowercased()]
        if !spec.name.isEmpty {
            words += ["-n", ShellQuote.quote(spec.name, for: dialect)]
        }
        words += spec.claudeArguments.map { ShellQuote.quote($0, for: dialect) }
        let command = restore(spec.held, for: dialect) + words.joined(separator: " ") + "; exec " + ShellQuote.quote(shell, for: dialect) + " -l"
        return [shell, "-l", "-c", command]
    }

    /// Runs after the login shell's startup files: each held variable takes its launch value back from its
    /// `PLI_HELD_` copy, or is removed when it had none, and the copy goes.
    static func restore(_ held: [String], for dialect: ShellDialect) -> String {
        held.map { name in
            let copy = "PLI_HELD_" + name
            switch dialect {
            case .posix:
                return "if [ -n \"${\(copy)+x}\" ]; then export \(name)=\"$\(copy)\"; else unset \(name); fi; unset \(copy); "
            case .fish:
                return "if set -q \(copy); set -gx \(name) $\(copy); else; set -e \(name); end; set -e \(copy); "
            }
        }.joined()
    }
}

enum ShellResolver {
    /// `SHELL` when it names an executable, then the account's shell, then zsh, then sh.
    static func resolve(
        environment: [String: String], isExecutable: (String) -> Bool = isExecutableFile,
        accountShell: () -> String? = accountShell
    ) -> String {
        for candidate in [environment["SHELL"], accountShell(), "/bin/zsh", "/bin/sh"] {
            if let candidate, candidate.hasPrefix("/"), isExecutable(candidate) { return candidate }
        }
        return "/bin/sh"
    }

    static func accountShell() -> String? { Account.loginShell() }

    static func isExecutableFile(_ path: String) -> Bool {
        var info = stat()
        return stat(path, &info) == 0 && info.st_mode & S_IFMT == S_IFREG && access(path, X_OK) == 0
    }
}

/// The child's environment: the helper's own, with pli named as the terminal, Claude Code's full feature set turned
/// on, and the variables that would make a program believe it runs in another terminal removed. Credentials and
/// everything else pass through.
enum ChildEnvironment {
    static let removedNames: Set<String> = ["CLAUDECODE", "CLAUDE_CODE_ENTRYPOINT"]
    static let removedPrefixes = ["TERN_", "WARP_", "ITERM_", "GHOSTTY_", "KITTY_", "WEZTERM_"]

    static func build(from base: [String: String], session: SessionID, socket: String, shell: String, held: [String] = []) -> [String] {
        var environment = base.filter { key, value in isPassable(key, value) && !isRemoved(key) && !key.hasPrefix("PLI_HELD_") }
        for name in held { if let value = environment[name] { environment["PLI_HELD_" + name] = value } }
        environment["TERM"] = "xterm-256color"
        environment["COLORTERM"] = "truecolor"
        environment["TERM_PROGRAM"] = "pli"
        environment["TERM_PROGRAM_VERSION"] = Release.version
        environment["PLI_SESSION"] = session.description
        environment["PLI_SOCKET"] = socket
        environment["SHELL"] = shell
        // Claude Code 2.1.330 turns these on itself only in terminals it knows by name, and pli is not one.
        environment["FORCE_HYPERLINK"] = "1"
        environment["CLAUDE_CODE_FORCE_SYNC_OUTPUT"] = "1"
        environment["CLAUDE_CODE_FORCE_STRIKETHROUGH"] = "1"
        return environment.map { $0.key + "=" + $0.value }.sorted()
    }

    static func isRemoved(_ name: String) -> Bool {
        removedNames.contains(name) || removedPrefixes.contains { name.hasPrefix($0) }
    }

    private static func isPassable(_ key: String, _ value: String) -> Bool {
        !key.isEmpty && !key.utf8.contains(UInt8(ascii: "=")) && !key.utf8.contains(0) && !value.utf8.contains(0)
    }
}
