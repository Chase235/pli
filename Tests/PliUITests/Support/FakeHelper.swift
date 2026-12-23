import Darwin
import Foundation
import PliProtocol

/// A stand-in for pli-helper that speaks the protocol over a real Unix socket in a test folder.
/// It echoes typed and pasted text as output, serves a fixed screen as a vt-replay snapshot, and logs what each
/// client sent. A test can make it refuse input as busy, refuse pastes that hold a line break, or hold its
/// acknowledgments, the way a helper whose program is not reading would.
final class FakeHelper: @unchecked Sendable {
    // @unchecked: every var below is touched only on `queue`, except `entries`, which `lock` guards.
    enum Entry: Equatable, Sendable {
        case connected(Int)
        case hello(Int, Role?)
        case attach(Int, Attach)
        case input(Int, UInt64, [UInt8])
        case key(Int, KeyInput)
        case paste(Int, PasteInput)
        case focus(Int, Bool)
        case mouse(Int, MouseInput)
        case refused(Int, MessageType, RefusalReason)
        case resize(Int, TerminalSize)
        case ack(Int, UInt64)
        case close(Int)
        case disconnected(Int)
        case unknown(Int, MessageType)
        case appearance(Int, TerminalColors)
    }

    let session: SessionID
    let info: HelperInfo
    let socketPath: String
    let infoPath: String
    private let queue = DispatchQueue(label: "pli.fake-helper")
    private let lock = NSLock()
    private var entries: [Entry] = []
    private var listener: Int32 = -1
    private var acceptSource: (any DispatchSourceRead)?
    private var peers: [Int: Peer] = [:]
    private var nextPeer = 1
    private let epoch = Epoch()
    private var sequence: UInt64 = 0
    private var agent = AgentState.idle
    private var revision: UInt64 = 0
    private var since = Timestamp.now()
    private var foreground: String?
    private var outputOffset: UInt64 = 0
    private var inputAcked: UInt64 = 0
    private var size: TerminalSize?
    private var screen: [UInt8]
    private var busyRefusals = 0
    private var refusesUnsafePastes = false
    private var holdsAcks = false
    private var heldAcks: [(peer: Int, sequence: UInt64)] = []

    init(runtime: RuntimeDirectory, kind: SessionKind = .shell, worktree: String, session: SessionID = SessionID(),
         screen: String = "fake$ ", size: TerminalSize? = nil, writeInfo: Bool = true) throws {
        self.session = session
        self.screen = Array(screen.utf8)
        self.size = size
        outputOffset = UInt64(self.screen.count)
        socketPath = try runtime.socketPath(for: session)
        infoPath = runtime.infoPath(for: session)
        info = HelperInfo(
            pid: getpid(), version: Wire.major, build: "fake", session: session, kind: kind, worktree: worktree,
            started: .now())
        try listen()
        if writeInfo {
            let data = try JSONEncoder().encode(info)
            try data.write(to: URL(fileURLWithPath: infoPath))
        }
    }

    deinit {
        acceptSource?.cancel()
    }

    var log: [Entry] {
        lock.lock()
        defer { lock.unlock() }
        return entries
    }

    func count(where predicate: (Entry) -> Bool) -> Int { log.filter(predicate).count }

    /// Sends an agent change to every attached client, as the helper's reducer would.
    func push(agent state: AgentState, foreground name: String? = nil) {
        queue.sync {
            sequence += 1
            revision += 1
            agent = state
            since = .now()
            foreground = name
            let event = Event(
                stamp: EventStamp(epoch: epoch, sequence: sequence), change: .agent(state, revision: revision, since: .now()))
            broadcast(.event(event), outputOnly: false)
        }
    }

    /// Sends a foreground change to every attached client, as the helper's probe would: a program's name, or nil when
    /// the shell takes the terminal back.
    func push(foreground name: String?) {
        queue.sync {
            sequence += 1
            foreground = name
            let event = Event(stamp: EventStamp(epoch: epoch, sequence: sequence), change: .foreground(name))
            broadcast(.event(event), outputOnly: false)
        }
    }

    /// Writes program output to every client that asked for it.
    func emit(_ text: String) {
        queue.sync { emitLocked(Array(text.utf8)) }
    }

    /// The next `count` inputs are refused as busy and never written, as a full input queue would refuse them.
    func refuseAsBusy(next count: Int) {
        queue.sync { busyRefusals = count }
    }

    /// Pastes holding a line break are refused unless the client allows them, as for a program without bracketed
    /// paste.
    func refuseUnsafePastes() {
        queue.sync { refusesUnsafePastes = true }
    }

    /// Acknowledgments wait until ``releaseAcknowledgments()``, as they do while a program reads nothing.
    func holdAcknowledgments() {
        queue.sync { holdsAcks = true }
    }

    func releaseAcknowledgments() {
        queue.sync {
            holdsAcks = false
            for held in heldAcks { peers[held.peer]?.send(.inputAck(sequence: held.sequence)) }
            heldAcks = []
        }
    }

    /// Ends the helper the way a crash would: every socket closes and the files go.
    func kill() {
        queue.sync { end() }
    }

    /// Sends every client a frame header no client can read, the way a corrupt stream would. The helper lives on.
    func breakFraming() {
        queue.sync {
            var header: [UInt8] = []
            FrameHeader(length: UInt32(Wire.maxPayload + 1), type: .output, channel: 0, sequence: 0).append(to: &header)
            for peer in peers.values where peer.attached { peer.sendRaw(header) }
        }
    }

    private func end() {
        acceptSource?.cancel()
        acceptSource = nil
        for peer in peers.values { peer.shutdown() }
        peers.removeAll()
        unlink(socketPath)
        unlink(infoPath)
    }

    private func listen() throws {
        unlink(socketPath)
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw POSIXError(.EIO) }
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &address.sun_path) { buffer in
            for (index, byte) in socketPath.utf8.enumerated() where index < buffer.count - 1 { buffer[index] = byte }
        }
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard bound == 0, Darwin.listen(fd, 8) == 0 else {
            Darwin.close(fd)
            throw POSIXError(.EADDRINUSE)
        }
        _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK)
        listener = fd
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        source.setEventHandler { [weak self] in self?.acceptAll() }
        source.setCancelHandler { Darwin.close(fd) }
        source.resume()
        acceptSource = source
    }

    private func acceptAll() {
        while true {
            let fd = accept(listener, nil, nil)
            guard fd >= 0 else { return }
            _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) & ~O_NONBLOCK)
            var on: Int32 = 1
            // XNU refuses socket options once the client has left. Its frames are still read, but a reply would
            // raise SIGPIPE, so such a peer is never written to.
            let protected = setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size)) == 0
            let number = nextPeer
            nextPeer += 1
            let peer = Peer(number: number, fd: fd, queue: queue) { [weak self] frame in
                self?.handle(frame, from: number)
            } closed: { [weak self] in
                self?.peers[number] = nil
                self?.record(.disconnected(number))
            }
            peer.canWrite = protected
            peers[number] = peer
            record(.connected(number))
        }
    }

    private func handle(_ frame: Frame, from number: Int) {
        guard let peer = peers[number] else { return }
        if frame.header.type == .appearance {
            if let colors = try? TerminalColors(decoding: frame) { record(.appearance(number, colors)) }
            return
        }
        let message: Message
        do {
            message = try Message(decoding: frame)
        } catch {
            record(.unknown(number, frame.header.type))
            peer.send(.unsupported(Unsupported(replyingTo: frame.header)))
            return
        }
        switch message {
        case .hello(let hello):
            peer.role = hello.role
            record(.hello(number, hello.role))
            peer.send(.hello(Hello(build: "fake", capabilities: [])))
        case .attach(let attach):
            record(.attach(number, attach))
            peer.wantsOutput = attach.output
            peer.send(.state(state()))
            if attach.output {
                for chunk in SnapshotChunks(format: .vtReplay, offset: outputOffset, data: screen) {
                    peer.send(.snapshot(chunk))
                }
            }
        case .input, .key, .paste, .focus, .mouse:
            take(message, header: frame.header, from: number, peer)
        case .resize(let next):
            record(.resize(number, next))
            size = next
        case .ack(let ack):
            record(.ack(number, ack.revision))
        case .close:
            record(.close(number))
            end()
        default:
            record(.unknown(number, frame.header.type))
        }
    }

    private func take(_ message: Message, header: FrameHeader, from number: Int, _ peer: Peer) {
        func refuse(_ reason: RefusalReason) {
            record(.refused(number, header.type, reason))
            peer.send(.refused(Refused(replyingTo: header, reason: reason)))
        }
        let sequence: UInt64?
        let text: String
        switch message {
        case .input(let input):
            sequence = input.sequence
            text = String(decoding: input.bytes, as: UTF8.self)
        case .key(let key):
            sequence = key.sequence
            text = key.text
        case .paste(let paste):
            sequence = paste.sequence
            text = paste.text
        default:
            sequence = nil
            text = ""
        }
        if busyRefusals > 0, !(header.type == .input && text.isEmpty) {
            busyRefusals -= 1
            return refuse(.busy)
        }
        if case .paste(let paste) = message, refusesUnsafePastes, !paste.allowUnsafe,
           paste.text.contains(where: { $0 == "\n" || $0 == "\r" || $0 == "\r\n" }) {
            return refuse(.unsafePaste)
        }
        switch message {
        case .input(let input): record(.input(number, input.sequence, Array(input.bytes)))
        case .key(let key): record(.key(number, key))
        case .paste(let paste): record(.paste(number, paste))
        case .focus(let focus): record(.focus(number, focus.focused))
        case .mouse(let mouse): record(.mouse(number, mouse))
        default: break
        }
        if !text.isEmpty { emitLocked(Array(text.utf8)) }
        guard let sequence else { return }
        inputAcked = sequence
        if holdsAcks {
            heldAcks.append((number, sequence))
        } else {
            peer.send(.inputAck(sequence: sequence))
        }
    }

    private func emitLocked(_ bytes: [UInt8]) {
        screen += bytes
        let offset = outputOffset
        outputOffset += UInt64(bytes.count)
        for peer in peers.values where peer.attached && peer.wantsOutput {
            peer.sendOutput(offset: offset, bytes: bytes)
        }
    }

    private func broadcast(_ message: Message, outputOnly: Bool) {
        for peer in peers.values where peer.attached && (!outputOnly || peer.wantsOutput) {
            peer.send(message)
        }
    }

    private func state() -> SessionState {
        SessionState(
            stamp: EventStamp(epoch: epoch, sequence: sequence), session: session, agent: agent, agentRevision: revision,
            agentSince: since, title: "", workingDirectory: info.worktree, progress: nil, foreground: foreground, outputOffset: outputOffset,
            inputAcked: inputAcked, size: size)
    }

    private func record(_ entry: Entry) {
        lock.lock()
        entries.append(entry)
        lock.unlock()
    }
}

/// One client connection of the fake helper, on the fake's queue.
// @unchecked: a peer is created and used only on the fake helper's queue.
private final class Peer: @unchecked Sendable {
    let number: Int
    var role: Role?
    var wantsOutput = false
    var attached: Bool { role != nil }
    private let fd: Int32
    private let source: any DispatchSourceRead
    private var decoder = FrameDecoder()
    private var encoder = FrameEncoder()
    private var open = true
    var canWrite = true

    init(number: Int, fd: Int32, queue: DispatchQueue, frame: @escaping (Frame) -> Void, closed: @escaping () -> Void) {
        self.number = number
        self.fd = fd
        source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        source.setEventHandler { [self] in
            var buffer = [UInt8](repeating: 0, count: 65536)
            let count = buffer.withUnsafeMutableBytes { read(fd, $0.baseAddress, $0.count) }
            guard count > 0 else {
                shutdown()
                closed()
                return
            }
            decoder.append(buffer[0..<count])
            while let next = try? decoder.next() { frame(next) }
        }
        source.setCancelHandler { Darwin.close(fd) }
        source.resume()
    }

    func send(_ message: Message) {
        guard canWrite else { return }
        try? encoder.encode(message)
        drain()
    }

    func sendOutput(offset: UInt64, bytes: [UInt8]) {
        guard canWrite else { return }
        encoder.encodeOutput(offset: offset, bytes: bytes)
        drain()
    }

    func sendRaw(_ bytes: [UInt8]) {
        guard canWrite else { return }
        drain()
        let written = bytes.withUnsafeBytes { write(fd, $0.baseAddress, $0.count) }
        if written != bytes.count { canWrite = false }
    }

    private func drain() {
        while encoder.pendingCount > 0 {
            let pending = encoder.pending
            let written = pending.withUnsafeBytes { write(fd, $0.baseAddress, $0.count) }
            guard written > 0 else {
                canWrite = false
                return
            }
            encoder.consume(written)
        }
    }

    func shutdown() {
        guard open else { return }
        open = false
        canWrite = false
        source.cancel()
    }
}
