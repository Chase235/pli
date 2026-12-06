import Darwin
import Dispatch

public struct Command: Sendable, Hashable {
    /// An absolute path. Nothing is looked up on PATH.
    public var executable: String
    public var arguments: [String]
    /// The child's whole environment; nothing is inherited.
    public var environment: [String: String]
    public var workingDirectory: String?
    public var timeout: Duration
    /// Output past this many bytes ends the run with `outputTooLarge`.
    public var outputLimit: Int
    /// Error output past this many bytes is dropped.
    public var errorLimit: Int
    /// Time between SIGTERM and SIGKILL when a run is stopped.
    public var killGrace: Duration

    public init(
        _ executable: String, _ arguments: [String] = [], environment: [String: String] = [:],
        workingDirectory: String? = nil, timeout: Duration = .seconds(10), outputLimit: Int = 16 << 20,
        errorLimit: Int = 64 << 10, killGrace: Duration = .seconds(1)
    ) {
        self.executable = executable
        self.arguments = arguments
        self.environment = environment
        self.workingDirectory = workingDirectory
        self.timeout = timeout
        self.outputLimit = outputLimit
        self.errorLimit = errorLimit
        self.killGrace = killGrace
    }
}

public enum ExitStatus: Hashable, Sendable {
    case exited(Int32)
    case signaled(Int32)

    public var isSuccess: Bool { self == .exited(0) }
}

public struct RunResult: Hashable, Sendable {
    public var status: ExitStatus
    public var output: [UInt8]
    public var errorOutput: [UInt8]

    public init(status: ExitStatus, output: [UInt8], errorOutput: [UInt8]) {
        self.status = status
        self.output = output
        self.errorOutput = errorOutput
    }

    public var errorText: String { trimmedText(errorOutput) }
}

public enum RunError: Error, Hashable, Sendable {
    case invalidCommand(String)
    case spawnFailed(executable: String, errno: Int32)
    case systemCallFailed(call: String, errno: Int32)
    case timedOut(Duration)
    case cancelled
    case outputTooLarge(limit: Int)
    /// Something else in this process reaped the child first.
    case statusUnavailable
    /// SIGCHLD is ignored or set to SA_NOCLDWAIT here, so the kernel would discard the child's status. Nothing ran.
    case reapingDisabled
}

/// Runs one child process per call through posix_spawn and pipes. No thread blocks:
/// dispatch sources on a private serial queue read the pipes and reap the child. Before macOS 27
/// a pipe gets close-on-exec just after it opens, so any other spawn in the app should pass
/// POSIX_SPAWN_CLOEXEC_DEFAULT, or a child it starts then can hold a run's pipe open for life.
/// Each run reaps its own child by pid, so the app must leave SIGCHLD at its default and reap
/// only children it spawned itself. A child reaped elsewhere ends its run with statusUnavailable.
public struct Runner: Sendable {
    private let qos: DispatchQoS.QoSClass
    private let gate: Gate?

    /// `maxConcurrent` bounds the children this runner and its copies run at once.
    /// Runs past the bound wait in order, and a cancelled waiter leaves the line.
    public init(qos: DispatchQoS.QoSClass = .utility, maxConcurrent: Int? = nil) {
        self.qos = qos
        gate = maxConcurrent.map { Gate(limit: max(1, $0)) }
    }

    public func run(_ command: Command) async throws(RunError) -> RunResult {
        try await run(command, streamingOutput: nil)
    }

    /// With a visitor, standard output goes to it a piece at a time, in order, on the runner's own queue, and is
    /// not kept, so `outputLimit` does not apply and the result carries no output.
    func run(_ command: Command, streamingOutput visit: (@Sendable (UnsafeRawBufferPointer) -> Void)?) async throws(RunError) -> RunResult {
        try Self.validate(command)
        guard let gate else { return try await launch(command, visit) }
        guard await gate.enter() else { throw .cancelled }
        let outcome: Result<RunResult, RunError>
        do {
            outcome = .success(try await launch(command, visit))
        } catch {
            outcome = .failure(error)
        }
        await gate.leave()
        return try outcome.get()
    }

    private func launch(_ command: Command, _ visit: (@Sendable (UnsafeRawBufferPointer) -> Void)?) async throws(RunError) -> RunResult {
        if Task.isCancelled { throw .cancelled }
        if Self.childStatusIsDiscarded() { throw .reapingDisabled }
        let queue = DispatchQueue(label: "pli.git.process", qos: DispatchQoS(qosClass: qos, relativePriority: 0))
        let child = ChildProcess(command, queue: queue, visit: visit)
        let outcome = await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in child.start(continuation) }
        } onCancel: {
            child.cancel()
        }
        return try outcome.get()
    }

    private static func childStatusIsDiscarded() -> Bool {
        var action = sigaction()
        guard sigaction(SIGCHLD, nil, &action) == 0 else { return false }
        let ignored = unsafeBitCast(action.__sigaction_u.__sa_handler, to: Int.self) == unsafeBitCast(SIG_IGN, to: Int.self)
        return ignored || action.sa_flags & SA_NOCLDWAIT != 0
    }

    static func validate(_ command: Command) throws(RunError) {
        func clean(_ text: String) -> Bool { !text.utf8.contains(0) }
        guard command.executable.hasPrefix("/"), clean(command.executable) else {
            throw .invalidCommand("the executable must be an absolute path")
        }
        guard command.arguments.allSatisfy(clean) else { throw .invalidCommand("an argument contains NUL") }
        for (key, value) in command.environment {
            guard !key.isEmpty, !key.utf8.contains(UInt8(ascii: "=")), clean(key), clean(value) else {
                throw .invalidCommand("invalid environment entry")
            }
        }
        if let directory = command.workingDirectory {
            guard directory.hasPrefix("/"), clean(directory) else {
                throw .invalidCommand("the working directory must be an absolute path")
            }
        }
        guard command.timeout > .zero, command.killGrace >= .zero, command.outputLimit >= 0, command.errorLimit >= 0 else {
            throw .invalidCommand("limits must not be negative")
        }
    }
}

private actor Gate {
    private let limit: Int
    private var running = 0
    private var waiting: [(id: UInt64, continuation: CheckedContinuation<Bool, Never>)] = []
    private var nextID: UInt64 = 0

    init(limit: Int) {
        self.limit = limit
    }

    /// False when the task was cancelled while it waited.
    func enter() async -> Bool {
        if running < limit {
            running += 1
            return true
        }
        let id = nextID
        nextID &+= 1
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                if Task.isCancelled { return continuation.resume(returning: false) }
                waiting.append((id, continuation))
            }
        } onCancel: {
            Task { await self.cancel(id) }
        }
    }

    /// A waiter takes the slot over, so the count only falls when nobody waits.
    func leave() {
        if waiting.isEmpty {
            running -= 1
        } else {
            waiting.removeFirst().continuation.resume(returning: true)
        }
    }

    private func cancel(_ id: UInt64) {
        guard let index = waiting.firstIndex(where: { $0.id == id }) else { return }
        waiting.remove(at: index).continuation.resume(returning: false)
    }
}

func trimmedText(_ bytes: [UInt8]) -> String {
    let isSpace: (UInt8) -> Bool = { $0 == 0x20 || ($0 >= 0x09 && $0 <= 0x0D) }
    guard let first = bytes.firstIndex(where: { !isSpace($0) }), let last = bytes.lastIndex(where: { !isSpace($0) }) else {
        return ""
    }
    return String(decoding: bytes[first...last], as: UTF8.self)
}

extension Duration {
    var dispatchInterval: DispatchTimeInterval {
        let (seconds, attoseconds) = components
        let (whole, overflow) = seconds.multipliedReportingOverflow(by: 1_000_000_000)
        let (total, carry) = whole.addingReportingOverflow(attoseconds / 1_000_000_000)
        guard !overflow, !carry, total >= 0 else { return seconds < 0 ? .nanoseconds(0) : .never }
        return .nanoseconds(Int(total))
    }
}

/// @unchecked Sendable: every stored property is read and written only on `queue`.
private final class ChildProcess: @unchecked Sendable {
    private final class Stream {
        let fd: Int32
        let limit: Int
        let isOutput: Bool
        var data: [UInt8] = []
        var source: DispatchSourceRead?
        var closed = false
        var overflowed = false

        init(fd: Int32, limit: Int, isOutput: Bool) {
            self.fd = fd
            self.limit = limit
            self.isOutput = isOutput
        }
    }

    private let command: Command
    private let queue: DispatchQueue
    private let visit: (@Sendable (UnsafeRawBufferPointer) -> Void)?
    private var continuation: CheckedContinuation<Result<RunResult, RunError>, Never>?
    private var cancelRequested = false
    private var pid: pid_t = 0
    private var streams: [Stream] = []
    private var exitSource: DispatchSourceProcess?
    private var deadline: DispatchSourceTimer?
    private var escalation: DispatchSourceTimer?
    private var exited = false
    private var status: ExitStatus?
    private var failure: RunError?
    private var finished = false
    private var scratch: UnsafeMutableRawBufferPointer?

    init(_ command: Command, queue: DispatchQueue, visit: (@Sendable (UnsafeRawBufferPointer) -> Void)?) {
        self.command = command
        self.queue = queue
        self.visit = visit
    }

    func start(_ continuation: CheckedContinuation<Result<RunResult, RunError>, Never>) {
        queue.async { self.launch(continuation) }
    }

    func cancel() {
        queue.async {
            self.cancelRequested = true
            if self.pid > 0 { self.stop(.cancelled) }
        }
    }

    private func launch(_ continuation: CheckedContinuation<Result<RunResult, RunError>, Never>) {
        self.continuation = continuation
        if cancelRequested { return complete(.failure(.cancelled)) }

        var output: [Int32] = [-1, -1]
        var errors: [Int32] = [-1, -1]
        guard Self.makePipe(&output) == 0 else { return complete(.failure(.systemCallFailed(call: "pipe", errno: errno))) }
        guard Self.makePipe(&errors) == 0 else {
            let code = errno
            close(output[0])
            close(output[1])
            return complete(.failure(.systemCallFailed(call: "pipe", errno: code)))
        }

        let spawned = spawn(output: output[1], errors: errors[1])
        close(output[1])
        close(errors[1])
        switch spawned {
        case .failure(let error):
            close(output[0])
            close(errors[0])
            return complete(.failure(error))
        case .success(let child):
            pid = child
        }

        scratch = UnsafeMutableRawBufferPointer.allocate(byteCount: 64 << 10, alignment: 16)
        streams = [
            Stream(fd: output[0], limit: command.outputLimit, isOutput: true),
            Stream(fd: errors[0], limit: command.errorLimit, isOutput: false),
        ]
        for stream in streams {
            _ = fcntl(stream.fd, F_SETFL, fcntl(stream.fd, F_GETFL) | O_NONBLOCK)
            let source = DispatchSource.makeReadSource(fileDescriptor: stream.fd, queue: queue)
            source.setEventHandler { [self] in
                if drain(stream) { stream.source?.cancel() }
            }
            source.setCancelHandler { [self] in
                close(stream.fd)
                stream.closed = true
                finishIfDone()
            }
            stream.source = source
            source.resume()
        }

        let exitSource = DispatchSource.makeProcessSource(identifier: pid, eventMask: .exit, queue: queue)
        // NOTE_EXIT can arrive just before the child is reapable, so a WNOHANG wait
        // here could miss it for good. The kernel's exit path bounds this wait.
        exitSource.setEventHandler { [self] in reap(blocking: true) }
        self.exitSource = exitSource
        exitSource.resume()

        let deadline = DispatchSource.makeTimerSource(queue: queue)
        deadline.schedule(deadline: .now() + command.timeout.dispatchInterval, repeating: .never, leeway: .milliseconds(10))
        deadline.setEventHandler { [self] in stop(.timedOut(command.timeout)) }
        self.deadline = deadline
        deadline.resume()
    }

    /// Before macOS 27 there is no pipe2, and a spawn on another thread between the two calls takes both ends.
    private static func makePipe(_ ends: inout [Int32]) -> Int32 {
        if #available(macOS 27, *) { return pipe2(&ends, O_CLOEXEC) }
        guard pipe(&ends) == 0 else { return -1 }
        for fd in ends { _ = fcntl(fd, F_SETFD, FD_CLOEXEC) }
        return 0
    }

    private func spawn(output: Int32, errors: Int32) -> Result<pid_t, RunError> {
        var actions: posix_spawn_file_actions_t?
        var attributes: posix_spawnattr_t?
        guard posix_spawn_file_actions_init(&actions) == 0 else {
            return .failure(.systemCallFailed(call: "posix_spawn_file_actions_init", errno: errno))
        }
        defer { posix_spawn_file_actions_destroy(&actions) }
        guard posix_spawnattr_init(&attributes) == 0 else {
            return .failure(.systemCallFailed(call: "posix_spawnattr_init", errno: errno))
        }
        defer { posix_spawnattr_destroy(&attributes) }

        var code = posix_spawn_file_actions_addopen(&actions, 0, "/dev/null", O_RDONLY, 0)
        if code == 0 { code = posix_spawn_file_actions_adddup2(&actions, output, 1) }
        if code == 0 { code = posix_spawn_file_actions_adddup2(&actions, errors, 2) }
        if code == 0, let directory = command.workingDirectory {
            if #available(macOS 26, *) {
                code = posix_spawn_file_actions_addchdir(&actions, directory)
            } else {
                code = posix_spawn_file_actions_addchdir_np(&actions, directory)
            }
        }

        var defaults = sigset_t()
        var mask = sigset_t()
        sigemptyset(&defaults)
        sigemptyset(&mask)
        for number in 1..<NSIG where number != SIGKILL && number != SIGSTOP { sigaddset(&defaults, number) }
        let flags = POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_SETSIGMASK
        if code == 0 { code = posix_spawnattr_setflags(&attributes, Int16(flags)) }
        if code == 0 { code = posix_spawnattr_setpgroup(&attributes, 0) }
        if code == 0 { code = posix_spawnattr_setsigdefault(&attributes, &defaults) }
        if code == 0 { code = posix_spawnattr_setsigmask(&attributes, &mask) }
        guard code == 0 else { return .failure(.systemCallFailed(call: "posix_spawn setup", errno: code)) }

        var argv: [UnsafeMutablePointer<CChar>?] = ([command.executable] + command.arguments).map { strdup($0) }
        var envp: [UnsafeMutablePointer<CChar>?] = command.environment.map { strdup("\($0.key)=\($0.value)") }
        defer {
            argv.forEach { free($0) }
            envp.forEach { free($0) }
        }
        guard !argv.contains(nil), !envp.contains(nil) else { return .failure(.systemCallFailed(call: "strdup", errno: ENOMEM)) }
        argv.append(nil)
        envp.append(nil)

        var child: pid_t = 0
        code = posix_spawn(&child, command.executable, &actions, &attributes, argv, envp)
        guard code == 0 else { return .failure(.spawnFailed(executable: command.executable, errno: code)) }
        return .success(child)
    }

    /// Reads until the pipe is empty. Returns true at end of file or on a read error.
    private func drain(_ stream: Stream) -> Bool {
        guard let scratch, let base = scratch.baseAddress else { return true }
        while true {
            let count = read(stream.fd, base, scratch.count)
            if count > 0, stream.isOutput, let visit {
                visit(UnsafeRawBufferPointer(start: base, count: count))
                continue
            }
            if count > 0 {
                let room = stream.limit - stream.data.count
                if stream.isOutput && (stream.overflowed || count > room) {
                    stream.overflowed = true
                    stop(.outputTooLarge(limit: command.outputLimit))
                } else if room > 0 {
                    stream.data.append(contentsOf: UnsafeRawBufferPointer(start: base, count: min(count, room)))
                }
                continue
            }
            if count == 0 { return true }
            switch errno {
            case EINTR: continue
            case EAGAIN: return false
            default: return true
            }
        }
    }

    private func reap(blocking: Bool = false) {
        guard !exited, pid > 0 else { return }
        var raw: Int32 = 0
        var result: pid_t
        repeat { result = waitpid(pid, &raw, blocking ? 0 : WNOHANG) } while result == -1 && errno == EINTR
        if result == 0 { return }
        exited = true
        if result == pid {
            let low = raw & 0x7F
            status = low == 0 ? .exited((raw >> 8) & 0xFF) : .signaled(low)
        }
        exitSource?.cancel()
        for stream in streams where !stream.closed {
            _ = drain(stream)
            stream.source?.cancel()
        }
        finishIfDone()
    }

    /// A cancel or timeout that lands after the child exited must not turn its finished work,
    /// such as a removal, into a failure. Only output past the limit still counts then.
    private func stop(_ reason: RunError) {
        if exited {
            if case .outputTooLarge = reason, failure == nil { failure = reason }
            return
        }
        if failure == nil { failure = reason }
        guard pid > 0, escalation == nil else { return }
        signalGroup(SIGTERM)
        let escalation = DispatchSource.makeTimerSource(queue: queue)
        escalation.schedule(deadline: .now() + command.killGrace.dispatchInterval, repeating: .never, leeway: .milliseconds(10))
        escalation.setEventHandler { [self] in
            signalGroup(SIGKILL)
            reap()
        }
        self.escalation = escalation
        escalation.resume()
    }

    private func signalGroup(_ signal: Int32) {
        guard !exited else { return }
        if kill(-pid, signal) != 0 { _ = kill(pid, signal) }
    }

    private func finishIfDone() {
        guard !finished, exited, streams.allSatisfy(\.closed) else { return }
        finished = true
        deadline?.cancel()
        escalation?.cancel()
        deadline = nil
        escalation = nil
        exitSource = nil
        scratch?.deallocate()
        scratch = nil
        let outcome: Result<RunResult, RunError>
        if let failure {
            outcome = .failure(failure)
        } else if let status {
            outcome = .success(RunResult(status: status, output: streams[0].data, errorOutput: streams[1].data))
        } else {
            outcome = .failure(.statusUnavailable)
        }
        for stream in streams { stream.source = nil }
        complete(outcome)
    }

    private func complete(_ outcome: Result<RunResult, RunError>) {
        continuation?.resume(returning: outcome)
        continuation = nil
    }
}
