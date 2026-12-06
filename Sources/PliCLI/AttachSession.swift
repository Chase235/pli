import Darwin
import PliClient
import PliProtocol

/// `pli attach`: relays a session to this terminal until Ctrl-\, the end of input, a signal, or the session's end.
/// The local terminal is in raw mode for the whole relay and is restored on every way out.
final class AttachSession {
    enum Outcome: Equatable {
        case detached
        case ended
        case failed(String)
    }

    /// Input read before Ctrl-\ has this long to reach the session.
    static let detachGrace: UInt64 = 1_000_000_000

    private let connection: HelperConnection
    private let write: Bool
    private let queue: Int32
    private let buffer: UnsafeMutableRawBufferPointer
    private var input = PacedInput()
    private var filter = RelayFilter()
    /// kqueue reports a regular file only while it is short of its end, so a file is read without waiting.
    private var readsInputDirectly: Bool
    private var watchingInput = false
    private var watchingWrites = false
    private var inputEnded = false
    private var detachBy: UInt64?

    static func run(id: String, write: Bool, runtime: RuntimeDirectory) -> Int32 {
        let session: SessionID
        switch Listing.match(id, in: SessionDirectory.infos(in: runtime).map(\.session)) {
        case .success(let found):
            session = found
        case .failure(let error):
            printError("pli: \(error)")
            return 69
        }
        let connection: HelperConnection
        do {
            connection = try HelperConnection(path: try runtime.socketPath(for: session))
            try connection.handshake(role: write ? .interactive : .viewer)
            try connection.send(.attach(Attach(output: true, formats: [.vtReplay])))
        } catch {
            printError("pli: cannot attach to \(session.short): \(error)")
            return 69
        }
        guard let relay = AttachSession(connection: connection, write: write) else {
            printError("pli: kqueue failed: \(String(cString: strerror(errno)))")
            return 71
        }
        let raw = RawMode.enter(STDIN_FILENO)
        let outcome = relay.run()
        raw?.restore()
        if isatty(STDOUT_FILENO) != 0 {
            writeAll(STDOUT_FILENO, resetModes)
        }
        let undelivered = relay.input.undelivered
        if undelivered > 0 {
            printError("pli: \(undelivered) bytes of input did not reach \(session.short)")
        }
        switch outcome {
        case .detached:
            printError("pli: detached from \(session.short)")
            return undelivered > 0 ? 74 : 0
        case .ended:
            printError("pli: \(session.short) closed")
            return undelivered > 0 ? 74 : 0
        case .failed(let reason):
            printError("pli: \(reason)")
            return 74
        }
    }

    private init?(connection: HelperConnection, write: Bool) {
        let queue = kqueue()
        guard queue >= 0 else { return nil }
        self.connection = connection
        self.write = write
        self.queue = queue
        buffer = .allocate(byteCount: PacedInput.frameBytes, alignment: 16)
        var info = stat()
        readsInputDirectly = fstat(STDIN_FILENO, &info) == 0 && info.st_mode & S_IFMT == S_IFREG
    }

    deinit {
        close(queue)
        buffer.deallocate()
    }

    func run() -> Outcome {
        var changes = [
            kevent(ident: UInt(connection.fd), filter: Int16(EVFILT_READ), flags: UInt16(EV_ADD), fflags: 0, data: 0, udata: nil),
        ]
        for number in [SIGWINCH, SIGTERM, SIGHUP, SIGINT, SIGPIPE] {
            signal(number, SIG_IGN)
            changes.append(kevent(ident: UInt(number), filter: Int16(EVFILT_SIGNAL), flags: UInt16(EV_ADD), fflags: 0, data: 0, udata: nil))
        }
        if write { sendSize() }
        var events = Array(repeating: kevent(), count: 8)
        while true {
            if write {
                do {
                    try input.sendNext { sequence, bytes throws(ClientError) in
                        try connection.enqueueInput(sequence: sequence, bytes: bytes)
                    }
                } catch {
                    return .failed("\(error)")
                }
            }
            if let failure = flush() { return failure }
            if inputEnded, !write || input.isSettled { return .detached }
            let now = Self.now()
            if let detachBy, now >= detachBy { return .detached }
            let wantsWrites = connection.hasPendingOutput
            if wantsWrites != watchingWrites {
                watchingWrites = wantsWrites
                changes.append(watch(connection.fd, EVFILT_WRITE, wantsWrites))
            }
            let wantsInput = !inputEnded && (!write || input.room > 0)
            if !readsInputDirectly, wantsInput != watchingInput {
                watchingInput = wantsInput
                changes.append(watch(STDIN_FILENO, EVFILT_READ, wantsInput))
            }
            var limit = timespec()
            let waits: Bool
            if readsInputDirectly, wantsInput {
                waits = false
            } else if let detachBy {
                limit = timespec(tv_sec: Int((detachBy - now) / 1_000_000_000), tv_nsec: Int((detachBy - now) % 1_000_000_000))
                waits = false
            } else {
                waits = true
            }
            let count = changes.withUnsafeBufferPointer { list in
                events.withUnsafeMutableBufferPointer { found in
                    waits
                        ? kevent(queue, list.baseAddress, Int32(list.count), found.baseAddress, Int32(found.count), nil)
                        : kevent(queue, list.baseAddress, Int32(list.count), found.baseAddress, Int32(found.count), &limit)
                }
            }
            if count < 0 {
                if errno == EINTR { continue }
                return .failed("kevent failed: \(String(cString: strerror(errno)))")
            }
            changes.removeAll(keepingCapacity: true)
            if readsInputDirectly, wantsInput { readInput() }
            for event in events.prefix(Int(count)) {
                let ident = Int32(truncatingIfNeeded: event.ident)
                switch Int32(event.filter) {
                case EVFILT_READ where ident == STDIN_FILENO:
                    if event.flags & UInt16(EV_ERROR) != 0 {
                        // A descriptor kqueue cannot watch is read the way a file is.
                        readsInputDirectly = true
                        watchingInput = false
                    } else {
                        readInput()
                    }
                case EVFILT_READ:
                    if let outcome = readSession() { return outcome }
                case EVFILT_SIGNAL where ident == SIGWINCH:
                    if write { sendSize() }
                case EVFILT_SIGNAL where ident == SIGPIPE:
                    continue
                case EVFILT_SIGNAL:
                    return .detached
                default:
                    continue
                }
            }
        }
    }

    private func watch(_ fd: Int32, _ filter: Int32, _ on: Bool) -> kevent {
        kevent(ident: UInt(fd), filter: Int16(filter), flags: UInt16(on ? EV_ADD | EV_ENABLE : EV_DISABLE), fflags: 0, data: 0, udata: nil)
    }

    private func readInput() {
        let space = write ? min(buffer.count, input.room) : buffer.count
        guard space > 0 else { return }
        let count = read(STDIN_FILENO, buffer.baseAddress, space)
        if count < 0, errno == EINTR || errno == EAGAIN { return }
        guard count > 0 else {
            inputEnded = true
            return
        }
        let bytes = UnsafeRawBufferPointer(rebasing: buffer[..<count])
        let key = DetachKey.firstIndex(in: bytes)
        if write {
            input.append(UnsafeRawBufferPointer(rebasing: bytes[..<(key ?? count)]))
        }
        if key != nil {
            inputEnded = true
            detachBy = Self.now() &+ Self.detachGrace
        }
    }

    private func readSession() -> Outcome? {
        do {
            let open = try connection.readAvailable()
            while let message = try connection.next() {
                if let outcome = show(message) { return outcome }
            }
            return open ? nil : .ended
        } catch .closed {
            return .ended
        } catch {
            return .failed("\(error)")
        }
    }

    private func show(_ message: Message) -> Outcome? {
        switch message {
        case .snapshot(let chunk):
            if chunk.index == 0 {
                filter = RelayFilter()
                guard writeAll(STDOUT_FILENO, Array("\u{1b}[H\u{1b}[2J".utf8)) else { return .detached }
            }
            return relay(chunk.data) ? nil : .detached
        case .output(let output):
            return relay(output.bytes) ? nil : .detached
        case .inputAck(let sequence):
            input.acknowledged(sequence)
        case .refused(let refused) where refused.type == .input:
            input.refused(frame: refused.sequence, reason: refused.reason)
        default:
            break
        }
        return nil
    }

    private func relay(_ bytes: some Collection<UInt8>) -> Bool {
        var shown = true
        let passed: Void? = bytes.withContiguousStorageIfAvailable { buffer in
            filter.pass(UnsafeRawBufferPointer(buffer)) { piece in
                if shown, !writeAll(STDOUT_FILENO, piece) { shown = false }
            }
        }
        if passed == nil {
            Array(bytes).withUnsafeBytes { raw in
                filter.pass(raw) { piece in
                    if shown, !writeAll(STDOUT_FILENO, piece) { shown = false }
                }
            }
        }
        return shown
    }

    private func flush() -> Outcome? {
        do {
            _ = try connection.flushAvailable()
            return nil
        } catch .closed {
            return .ended
        } catch {
            return .failed("\(error)")
        }
    }

    private func sendSize() {
        var window = winsize()
        guard ioctl(STDOUT_FILENO, TIOCGWINSZ, &window) == 0, window.ws_col > 0, window.ws_row > 0,
              let size = TerminalSize(
                columns: window.ws_col, rows: window.ws_row, cellWidth: window.ws_xpixel / window.ws_col,
                cellHeight: window.ws_ypixel / window.ws_row)
        else { return }
        try? connection.enqueue(.resize(size))
    }

    private static func now() -> UInt64 {
        clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
    }
}
