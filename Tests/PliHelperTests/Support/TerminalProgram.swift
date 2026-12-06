import Darwin
import Foundation
import PliProtocol
@testable import PliHelperCore

/// A built program on a PTY of its own, the way a person runs one in a terminal. Everything it writes to the
/// terminal is kept.
final class TerminalProgram {
    let pid: pid_t
    let master: Int32
    private let reader: MasterReader
    private var status: Int32?

    init(_ executable: String, _ arguments: [String], environment: [String: String], directory: String, size: TerminalSize) throws {
        let child = try PTY.spawn(PTYRequest(
            executable: executable, arguments: [executable] + arguments,
            environment: environment.map { $0.key + "=" + $0.value }, directory: directory, size: size))
        pid = child.pid
        master = child.master
        reader = MasterReader(child.master)
    }

    deinit {
        close(master)
        if status == nil {
            kill(pid, SIGKILL)
            _ = reap(pid, timeout: 5)
        }
    }

    var bytes: [UInt8] { reader.bytes }
    var text: String { reader.text }

    func type(_ text: String) {
        _ = Array(text.utf8).withUnsafeBytes { Darwin.write(master, $0.baseAddress, $0.count) }
    }

    @discardableResult
    func read(until done: (String) -> Bool, timeout: Double = 10) -> Bool {
        reader.read(until: done, timeout: timeout)
    }

    /// Reads until the program exits, then returns its wait status. Nil when it is still running after `timeout`.
    func wait(timeout: Double = 10) -> Int32? {
        if let status { return status }
        let deadline = Date().addingTimeInterval(timeout)
        var raw: Int32 = 0
        while Date() < deadline {
            reader.read(until: { _ in false }, timeout: 0.05)
            let result = waitpid(pid, &raw, WNOHANG)
            if result == pid {
                reader.read(until: { _ in false }, timeout: 0.05)
                status = raw
                return raw
            }
            if result < 0, errno != EINTR { return nil }
        }
        return nil
    }
}
