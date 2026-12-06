import Darwin
import PliProtocol

/// One connection to a session helper, for short-lived clients such as the `pli` command and tests.
///
/// Calls that take a timeout wait in `poll` until it passes. The other calls never wait, for a client that runs its
/// own event loop on ``fd``. A message's bytes share the connection's read buffer until the next read.
public final class HelperConnection {
    public let fd: Int32
    /// The helper's Hello, once ``handshake(role:build:capabilities:timeout:)`` has read it.
    public private(set) var helper: Hello?
    private var decoder = FrameDecoder()
    private var encoder = FrameEncoder()
    private let scratch: UnsafeMutableRawBufferPointer
    private var isOpen = true

    public init(path: String) throws(ClientError) {
        fd = try UnixSocket.connect(path: path)
        scratch = .allocate(byteCount: 64 << 10, alignment: 16)
    }

    deinit {
        close()
        scratch.deallocate()
    }

    public func close() {
        guard isOpen else { return }
        isOpen = false
        Darwin.close(fd)
    }

    @discardableResult
    public func handshake(
        role: Role, build: String = "pli \(Release.version)", capabilities: [String] = ["resume"],
        timeout: Duration = .seconds(5)
    ) throws(ClientError) -> Hello {
        let mine = Hello(build: build, capabilities: capabilities, role: role)
        try send(.hello(mine), timeout: timeout)
        let deadline = ContinuousClock.now + timeout
        while true {
            guard case .hello(let theirs) = try receive(until: deadline) else { continue }
            guard theirs.version == mine.version else { throw .versionMismatch(local: mine.version, remote: theirs.version) }
            helper = theirs
            return theirs
        }
    }

    public var hasPendingOutput: Bool { encoder.pendingCount > 0 }

    public func enqueue(_ message: Message) throws(ClientError) {
        do {
            try encoder.encode(message)
        } catch {
            throw .encode(error)
        }
    }

    /// Returns the sequence of the Input's frame, which a Refused names.
    public func enqueueInput(sequence: UInt64, bytes: some Collection<UInt8>) throws(ClientError) -> UInt32 {
        let frame = encoder.nextSequence
        do {
            try encoder.encodeInput(sequence: sequence, bytes: bytes)
        } catch {
            throw .encode(error)
        }
        return frame
    }

    public func send(_ message: Message, timeout: Duration = .seconds(5)) throws(ClientError) {
        try enqueue(message)
        let deadline = ContinuousClock.now + timeout
        while !(try flushAvailable()) {
            try wait(for: Int16(POLLOUT), until: deadline)
        }
    }

    /// Writes what the socket takes now and returns whether nothing is left.
    @discardableResult
    public func flushAvailable() throws(ClientError) -> Bool {
        while encoder.pendingCount > 0 {
            let written = encoder.pending.withUnsafeBytes { Darwin.write(fd, $0.baseAddress, $0.count) }
            if written > 0 {
                encoder.consume(written)
                continue
            }
            if written < 0, errno == EINTR { continue }
            if written < 0, errno == EAGAIN { return false }
            throw written < 0 && errno != EPIPE && errno != ECONNRESET ? .systemCall("write", errno: errno) : .closed
        }
        return true
    }

    /// The next message, waiting until `timeout` passes. Frames of types this build does not know are skipped.
    public func receive(timeout: Duration) throws(ClientError) -> Message {
        try receive(until: ContinuousClock.now + timeout)
    }

    public func receive(until deadline: ContinuousClock.Instant) throws(ClientError) -> Message {
        while true {
            if let message = try next() { return message }
            try wait(for: Int16(POLLIN), until: deadline)
            guard try readAvailable() else {
                if let message = try next() { return message }
                throw .closed
            }
        }
    }

    /// Reads what the socket holds now. Returns false at the end of the stream.
    public func readAvailable() throws(ClientError) -> Bool {
        while true {
            let count = Darwin.read(fd, scratch.baseAddress, scratch.count)
            if count > 0 {
                decoder.append(UnsafeRawBufferPointer(rebasing: scratch[..<count]))
                if count < scratch.count { return true }
                continue
            }
            if count == 0 { return false }
            switch errno {
            case EINTR: continue
            case EAGAIN: return true
            case ECONNRESET: return false
            default: throw .systemCall("read", errno: errno)
            }
        }
    }

    /// The next whole message already read, if any.
    public func next() throws(ClientError) -> Message? {
        while true {
            let frame: Frame?
            do {
                frame = try decoder.next()
            } catch {
                throw .frame(error)
            }
            guard let frame else { return nil }
            do {
                return try Message(decoding: frame)
            } catch .unknownType {
                continue
            } catch {
                throw .unexpected("an unreadable \(frame.header.type) frame")
            }
        }
    }

    private func wait(for events: Int16, until deadline: ContinuousClock.Instant) throws(ClientError) {
        let left = deadline - ContinuousClock.now
        guard left > .zero else { throw .timedOut }
        let (seconds, attoseconds) = left.components
        let milliseconds = Int32(clamping: seconds * 1_000 + attoseconds / 1_000_000_000_000_000 + 1)
        var entry = pollfd(fd: fd, events: events, revents: 0)
        let ready = poll(&entry, 1, milliseconds)
        if ready < 0, errno != EINTR { throw .systemCall("poll", errno: errno) }
    }
}
