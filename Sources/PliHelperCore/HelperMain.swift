import Darwin
import PliProtocol

/// What `pli-helper` does: read one JSON launch spec from standard input, or answer `--version`.
///
/// The spec never travels as an argument. Any process on the Mac can read another's arguments through `ps`, and
/// the spec names the session's worktree and carries its environment.
public enum HelperMain {
    static let usage = "usage: pli-helper < launch-spec.json, or pli-helper --version"

    public static func run(arguments: [String], environment: [String: String]) -> Int32 {
        if arguments.count == 2, arguments[1] == "--version" {
            print(Helper.build)
            return 0
        }
        guard arguments.count == 1 else {
            return fail(.usage(usage + "; the launch spec goes on standard input, never in an argument"))
        }
        prepareProcess()
        let spec: LaunchSpec
        do {
            spec = try readSpec(from: STDIN_FILENO)
        } catch {
            return fail(error)
        }
        releaseStandardInput()
        var options = HelperOptions(environment: spec.environment ?? environment)
        options.takesStandardStreams = true
        options.closesOnTermination = true
        do {
            let helper = try Helper(spec: spec, options: options)
            // Until the helper's kernel queue watches them, their default action ends a helper that has started
            // nothing. Ignored from here on, they still reach the queue.
            signal(SIGTERM, SIG_IGN)
            signal(SIGINT, SIG_IGN)
            try helper.run()
            return 0
        } catch {
            return fail(error)
        }
    }

    /// Reads `fd` to its end. A terminal is refused unread, so a helper started by hand says what it wants
    /// instead of waiting for a spec typed out.
    static func readSpec(from fd: Int32) throws(HelperError) -> LaunchSpec {
        guard isatty(fd) == 0 else {
            throw .usage(usage + "; standard input is a terminal")
        }
        var bytes: [UInt8] = []
        var buffer = [UInt8](repeating: 0, count: 16 << 10)
        while bytes.count <= LaunchSpec.maxBytes {
            let count = read(fd, &buffer, buffer.count)
            if count > 0 {
                bytes += buffer[0 ..< count]
            } else if count == 0 {
                break
            } else if errno != EINTR {
                throw .systemCall("read(standard input)", errno: errno)
            }
        }
        guard !bytes.isEmpty else { throw .noSpec }
        do {
            return try LaunchSpec(json: bytes)
        } catch {
            throw .invalidSpec(error)
        }
    }

    /// The spec's pipe is spent once read, so the helper keeps /dev/null in its place.
    private static func releaseStandardInput() {
        let null = open("/dev/null", O_RDONLY)
        guard null >= 0 else { return }
        if null != STDIN_FILENO {
            dup2(null, STDIN_FILENO)
            close(null)
        }
    }

    /// A session outlives the app and the terminal that started it, so hangups and broken pipes are ignored, and a
    /// helper started from a shell leaves that shell's session. SIGCHLD goes back to its default, because a parent
    /// that ignored it would have the kernel reap the child before the helper reads its status. SIGTERM and SIGINT
    /// take their default and are unblocked, whatever the parent left, so either ends a helper that is not yet
    /// watching for them.
    static func prepareProcess() {
        for fd in STDIN_FILENO ... STDERR_FILENO where fcntl(fd, F_GETFD) < 0 {
            let null = open("/dev/null", O_RDWR)
            if null >= 0, null != fd {
                dup2(null, fd)
                close(null)
            }
        }
        signal(SIGHUP, SIG_IGN)
        signal(SIGPIPE, SIG_IGN)
        signal(SIGCHLD, SIG_DFL)
        signal(SIGTERM, SIG_DFL)
        signal(SIGINT, SIG_DFL)
        var ending: sigset_t = 1 << UInt32(SIGTERM - 1) | 1 << UInt32(SIGINT - 1)
        sigprocmask(SIG_UNBLOCK, &ending, nil)
        _ = setsid()
    }

    private static func fail(_ error: HelperError) -> Int32 {
        var line = "pli-helper: \(error)\n"
        line.withUTF8 { _ = writeAll(STDERR_FILENO, UnsafeRawBufferPointer($0)) }
        return error.exitCode
    }
}
