import Darwin
import Foundation

/// A built executable started by a test, with pipes on its standard streams.
final class ChildProgram {
    let pid: pid_t
    private(set) var input: Int32
    let output: Int32
    private(set) var collected: [UInt8] = []
    private var status: Int32?

    /// The folder that holds the package's built products, beside the test bundle.
    static let products: String = {
        for bundle in Bundle.allBundles where bundle.bundlePath.hasSuffix(".xctest") {
            return bundle.bundleURL.deletingLastPathComponent().path
        }
        return TestPaths.packageRoot + "/.build/debug"
    }()

    init(_ executable: String, _ arguments: [String], environment: [String: String], newSession: Bool = false) throws {
        var stdinPipe: [Int32] = [-1, -1]
        var stdoutPipe: [Int32] = [-1, -1]
        guard pipe(&stdinPipe) == 0, pipe(&stdoutPipe) == 0 else { throw POSIXError(.EMFILE) }
        var actions: posix_spawn_file_actions_t?
        var attributes: posix_spawnattr_t?
        posix_spawn_file_actions_init(&actions)
        posix_spawnattr_init(&attributes)
        defer {
            posix_spawn_file_actions_destroy(&actions)
            posix_spawnattr_destroy(&attributes)
        }
        posix_spawn_file_actions_adddup2(&actions, stdinPipe[0], STDIN_FILENO)
        posix_spawn_file_actions_adddup2(&actions, stdoutPipe[1], STDOUT_FILENO)
        posix_spawn_file_actions_adddup2(&actions, stdoutPipe[1], STDERR_FILENO)
        var flags = Int16(POSIX_SPAWN_CLOEXEC_DEFAULT)
        if newSession { flags |= Int16(POSIX_SPAWN_SETSID) }
        posix_spawnattr_setflags(&attributes, flags)
        var argv = ([executable] + arguments).map { strdup($0) } + [nil]
        var envp = environment.map { strdup("\($0.key)=\($0.value)") } + [nil]
        defer {
            argv.forEach { free($0) }
            envp.forEach { free($0) }
        }
        var child: pid_t = 0
        let result = posix_spawn(&child, executable, &actions, &attributes, &argv, &envp)
        close(stdinPipe[0])
        close(stdoutPipe[1])
        guard result == 0 else {
            close(stdinPipe[1])
            close(stdoutPipe[0])
            throw POSIXError(POSIXErrorCode(rawValue: result) ?? .ENOENT)
        }
        pid = child
        input = stdinPipe[1]
        output = stdoutPipe[0]
        _ = fcntl(output, F_SETFL, fcntl(output, F_GETFL) | O_NONBLOCK)
    }

    deinit {
        closeInput()
        close(output)
        if status == nil {
            kill(pid, SIGKILL)
            _ = wait(timeout: 5)
        }
    }

    var text: String { String(decoding: collected, as: UTF8.self) }

    func write(_ text: String) {
        _ = Array(text.utf8).withUnsafeBytes { Darwin.write(input, $0.baseAddress, $0.count) }
    }

    /// The program reads the end of its standard input.
    func closeInput() {
        guard input >= 0 else { return }
        close(input)
        input = -1
    }

    /// Reads standard output until `done` holds, the pipe closes, or the deadline passes. Returns whether `done`
    /// holds.
    @discardableResult
    func read(until done: (String) -> Bool, timeout: Double = 15) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        var buffer = [UInt8](repeating: 0, count: 65536)
        while !done(text), Date() < deadline {
            var entry = pollfd(fd: output, events: Int16(POLLIN), revents: 0)
            guard poll(&entry, 1, 50) > 0 else { continue }
            let count = Darwin.read(output, &buffer, buffer.count)
            if count > 0 {
                collected += buffer[0 ..< count]
            } else if count == 0 {
                return done(text)
            }
        }
        return done(text)
    }

    /// Waits for the end of standard output. The helper closes it once it is ready.
    func readToEnd(timeout: Double = 15) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        var buffer = [UInt8](repeating: 0, count: 4096)
        while Date() < deadline {
            var entry = pollfd(fd: output, events: Int16(POLLIN), revents: 0)
            guard poll(&entry, 1, 50) > 0 else { continue }
            let count = Darwin.read(output, &buffer, buffer.count)
            if count > 0 {
                collected += buffer[0 ..< count]
            } else if count == 0 || (errno != EAGAIN && errno != EINTR) {
                return true
            }
        }
        return false
    }

    func signal(_ number: Int32) {
        kill(pid, number)
    }

    /// The raw wait status, or nil when the program is still running after `timeout`.
    func wait(timeout: Double = 15) -> Int32? {
        if let status { return status }
        status = reap(pid, timeout: timeout)
        return status
    }
}

/// What the kernel counts for a process: its footprint, its CPU time and its wakeups.
struct Usage {
    var footprint: UInt64
    var cpuNanoseconds: UInt64
    var wakeups: UInt64

    init?(_ pid: pid_t) {
        var info = rusage_info_v4()
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) }
        }
        guard result == 0 else { return nil }
        var timebase = mach_timebase_info_data_t()
        mach_timebase_info(&timebase)
        let ticks = info.ri_user_time &+ info.ri_system_time
        footprint = info.ri_phys_footprint
        cpuNanoseconds = ticks &* UInt64(timebase.numer) / UInt64(max(1, timebase.denom))
        wakeups = info.ri_pkg_idle_wkups &+ info.ri_interrupt_wkups
    }
}
