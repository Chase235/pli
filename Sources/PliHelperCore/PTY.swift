import Darwin
import PliProtocol
import PliSpawn

/// Where starting a child in a PTY failed. Stages from `session` to `exec` happen in the child after fork.
public enum SpawnStage: Int32, Hashable, Sendable {
    case openMaster = 1
    case grant = 2
    case unlock = 3
    case slaveName = 4
    case openSlave = 5
    case terminalModes = 6
    case windowSize = 7
    case reportPipe = 8
    case fork = 9
    case session = 10
    case controllingTerminal = 11
    case standardStreams = 12
    case directory = 13
    case exec = 14
    case report = 15
    case nonblocking = 16
}

public enum SpawnError: Error, Hashable, Sendable {
    case invalidRequest(String)
    case failed(SpawnStage, errno: Int32)
}

/// One program to start in a new PTY. `arguments` is the whole argument vector, `environment` the whole
/// environment as `KEY=VALUE` entries. Nothing is inherited.
struct PTYRequest: Hashable, Sendable {
    var executable: String
    var arguments: [String]
    var environment: [String]
    var directory: String
    var size: TerminalSize
}

struct PTYChild: Hashable, Sendable {
    let pid: pid_t
    /// Non-blocking and close-on-exec. The caller owns it.
    let master: Int32
}

enum PTY {
    static func spawn(_ request: PTYRequest) throws(SpawnError) -> PTYChild {
        try validate(request)
        var arguments = request.arguments.map { strdup($0) }
        var environment = request.environment.map { strdup($0) }
        defer {
            arguments.forEach { free($0) }
            environment.forEach { free($0) }
        }
        guard !arguments.contains(nil), !environment.contains(nil) else { throw .failed(.fork, errno: ENOMEM) }
        arguments.append(nil)
        environment.append(nil)
        let size = request.size
        let width = UInt16(clamping: Int(size.columns) * Int(size.cellWidth))
        let height = UInt16(clamping: Int(size.rows) * Int(size.cellHeight))
        let result = pli_spawn_pty(
            request.executable, arguments, environment, request.directory, size.rows, size.columns, width, height)
        guard result.stage == 0 else {
            throw .failed(SpawnStage(rawValue: result.stage) ?? .report, errno: result.error)
        }
        return PTYChild(pid: result.pid, master: result.master)
    }

    static func validate(_ request: PTYRequest) throws(SpawnError) {
        func clean(_ text: String) -> Bool { !text.utf8.contains(0) }
        guard request.executable.hasPrefix("/"), clean(request.executable) else {
            throw .invalidRequest("the executable must be an absolute path")
        }
        guard !request.arguments.isEmpty else { throw .invalidRequest("the argument vector is empty") }
        guard request.arguments.allSatisfy(clean) else { throw .invalidRequest("an argument contains NUL") }
        for entry in request.environment {
            guard clean(entry), let equals = entry.utf8.firstIndex(of: UInt8(ascii: "=")), equals != entry.utf8.startIndex else {
                throw .invalidRequest("an environment entry is not KEY=VALUE")
            }
        }
        guard request.directory.hasPrefix("/"), clean(request.directory) else {
            throw .invalidRequest("the directory must be an absolute path")
        }
    }
}
