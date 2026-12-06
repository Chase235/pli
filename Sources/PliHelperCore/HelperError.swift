import Darwin
import PliClient
import PliProtocol
import PliTerminal

public enum HelperError: Error, Hashable, Sendable {
    case usage(String)
    case noSpec
    case invalidSpec(LaunchSpec.Problem)
    case runtimeDirectory(path: String, problem: String)
    case socketPathTooLong(bytes: Int)
    case alreadyRunning(socket: String)
    case systemCall(String, errno: Int32)
    case spawn(SpawnError)
    case terminal(TerminalError)

    /// The helper's exit status, from the codes in the sysexits manual page.
    public var exitCode: Int32 {
        switch self {
        case .usage: 64
        case .invalidSpec: 65
        case .noSpec: 66
        case .runtimeDirectory, .socketPathTooLong: 73
        case .alreadyRunning: 75
        case .systemCall, .spawn, .terminal: 71
        }
    }
}

extension HelperError: CustomStringConvertible {
    public var description: String {
        switch self {
        case .usage(let text): text
        case .noSpec: "standard input held no launch spec"
        case .invalidSpec(let problem): "invalid launch spec: \(problem)"
        case .runtimeDirectory(let path, let problem): "runtime directory \(path): \(problem)"
        case .socketPathTooLong(let bytes): "the socket path is \(bytes) bytes, over the 103 a socket allows"
        case .alreadyRunning(let socket): "a live helper already answers at \(socket)"
        case .systemCall(let call, let code): "\(call) failed: \(String(cString: strerror(code)))"
        case .spawn(let error): "the session could not start: \(error)"
        case .terminal(let error): "the terminal could not start: \(error)"
        }
    }
}

extension HelperError {
    init(_ error: ClientError) {
        switch error {
        case .socketPathTooLong(let bytes): self = .socketPathTooLong(bytes: bytes)
        case .systemCall(let call, let code): self = .systemCall(call, errno: code)
        case .connect(_, let code): self = .systemCall("connect", errno: code)
        default: self = .systemCall(String(describing: error), errno: EIO)
        }
    }
}
