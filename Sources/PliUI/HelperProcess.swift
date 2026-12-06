import CryptoKit
import Darwin
import Foundation
import PliProtocol

enum InstallError: Error, Hashable, Sendable {
    case missing(path: String)
    case unreadable(path: String, String)
    case copy(path: String, String)
}

/// Copies the bundled helper to a folder named for its contents, as SPEC 6.2 asks, so a rebuilt app never
/// replaces the binary that a running helper was started from.
struct HelperInstaller: Sendable {
    let source: URL
    let directory: URL

    func install() throws(InstallError) -> URL {
        let id = try Self.buildID(of: source)
        let folder = directory.appendingPathComponent(id, isDirectory: true)
        let target = folder.appendingPathComponent("pli-helper")
        if Self.isRegularFile(target), (try? Self.buildID(of: target)) == id { return target }
        let staging = folder.appendingPathComponent(".pli-helper-" + UUID().uuidString)
        do {
            try FileManager.default.createDirectory(
                at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try FileManager.default.copyItem(at: source, to: staging)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: staging.path)
        } catch {
            try? FileManager.default.removeItem(at: staging)
            throw .copy(path: target.path, String(describing: error))
        }
        guard rename(staging.path, target.path) == 0 else {
            let code = errno
            try? FileManager.default.removeItem(at: staging)
            throw .copy(path: target.path, String(cString: strerror(code)))
        }
        return target
    }

    /// The first 8 bytes of the binary's SHA-256, in hex.
    static func buildID(of url: URL) throws(InstallError) -> String {
        let data: Data
        do {
            data = try Data(contentsOf: url, options: .alwaysMapped)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            throw .missing(path: url.path)
        } catch {
            throw .unreadable(path: url.path, String(describing: error))
        }
        return SHA256.hash(data: data).prefix(8).map { String(format: "%02x", $0) }.joined()
    }

    private static func isRegularFile(_ url: URL) -> Bool {
        var info = stat()
        return lstat(url.path, &info) == 0 && info.st_mode & S_IFMT == S_IFREG
    }
}

enum SpawnError: Error, Hashable, Sendable {
    case spec(LaunchSpec.Problem)
    case pipe(Int32)
    case spawn(Int32)
}

/// A helper this app started. Its spec goes in on standard input, readiness is the end of its standard output,
/// and its exit is reaped here so it never lingers as a zombie while the app runs. The spec carries the session's
/// environment, so the helper gets none of its own and no arguments, which any process could read.
final class HelperProcess: @unchecked Sendable {
    // @unchecked: `pid` and `queue` are constants; every var is used only on `queue`.
    enum Event: Hashable, Sendable {
        case ready
        case exited(ProcessExit)
    }

    let pid: pid_t
    private let queue: DispatchQueue
    private let events: @Sendable (Event) -> Void
    private var spec: [UInt8]
    private var written = 0
    private var specSource: (any DispatchSourceWrite)?
    private var readySource: (any DispatchSourceRead)?
    private var exitSource: (any DispatchSourceProcess)?
    private var reaped = false

    private init(pid: pid_t, spec: [UInt8], queue: DispatchQueue, events: @escaping @Sendable (Event) -> Void) {
        self.pid = pid
        self.spec = spec
        self.queue = queue
        self.events = events
    }

    static func spawn(
        executable: String, spec: LaunchSpec, queue: DispatchQueue, events: @escaping @Sendable (Event) -> Void
    ) throws(SpawnError) -> HelperProcess {
        let bytes: [UInt8]
        do {
            bytes = Array(try spec.encoded().utf8)
        } catch {
            throw .spec(error)
        }
        let specPipe = try makePipe()
        let readyPipe: (read: Int32, write: Int32)
        do {
            readyPipe = try makePipe()
        } catch {
            close(specPipe.read)
            close(specPipe.write)
            throw error
        }
        let result = launch(executable, stdin: specPipe.read, stdout: readyPipe.write)
        close(specPipe.read)
        close(readyPipe.write)
        guard case .success(let pid) = result else {
            close(specPipe.write)
            close(readyPipe.read)
            if case .failure(let error) = result { throw error }
            throw .spawn(EINVAL)
        }
        let process = HelperProcess(pid: pid, spec: bytes, queue: queue, events: events)
        queue.async { process.start(specFD: specPipe.write, readyFD: readyPipe.read) }
        return process
    }

    private static func makePipe() throws(SpawnError) -> (read: Int32, write: Int32) {
        var ends: [Int32] = [-1, -1]
        guard pipe(&ends) == 0 else { throw .pipe(errno) }
        for fd in ends {
            _ = fcntl(fd, F_SETFD, FD_CLOEXEC)
        }
        return (ends[0], ends[1])
    }

    private static func launch(_ executable: String, stdin: Int32, stdout: Int32) -> Result<pid_t, SpawnError> {
        var actions: posix_spawn_file_actions_t?
        var attributes: posix_spawnattr_t?
        posix_spawn_file_actions_init(&actions)
        posix_spawnattr_init(&attributes)
        defer {
            posix_spawn_file_actions_destroy(&actions)
            posix_spawnattr_destroy(&attributes)
        }
        posix_spawn_file_actions_adddup2(&actions, stdin, 0)
        posix_spawn_file_actions_adddup2(&actions, stdout, 1)
        posix_spawn_file_actions_addopen(&actions, 2, "/dev/null", O_WRONLY, 0)
        // CLOEXEC_DEFAULT keeps every other descriptor of the app, its sockets included, out of the helper.
        let flags = POSIX_SPAWN_SETSID | POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_SETSIGMASK
        posix_spawnattr_setflags(&attributes, Int16(flags))
        var defaults = sigset_t()
        sigfillset(&defaults)
        posix_spawnattr_setsigdefault(&attributes, &defaults)
        var mask = sigset_t()
        sigemptyset(&mask)
        posix_spawnattr_setsigmask(&attributes, &mask)

        let arguments = [strdup(executable), nil]
        let variables: [UnsafeMutablePointer<CChar>?] = [nil]
        defer { free(arguments[0]) }
        var pid: pid_t = 0
        let result = posix_spawn(&pid, executable, &actions, &attributes, arguments, variables)
        return result == 0 ? .success(pid) : .failure(.spawn(result))
    }

    /// Asks the helper to end its session. The helper ignores SIGHUP, so a session outlives whatever started it,
    /// and closes on SIGTERM. The signal goes from the queue that reaps the helper, so the pid is never reused.
    func terminate() {
        queue.async {
            if !self.reaped { kill(self.pid, SIGTERM) }
        }
    }

    private func start(specFD: Int32, readyFD: Int32) {
        _ = fcntl(specFD, F_SETFL, O_NONBLOCK)
        _ = fcntl(specFD, F_SETNOSIGPIPE, 1)
        _ = fcntl(readyFD, F_SETFL, O_NONBLOCK)

        let exit = DispatchSource.makeProcessSource(identifier: pid, eventMask: .exit, queue: queue)
        exit.setEventHandler { self.reap() }
        exit.resume()
        exitSource = exit

        let ready = DispatchSource.makeReadSource(fileDescriptor: readyFD, queue: queue)
        ready.setEventHandler { self.drainReady(readyFD) }
        ready.setCancelHandler { close(readyFD) }
        ready.resume()
        readySource = ready

        let specWriter = DispatchSource.makeWriteSource(fileDescriptor: specFD, queue: queue)
        specWriter.setEventHandler { self.writeSpec(specFD) }
        specWriter.setCancelHandler { close(specFD) }
        specWriter.resume()
        specSource = specWriter
        reap()
    }

    private func writeSpec(_ fd: Int32) {
        while written < spec.count {
            let count = spec[written...].withUnsafeBytes { write(fd, $0.baseAddress, $0.count) }
            if count > 0 {
                written += count
            } else if count < 0, errno == EINTR {
                continue
            } else if count < 0, errno == EAGAIN {
                return
            } else {
                break
            }
        }
        spec = []
        specSource?.cancel()
        specSource = nil
    }

    private func drainReady(_ fd: Int32) {
        var scratch: UInt8 = 0
        while true {
            let count = read(fd, &scratch, 1)
            if count > 0 { continue }
            if count < 0, errno == EINTR { continue }
            if count < 0, errno == EAGAIN { return }
            readySource?.cancel()
            readySource = nil
            events(.ready)
            return
        }
    }

    private func reap() {
        guard !reaped else { return }
        var status: Int32 = 0
        guard waitpid(pid, &status, WNOHANG) == pid else { return }
        reaped = true
        exitSource?.cancel()
        exitSource = nil
        let signal = status & 0x7F
        events(.exited(signal == 0 ? .code((status >> 8) & 0xFF) : .signal(signal)))
    }
}
