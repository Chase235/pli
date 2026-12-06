public struct CommandFailure: Hashable, Sendable, CustomStringConvertible {
    public var executable: String
    public var arguments: [String]
    public var status: ExitStatus
    /// Standard error, trimmed.
    public var message: String

    public init(executable: String, arguments: [String], status: ExitStatus, message: String) {
        self.executable = executable
        self.arguments = arguments
        self.status = status
        self.message = message
    }

    public var description: String {
        let tool = executable.split(separator: "/").last.map(String.init) ?? executable
        return "\(tool) \(arguments.joined(separator: " ")) ended with \(status): \(message)"
    }
}

public enum GitError: Error, Hashable, Sendable {
    case toolNotFound(String)
    case invalidArgument(String)
    case run(RunError)
    case commandFailed(CommandFailure)
    case parse(ParseError)
    case worktreeNotFound(String)
    /// wt wants to ask about a project's hooks and has no terminal to ask in.
    case approvalRequired(CommandFailure)
    case removalBlocked(RemovalReport)
    case removalNeedsConfirmation(RemovalReport)
    case removalChanged(RemovalReport)
    /// The worktree and its branch exist, but the command that made them failed afterwards, as
    /// when a hook exits non-zero. Both stay on disk, so the caller can open a leaf there or
    /// offer to remove it.
    indirect case partiallyCreated(CreatedWorktree, cause: GitError)
}

extension GitError {
    /// git ran in a folder that is in no repository, which is an answer and not a fault.
    public var isNotARepository: Bool {
        guard case .commandFailed(let failure) = self, failure.status == .exited(128) else { return false }
        return failure.message.contains("not a git repository")
    }
}
