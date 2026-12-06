import GhosttyVt

/// An error from the terminal wrapper or from libghostty-vt.
public enum TerminalError: Error, Hashable, Sendable {
    /// An argument was out of range. The value names the argument.
    case invalidArgument(String)
    case outOfMemory
    case unsafePaste
    case invalidSnapshot
    /// The stream is inside a sequence longer than the continuation limit; retry once it ends.
    case snapshotUnavailable
    case iterationInProgress
    case library(call: String, code: Int32)
}

extension TerminalError: CustomStringConvertible {
    public var description: String {
        switch self {
        case .invalidArgument(let name): "invalid argument: \(name)"
        case .outOfMemory: "libghostty-vt is out of memory"
        case .unsafePaste: "the paste could run a command"
        case .invalidSnapshot: "the bytes are not a readable snapshot"
        case .snapshotUnavailable: "no snapshot while a long sequence is unfinished"
        case .iterationInProgress: "the render state is already iterating"
        case .library(let call, let code): "\(call) failed with result \(code)"
        }
    }
}

extension TerminalError {
    init(_ result: GhosttyResult, call: StaticString) {
        self = result == GHOSTTY_OUT_OF_MEMORY
            ? .outOfMemory
            : .library(call: call.description, code: result.rawValue)
    }
}

@inline(__always)
func check(_ result: GhosttyResult, _ call: StaticString) throws(TerminalError) {
    if result != GHOSTTY_SUCCESS { throw TerminalError(result, call: call) }
}
