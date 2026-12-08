import Darwin
import os
import PliClient
import PliProtocol
import PliState
import PliTerminal

public struct HelperOptions: Sendable {
    /// The environment the session starts from: the spec's, or the helper's own. The child's is built from it.
    public var environment: [String: String]
    public var runtime: RuntimeDirectory
    /// Standard output and standard error become the log once the socket listens and the info file is written,
    /// which closes the original standard output: a parent reading it sees the end of file when the helper is
    /// ready. The executable sets this. A helper inside another process must not.
    public var takesStandardStreams = false
    /// SIGTERM and SIGINT close the session. The queue watches both from the start, and the executable sets this and
    /// then ignores them, so the queue sees them instead of the default action.
    public var closesOnTermination = false
    public var logLimitBytes = 512 << 10
    public var ringBytes = 256 << 10
    /// A client further behind than this, in queued bytes other than a snapshot, gets Resync and a fresh snapshot.
    public var clientQueueLimit = 4 << 20
    public var inputQueueLimit = 1 << 20
    /// How many inputs one client may have waiting for the PTY. An input without bytes counts, so a stream of empty
    /// inputs cannot grow the queue without bound.
    public var maxQueuedInputs = 1024
    public var maxClients = 32
    public var foregroundInterval: Duration = .milliseconds(250)
    /// bash's readline reads the window size and writes it back each time it starts a line (`rltty.c`,
    /// `set_winsize`), so a resize that lands between the two is undone. For this long after a resize, output puts
    /// the helper's size back.
    public var resizeHold: Duration = .milliseconds(250)
    /// History compresses once, this long after output stops (SPEC 16.3).
    public var compressionDelay: Duration = .seconds(2)
    /// How long a closing session's child has after SIGHUP, and again after SIGKILL.
    public var closeGrace: Duration = .seconds(2)

    public init(environment: [String: String], runtime: RuntimeDirectory? = nil) {
        self.environment = environment
        self.runtime = runtime ?? RuntimeDirectory.default(environment: environment)
    }
}

/// Stops a running helper from another thread, the way a Close from a client does.
public final class HelperStopper: Sendable {
    private let queue: OSAllocatedUnfairLock<Int32>

    init(queue fd: Int32) {
        queue = OSAllocatedUnfairLock(initialState: fd)
    }

    public func stop() {
        queue.withLock { fd in
            guard fd >= 0 else { return }
            var event = kevent(
                ident: KernelQueue.stopIdent, filter: Int16(EVFILT_USER), flags: 0, fflags: UInt32(NOTE_TRIGGER), data: 0,
                udata: nil)
            _ = kevent(fd, &event, 1, nil, 0, nil)
        }
    }

    func invalidate() {
        queue.withLock { $0 = -1 }
    }
}

/// One session: a PTY and its child, the authoritative terminal, and a Unix socket for clients.
///
/// ``run()`` starts the session and then sleeps in one kqueue on the PTY, the socket, its clients and the child's
/// exit. It sets no timers. Only two waits have a timeout: the grace a closing child gets before SIGKILL, and the
/// one history compression that falls due after output stops, which exists only while compression is pending. The
/// helper is confined to the thread that runs it.
public final class Helper {
    static let build = "pli-helper " + Release.version

    public let spec: LaunchSpec
    public let stopper: HelperStopper
    let options: HelperOptions
    let files: RuntimeFiles
    let queue: KernelQueue
    let terminal: Terminal
    let keys: KeyEncoder
    let mice: MouseEncoder

    var clock = EventClock()
    var reducer = AgentReducer(since: .now())
    var ring: OutputRing
    var input = InputQueue()
    var log: HelperLog?
    var listener: Int32 = -1
    var master: Int32 = -1
    var childPID: pid_t = 0
    var childAlive = false
    var exitStatus: ProcessExit?
    var clients: [Int32: Client] = [:]
    var nextClientID: UInt64 = 1
    var dirtyClients: [Client] = []
    var sizeOwner: UInt64?
    var size: TerminalSize
    var lastResizeOffset: UInt64 = 0
    var colors = HelperColors(.graphite)
    var title = ""
    var workingDirectory: String?
    var progress: PliProtocol.ProgressReport?
    var foreground: Foreground?
    var probe: ForegroundProbe?
    var watchedPID: pid_t?
    var lastProbe: UInt64 = 0
    var probeOwed = false
    var lastInputAcked: UInt64 = 0
    var resizeHeldUntil: UInt64 = 0
    var compressAt: UInt64?
    var compressedActivity: UInt64?
    var ptyWriteEnabled = false
    var dropsReplies = false
    var closing = false
    var closeDeadline: UInt64?
    var escalated = false
    var finished = false
    private var started = false
    private var reserve: Int32 = -1
    let scratch: UnsafeMutableRawBufferPointer

    public init(spec: LaunchSpec, options: HelperOptions) throws(HelperError) {
        do {
            try spec.validate()
        } catch {
            throw .invalidSpec(error)
        }
        self.spec = spec
        self.options = options
        files = try RuntimeFiles(runtime: options.runtime, session: spec.session)
        queue = try KernelQueue()
        queue.watchStop()
        if options.closesOnTermination {
            queue.watchSignal(SIGTERM)
            queue.watchSignal(SIGINT)
        }
        try queue.submit()
        stopper = HelperStopper(queue: queue.fd)
        // The cell size goes in before the child starts, because a size query answers nothing until it does.
        let initial = Self.initialSize(spec.size)
        do {
            terminal = try Terminal(
                columns: Int(initial.columns), rows: Int(initial.rows), scrollbackLimitBytes: spec.scrollbackBytes)
            try HelperColors(.graphite).apply(to: terminal)
            try terminal.resize(
                columns: Int(initial.columns), rows: Int(initial.rows), cellWidthPixels: Int(initial.cellWidth),
                cellHeightPixels: Int(initial.cellHeight))
            try terminal.setVersionReport("pli " + Release.version)
            keys = try KeyEncoder()
            mice = try MouseEncoder()
        } catch {
            throw .terminal(error)
        }
        ring = OutputRing(capacity: options.ringBytes)
        size = spec.size
        scratch = .allocate(byteCount: 64 << 10, alignment: 16)
        installHandlers()
    }

    /// A client that cannot tell its cell size gets 8 by 16 pixels, so size queries never answer zeros.
    static func initialSize(_ size: TerminalSize) -> TerminalSize {
        guard size.cellWidth == 0 || size.cellHeight == 0 else { return size }
        return TerminalSize(columns: size.columns, rows: size.rows, cellWidth: 8, cellHeight: 16) ?? size
    }

    deinit {
        stopper.invalidate()
        scratch.deallocate()
        if reserve >= 0 { close(reserve) }
    }

    /// Starts the session and serves it until it closes. Throws only when the session cannot start.
    public func run() throws(HelperError) {
        guard !started else { throw .usage("a helper runs once") }
        started = true
        let exitedAtOnce = try start()
        if exitedAtOnce {
            childExited(kernelStatus: 0)
        }
        while !finished {
            cycle()
        }
    }

    /// Returns true when the child exited before its exit could be watched.
    private func start() throws(HelperError) -> Bool {
        try RuntimeFiles.prepareDirectory(files.directory)
        let log = try HelperLog(path: files.log, limit: options.logLimitBytes)
        self.log = log
        do {
            try files.clearStaleSocket()
            listener = try files.listen()
        } catch {
            log.write("cannot listen: \(error)")
            throw error
        }
        let shell = ShellResolver.resolve(environment: options.environment)
        let request = PTYRequest(
            executable: shell, arguments: LoginCommand.arguments(for: spec, shell: shell),
            environment: ChildEnvironment.build(
                from: options.environment, session: spec.session, socket: files.socket, shell: shell, held: spec.held),
            directory: spec.worktree, size: Self.initialSize(spec.size))
        do {
            let child = try PTY.spawn(request)
            master = child.master
            childPID = child.pid
            childAlive = true
        } catch {
            log.write("cannot start the session: \(error)")
            stopListening()
            unlink(files.socket)
            throw .spawn(error)
        }
        // A child that exits before this call cannot be watched any more, so the watch is set at once.
        let watched = queue.watchProcessNow(childPID, notes: UInt32(NOTE_EXIT) | UInt32(NOTE_EXITSTATUS) | UInt32(NOTE_EXEC))
        probe = ForegroundProbe(master: master, shell: childPID)
        let info = HelperInfo(
            pid: getpid(), version: Wire.major, build: Self.build, session: spec.session, kind: spec.sessionKind,
            worktree: spec.worktree, started: .now())
        do {
            try files.writeInfo(info)
        } catch {
            log.write("cannot write the info file: \(error)")
            hangUp(SIGKILL)
            closePTY()
            var status: Int32 = 0
            while waitpid(childPID, &status, 0) < 0, errno == EINTR {}
            childAlive = false
            stopListening()
            unlink(files.socket)
            throw error
        }
        reserve = open("/dev/null", O_RDONLY | O_CLOEXEC)
        queue.watchRead(listener)
        queue.watchRead(master)
        // A watch the kernel refuses fails the start here, before the helper reports itself ready.
        do {
            try queue.submit()
        } catch {
            log.write("cannot watch the session: \(error)")
            hangUp(SIGKILL)
            closePTY()
            var status: Int32 = 0
            while waitpid(childPID, &status, 0) < 0, errno == EINTR {}
            childAlive = false
            stopListening()
            files.removeAll()
            throw error
        }
        log.write("started session \(spec.session) as pid \(childPID) with \(shell) in \(spec.worktree)")
        if options.takesStandardStreams {
            log.takeStandardStreams()
        }
        return watched == ESRCH
    }

    private func cycle() {
        let now = Self.now()
        // A closing helper never compresses, so a compression still due must not cut its wait short.
        let due = closing ? closeDeadline : compressAt
        let timeout = due.map { $0 > now ? $0 - now : 0 }
        let events: ArraySlice<kevent>
        do {
            events = try queue.wait(timeout: timeout)
        } catch {
            log?.write("the kernel queue failed: \(error)")
            beginClose("the kernel queue failed")
            abandonChild()
            return
        }
        let woke = Self.now()
        for event in events {
            handle(event, now: woke)
            if finished { return }
        }
        if probeOwed, woke &- lastProbe >= Self.nanoseconds(options.foregroundInterval) {
            probeForeground(now: woke)
        }
        flushPTY()
        flushClients()
        removeDeadClients()
        if closing, !finished {
            checkCloseDeadline(now: Self.now())
        } else if let due = compressAt, Self.now() >= due {
            compressHistory()
        }
    }

    private func handle(_ event: kevent, now: UInt64) {
        let ident = Int32(truncatingIfNeeded: event.ident)
        if event.flags & UInt16(EV_ERROR) != 0 {
            // A program in front that exits before its watch is set leaves ESRCH, and the probe runs at once,
            // since no later exit will wake the loop for it.
            if Int32(event.filter) == EVFILT_PROC, pid_t(ident) == watchedPID {
                watchedPID = nil
                probeForeground(now: now)
            }
            return
        }
        switch Int32(event.filter) {
        case EVFILT_READ:
            if ident == listener {
                acceptClients()
            } else if ident == master {
                readPTY(now: now)
            } else if let client = clients[ident], !client.isDead {
                readClient(client)
            }
        case EVFILT_WRITE:
            if ident != master, let client = clients[ident] {
                markDirty(client)
            }
        case EVFILT_PROC:
            if pid_t(ident) == childPID, childAlive {
                // SPEC 6.2's `-c` shell replaces itself with the login shell once Claude exits. Claude's last
                // reports are read first, so none lands after the exit.
                if event.fflags & UInt32(NOTE_EXEC) != 0 {
                    drainPTY()
                    probeForeground(now: now)
                    apply(.programExit)
                }
                if event.fflags & UInt32(NOTE_EXIT) != 0 {
                    childExited(kernelStatus: Int32(truncatingIfNeeded: event.data))
                }
            } else if pid_t(ident) == watchedPID {
                watchedPID = nil
                probeForeground(now: now)
            }
        case EVFILT_SIGNAL:
            beginClose("signal \(ident)")
        case EVFILT_USER:
            beginClose("asked to stop")
        default:
            break
        }
    }

    func beginClose(_ reason: String) {
        guard !closing else { return }
        closing = true
        log?.write("closing: \(reason)")
        stopListening()
        guard childAlive else {
            finish()
            return
        }
        hangUp(SIGHUP)
        // Closing the master hangs the terminal up as well, for a child that ignores the signal but reads its tty.
        closePTY()
        closeDeadline = Self.now() &+ Self.nanoseconds(options.closeGrace)
    }

    private func checkCloseDeadline(now: UInt64) {
        guard let deadline = closeDeadline, now >= deadline else { return }
        if !escalated {
            escalated = true
            log?.write("the child outlived SIGHUP, sending SIGKILL")
            hangUp(SIGKILL)
            closeDeadline = now &+ Self.nanoseconds(options.closeGrace)
        } else {
            log?.write("the child outlived SIGKILL, leaving it")
            abandonChild()
        }
    }

    private func abandonChild() {
        childAlive = false
        finish()
    }

    /// Sends `signal` to the child's process group, and to the terminal's foreground group when that is another.
    func hangUp(_ signal: Int32) {
        guard childAlive else { return }
        let group = master >= 0 ? tcgetpgrp(master) : -1
        if kill(-childPID, signal) != 0 {
            kill(childPID, signal)
        }
        if group > 0, group != childPID {
            kill(-group, signal)
        }
    }

    /// Every client is marked dead before its descriptor closes, so a frame still being read cannot reach a
    /// descriptor number that something else may reuse. The files go first: a client that sees the end may start
    /// the session's next helper at once.
    func finish() {
        guard !finished else { return }
        finished = true
        stopListening()
        files.removeAll()
        for client in clients.values where !client.isDead {
            _ = client.flush()
        }
        for client in clients.values {
            client.isDead = true
            close(client.fd)
        }
        clients = [:]
        dirtyClients = []
        closePTY()
        log = nil
        stopper.invalidate()
    }

    private func stopListening() {
        guard listener >= 0 else { return }
        queue.forget(listener)
        close(listener)
        listener = -1
    }

    func closePTY() {
        guard master >= 0 else { return }
        queue.forget(master)
        close(master)
        master = -1
        probe = nil
        clearInput()
        ptyWriteEnabled = false
    }

    /// Input that can no longer reach the PTY is refused, so a client that paces its input by the acknowledgements
    /// never waits for one that cannot come.
    func clearInput() {
        input.removeAll { pending in
            guard let client = client(withID: pending.client) else { return }
            client.send(.refused(Refused(type: pending.type, sequence: pending.frame, reason: .exited)))
            markDirty(client)
        }
        for client in clients.values {
            client.queuedInputs = 0
        }
    }

    private func acceptClients() {
        for _ in 0 ..< 16 {
            let fd = accept(listener, nil, nil)
            if fd < 0 {
                switch errno {
                case EINTR, ECONNABORTED:
                    continue
                case EMFILE, ENFILE:
                    shedConnection()
                    return
                default:
                    return
                }
            }
            guard Peer.isSameUser(fd) else {
                log?.write("refused a client of another user")
                close(fd)
                continue
            }
            guard !closing, clients.count < options.maxClients, (try? UnixSocket.configure(fd, nonblocking: true)) != nil else {
                close(fd)
                continue
            }
            let client = Client(id: nextClientID, fd: fd)
            nextClientID &+= 1
            clients[fd] = client
            client.send(.hello(Hello(build: Self.build, capabilities: ["resume"])))
            queue.watchRead(fd)
            markDirty(client)
        }
    }

    /// Out of descriptors, a pending connection would keep the socket readable and the loop awake. The reserve
    /// descriptor makes room to accept and drop it.
    private func shedConnection() {
        log?.write("out of descriptors, dropping a connection")
        guard reserve >= 0 else { return }
        close(reserve)
        let fd = accept(listener, nil, nil)
        if fd >= 0 { close(fd) }
        reserve = open("/dev/null", O_RDONLY | O_CLOEXEC)
    }

    func markDirty(_ client: Client) {
        guard !client.isDirty, !client.isDead else { return }
        client.isDirty = true
        dirtyClients.append(client)
    }

    private func flushClients() {
        for client in dirtyClients {
            client.isDirty = false
            guard !client.isDead else { continue }
            switch client.flush() {
            case .drained:
                if client.writeEnabled {
                    client.writeEnabled = false
                    queue.setWrite(client.fd, enabled: false)
                }
            case .blocked:
                if !client.writeEnabled {
                    client.writeEnabled = true
                    queue.setWrite(client.fd, enabled: true)
                }
            case .failed:
                drop(client)
            }
        }
        dirtyClients.removeAll(keepingCapacity: true)
    }

    /// The client closes at the end of the batch, so no later event in the batch meets a reused descriptor.
    func drop(_ client: Client, _ reason: String? = nil) {
        guard !client.isDead else { return }
        client.isDead = true
        if let reason { log?.write("dropped client \(client.id): \(reason)") }
        if sizeOwner == client.id {
            sizeOwner = clients.values.filter { !$0.isDead && $0.role == .interactive }.min { $0.id < $1.id }?.id
        }
    }

    private func removeDeadClients() {
        for (fd, client) in clients where client.isDead {
            queue.forget(fd)
            close(fd)
            clients[fd] = nil
        }
    }

    func client(withID id: UInt64) -> Client? {
        clients.values.first { $0.id == id && !$0.isDead }
    }

    static func now() -> UInt64 {
        clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
    }

    static func nanoseconds(_ duration: Duration) -> UInt64 {
        let (seconds, attoseconds) = duration.components
        guard seconds >= 0 else { return 0 }
        return UInt64(seconds) &* 1_000_000_000 &+ UInt64(attoseconds / 1_000_000_000)
    }
}
