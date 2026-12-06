import Darwin
import Dispatch
import os
import PliProtocol

/// Why a link ended. A link the app closes itself reports nothing.
enum LinkEnd: Hashable, Sendable {
    case closedByPeer
    case failed(LinkError)
}

enum LinkError: Error, Hashable, Sendable {
    case socket(Int32)
    case connect(Int32)
    case pathTooLong
    case foreignPeer(uid: UInt32)
    case read(Int32)
    case write(Int32)
    case framing(FrameError)
    case encode(EncodeError)
    case backlog(bytes: Int)
}

/// One connection to one helper, with non-blocking reads and writes on a shared serial queue.
///
/// Every call may come from any thread and hops to the queue. Updates go out on the queue, in order. Output and
/// snapshot bytes count against `highWater` until the app returns them with ``consumed(_:)``; past it the link stops
/// reading, so a flood backs up into the socket and the helper's own bound instead of into the app. Input goes out
/// through ``InputPacer`` as the helper answers it, so a large paste waits here rather than ending the link.
final class HelperLink: @unchecked Sendable {
    // @unchecked: every stored var is read and written only on `queue`, and the rest are constants.
    struct Options: Sendable {
        var role: Role
        var attach: Attach
        var build: String
        var highWater = 4 << 20
        var lowWater = 1 << 20
        var heldInputLimit = 32 << 20
        var sendLimit = 8 << 20
        /// The colors the helper answers its program's queries with, sent right after the Attach (SPEC 8.6).
        var colors: TerminalColors?
    }

    enum Update: Sendable {
        case received([Inbound], payloadBytes: Int)
        /// The helper found a paste unsafe. Input waits until ``answerPaste(allow:)``.
        case unsafePaste
        case ended(LinkEnd)
    }

    private enum Phase {
        case idle, connecting, open, closed
    }

    private static let readSize = 64 << 10

    let queue: DispatchQueue
    private let options: Options
    private let deliver: @Sendable (Update) -> Void
    private var phase = Phase.idle
    private var fd: Int32 = -1
    private var readSource: (any DispatchSourceRead)?
    private var writeSource: (any DispatchSourceWrite)?
    private var readSuspended = false
    private var writeArmed = false
    private var liveSources = 0
    private var encoder = FrameEncoder()
    private var decoder = InboundDecoder()
    private var pacer: InputPacer
    private var early: [Message] = []
    private var colors: TerminalColors?
    private var closesWhenDrained = false
    private var reportsEnd = false
    private var retiring = false
    private var halfClosed = false
    private var inFlight = 0
    private let buffer: UnsafeMutableRawBufferPointer
    private let log = Logger(subsystem: "com.chasegobble.pli", category: "link")

    init(queue: DispatchQueue, options: Options, deliver: @escaping @Sendable (Update) -> Void) {
        self.queue = queue
        self.options = options
        self.deliver = deliver
        colors = options.colors
        pacer = InputPacer(limit: options.heldInputLimit)
        buffer = .allocate(byteCount: Self.readSize, alignment: 16)
    }

    deinit {
        buffer.deallocate()
    }

    func open(socketPath: String) {
        queue.async { self.connect(socketPath) }
    }

    func send(input item: InputItem) {
        queue.async {
            guard self.phase != .closed, !self.closesWhenDrained else { return }
            if !self.pacer.submit(item) {
                self.log.error("dropped input: the session takes no more, or \(self.options.heldInputLimit) bytes already wait")
            }
            self.sendPacedInput()
            if self.phase == .open { self.flush() }
        }
    }

    /// Inputs the helper refused as busy and that went again, for diagnosis. Waits for the link's queue.
    var busyRefusals: Int {
        queue.sync { pacer.busyRefusals }
    }

    /// The user's answer about the paste the helper refused as unsafe.
    func answerPaste(allow: Bool) {
        queue.async {
            guard self.phase != .closed, !self.closesWhenDrained else { return }
            self.pacer.answerPaste(allow: allow)
            self.sendPacedInput()
            if self.phase == .open { self.flush() }
        }
    }

    /// Messages sent before the link opens follow its Hello and Attach.
    func send(_ message: Message) {
        queue.async {
            guard !self.closesWhenDrained else { return }
            switch self.phase {
            case .idle, .connecting: self.early.append(message)
            case .open:
                self.enqueue(message)
                self.flush()
            case .closed: break
            }
        }
    }

    /// The helper's color answers change to `colors`. A link not yet open sends only the latest, after its Attach.
    func send(colors: TerminalColors) {
        queue.async {
            guard !self.closesWhenDrained, self.phase != .closed else { return }
            self.colors = colors
            if self.phase == .open {
                self.enqueue(colors)
                self.flush()
            }
        }
    }

    func consumed(_ bytes: Int) {
        queue.async {
            self.inFlight = max(0, self.inFlight - bytes)
            if self.readSuspended, self.inFlight <= self.options.lowWater, let source = self.readSource {
                self.readSuspended = false
                source.resume()
            }
        }
    }

    /// Sends one last message and stops sending. The socket closes when the helper hangs up, so a helper always
    /// reads the message before it sees the end. Nothing more is delivered, except that end when `reportingEnd` asks.
    func finish(with message: Message, reportingEnd: Bool = false) {
        queue.async {
            self.reportsEnd = reportingEnd
            switch self.phase {
            case .idle, .connecting:
                self.early.append(message)
                self.closesWhenDrained = true
            case .open:
                self.closesWhenDrained = true
                self.enqueue(message)
                if self.readSuspended, let readSource = self.readSource {
                    self.readSuspended = false
                    readSource.resume()
                }
                self.flush()
            case .closed:
                break
            }
        }
    }

    /// Sends every input still waiting at once, then closes as ``finish(with:)`` does, for a leaf leaving the
    /// canvas. Input the helper refuses after this is lost, so only a full input queue in the helper loses any.
    func retire() {
        queue.async {
            switch self.phase {
            case .idle, .connecting:
                self.retiring = true
                self.closesWhenDrained = true
            case .open:
                self.pacer.flushAll { message in
                    let frame = self.encoder.nextSequence
                    self.enqueue(message)
                    return frame
                }
                self.closesWhenDrained = true
                if self.readSuspended, let readSource = self.readSource {
                    self.readSuspended = false
                    readSource.resume()
                }
                self.flush()
            case .closed:
                break
            }
        }
    }

    /// Closes the socket. Nothing more is delivered, not even an end.
    func close() {
        queue.async { self.teardown() }
    }

    private func connect(_ path: String) {
        guard phase == .idle else { return }
        phase = .connecting
        let bytes = Array(path.utf8)
        var address = sockaddr_un()
        guard bytes.count < MemoryLayout.size(ofValue: address.sun_path) else { return end(.failed(.pathTooLong)) }
        address.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: bytes) }
        fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return end(.failed(.socket(errno))) }
        var on: Int32 = 1
        guard fcntl(fd, F_SETFD, FD_CLOEXEC) == 0, fcntl(fd, F_SETFL, O_NONBLOCK) == 0,
              setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size)) == 0
        else { return end(.failed(.socket(errno))) }
        let result = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        makeSources()
        if result == 0 { return connected() }
        guard errno == EINPROGRESS else { return end(.failed(.connect(errno))) }
        armWrite()
    }

    private func makeSources() {
        let read = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        let write = DispatchSource.makeWriteSource(fileDescriptor: fd, queue: queue)
        let descriptor = fd
        for source in [read, write] as [any DispatchSourceProtocol] {
            source.setCancelHandler {
                self.liveSources -= 1
                if self.liveSources == 0 { Darwin.close(descriptor) }
            }
        }
        read.setEventHandler { self.readable() }
        write.setEventHandler { self.writable() }
        liveSources = 2
        readSource = read
        writeSource = write
        readSuspended = true
    }

    private func connected() {
        var uid: uid_t = 0
        var gid: gid_t = 0
        guard getpeereid(fd, &uid, &gid) == 0 else { return end(.failed(.connect(errno))) }
        guard uid == getuid() else { return end(.failed(.foreignPeer(uid: uid))) }
        phase = .open
        if let readSource {
            readSuspended = false
            readSource.resume()
        }
        enqueue(.hello(Hello(build: options.build, capabilities: [], role: options.role)))
        enqueue(.attach(options.attach))
        if let colors { enqueue(colors) }
        for message in early { enqueue(message) }
        early = []
        if retiring {
            pacer.flushAll { message in
                let frame = encoder.nextSequence
                enqueue(message)
                return frame
            }
        }
        flush()
    }

    private func readable() {
        guard phase == .open else { return }
        let count = Darwin.read(fd, buffer.baseAddress, buffer.count)
        if count == 0 { return end(.closedByPeer) }
        if count < 0 {
            if errno == EAGAIN || errno == EINTR { return }
            return end(.failed(.read(errno)))
        }
        if closesWhenDrained { return }
        var batch = decoder.receive(UnsafeRawBufferPointer(rebasing: buffer[0..<count]))
        for reply in batch.replies { enqueue(reply) }
        var paced = false
        var asksAboutPaste = false
        for message in batch.messages {
            switch message {
            case .state(let state): pacer.start(after: state.inputAcked)
            case .inputAck(let sequence): pacer.acknowledge(sequence)
            case .refused(let refused) where Self.pacedTypes.contains(refused.type):
                switch pacer.refused(refused) {
                case .unsafePaste: asksAboutPaste = true
                case .refused(let type, let reason): log.error("the helper refused \(type.description, privacy: .public): \(reason.rawValue, privacy: .public)")
                case .closed(let reason): log.notice("the session takes no more input: \(reason.rawValue, privacy: .public)")
                case nil: break
                }
            default: continue
            }
            paced = true
        }
        if paced {
            batch.messages.removeAll { message in
                switch message {
                case .inputAck: true
                case .refused(let refused): Self.pacedTypes.contains(refused.type)
                default: false
                }
            }
            sendPacedInput()
        }
        let failure = batch.failure
        batch.replies = []
        if !batch.messages.isEmpty, !closesWhenDrained {
            inFlight += batch.payloadBytes
            deliver(.received(batch.messages, payloadBytes: batch.payloadBytes))
        }
        if asksAboutPaste, !closesWhenDrained { deliver(.unsafePaste) }
        if let failure { return end(.failed(.framing(failure))) }
        if inFlight > options.highWater, !readSuspended, let readSource {
            readSuspended = true
            readSource.suspend()
        }
        flush()
    }

    private func writable() {
        switch phase {
        case .connecting:
            var error: Int32 = 0
            var length = socklen_t(MemoryLayout<Int32>.size)
            guard getsockopt(fd, SOL_SOCKET, SO_ERROR, &error, &length) == 0, error == 0 else {
                return end(.failed(.connect(error == 0 ? errno : error)))
            }
            disarmWrite()
            connected()
        case .open:
            flush()
        case .idle, .closed:
            disarmWrite()
        }
    }

    private static let pacedTypes: Set<MessageType> = [.input, .key, .paste, .focus, .mouse]

    private func sendPacedInput() {
        guard phase == .open, !closesWhenDrained else { return }
        pacer.drain { message in
            let frame = encoder.nextSequence
            enqueue(message)
            return frame
        }
    }

    private func enqueue(_ message: Message) {
        do {
            try encoder.encode(message)
        } catch {
            end(.failed(.encode(error)))
        }
    }

    private func enqueue(_ colors: TerminalColors) {
        do {
            try encoder.encode(colors)
        } catch {
            end(.failed(.encode(error)))
        }
    }

    private func flush() {
        guard phase == .open else { return }
        while encoder.pendingCount > 0 {
            let written = encoder.pending.withUnsafeBytes { Darwin.write(fd, $0.baseAddress, $0.count) }
            if written > 0 {
                encoder.consume(written)
                continue
            }
            if written < 0, errno == EINTR { continue }
            if written < 0, errno == EAGAIN {
                guard encoder.pendingCount <= options.sendLimit else {
                    return end(.failed(.backlog(bytes: encoder.pendingCount)))
                }
                return armWrite()
            }
            return end(.failed(.write(errno)))
        }
        disarmWrite()
        if closesWhenDrained, !halfClosed {
            halfClosed = true
            if Darwin.shutdown(fd, SHUT_WR) != 0 { end(.failed(.write(errno))) }
        }
    }

    private func armWrite() {
        guard !writeArmed, let writeSource else { return }
        writeArmed = true
        writeSource.resume()
    }

    private func disarmWrite() {
        guard writeArmed, let writeSource else { return }
        writeArmed = false
        writeSource.suspend()
    }

    private func end(_ reason: LinkEnd) {
        guard phase != .closed else { return }
        teardown()
        if !closesWhenDrained || reportsEnd { deliver(.ended(reason)) }
    }

    // A source must be running when it is cancelled, or libdispatch traps when it is released.
    private func teardown() {
        guard phase != .closed else { return }
        phase = .closed
        if let readSource {
            if readSuspended { readSource.resume() }
            readSource.cancel()
        }
        if let writeSource {
            if !writeArmed { writeSource.resume() }
            writeSource.cancel()
        }
        readSource = nil
        writeSource = nil
        if liveSources == 0, fd >= 0 { Darwin.close(fd) }
        fd = -1
    }
}
