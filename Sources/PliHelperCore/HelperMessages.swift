import Darwin
import PliProtocol
import PliTerminal

extension Helper {
    func readClient(_ client: Client) {
        let count = read(client.fd, scratch.baseAddress, scratch.count)
        if count > 0 {
            client.decoder.append(UnsafeRawBufferPointer(rebasing: scratch[..<count]))
            readFrames(from: client)
        } else if count == 0 {
            drop(client)
        } else if errno != EAGAIN, errno != EINTR {
            drop(client, "read failed: \(String(cString: strerror(errno)))")
        }
    }

    private func readFrames(from client: Client) {
        while !client.isDead {
            let frame: Frame?
            do {
                frame = try client.decoder.next()
            } catch {
                drop(client, "unreadable stream: \(error)")
                return
            }
            guard let frame else { return }
            handle(frame, from: client)
            markDirty(client)
            bound(client)
        }
    }

    private func handle(_ frame: Frame, from client: Client) {
        if frame.header.type == .appearance { return receiveColors(frame, from: client) }
        let message: Message
        do {
            message = try Message(decoding: frame)
        } catch .unknownType {
            client.send(.unsupported(Unsupported(replyingTo: frame.header)))
            return
        } catch {
            client.send(.refused(Refused(replyingTo: frame.header, reason: .malformed)))
            return
        }
        guard let role = client.role else {
            guard case .hello(let hello) = message else {
                client.send(.refused(Refused(replyingTo: frame.header, reason: .order)))
                return
            }
            greet(client, hello)
            return
        }
        func refuse(_ reason: RefusalReason) {
            client.send(.refused(Refused(replyingTo: frame.header, reason: reason)))
        }
        switch message {
        case .hello:
            refuse(.order)
        case .attach(let attach):
            guard role != .events || !attach.output else { return refuse(.role) }
            self.attach(client, attach)
        case .input, .key, .paste, .focus, .mouse:
            guard role == .interactive else { return refuse(.role) }
            guard childAlive, master >= 0 else { return refuse(.exited) }
            if let reason = write(message, from: client, header: frame.header) { refuse(reason) }
        case .resize(let size):
            guard role == .interactive else { return refuse(.role) }
            guard sizeOwner == client.id else { return refuse(.sizeOwner) }
            resize(to: size)
        case .ack(let ack):
            guard role != .viewer else { return refuse(.role) }
            apply(.ack(revision: ack.revision))
        case .close:
            guard role != .viewer else { return refuse(.role) }
            beginClose("client \(client.id) asked")
        case .unsupported, .refused:
            break
        case .snapshot, .output, .inputAck, .resync, .event, .state:
            refuse(.role)
        }
    }

    /// Appearance is the one message that ``Message`` leaves out. Any client that has said hello and may change the
    /// session can send it: the app's interactive link for a session on canvas, and its events link for one off.
    private func receiveColors(_ frame: Frame, from client: Client) {
        func refuse(_ reason: RefusalReason) {
            client.send(.refused(Refused(replyingTo: frame.header, reason: reason)))
        }
        guard let role = client.role else { return refuse(.order) }
        guard role != .viewer else { return refuse(.role) }
        let sent: TerminalColors
        do {
            sent = try TerminalColors(decoding: frame)
        } catch {
            return refuse(.malformed)
        }
        adopt(HelperColors(sent))
    }

    /// Keys, pastes, focus and mouse events are encoded with the helper's own terminal, whose modes are current
    /// for every byte read so far (SPEC 8.4).
    private func write(_ message: Message, from client: Client, header: FrameHeader) -> RefusalReason? {
        func queue(_ bytes: UnsafeRawBufferPointer, sequence: UInt64?) -> RefusalReason? {
            queueInput(bytes, from: client, sequence: sequence, header: header)
        }
        switch message {
        case .input(let typed):
            return typed.bytes.withUnsafeBytes { queue($0, sequence: typed.sequence) }
        case .key(let key):
            keys.optionAsAlt = OptionAsAlt(key.optionAsAlt)
            do {
                let encoded = try keys.encode(KeyEvent(key), for: terminal)
                return encoded.withUnsafeBytes { queue($0, sequence: key.sequence) }
            } catch {
                log?.write("a key could not be encoded: \(error)")
                return .malformed
            }
        case .paste(let paste):
            do {
                let encoded = try terminal.encodePaste(
                    paste.text, source: PasteSource(paste.source), allowUnsafe: paste.allowUnsafe)
                return encoded.withUnsafeBytes { queue($0, sequence: paste.sequence) }
            } catch .unsafePaste {
                return .unsafePaste
            } catch {
                log?.write("a paste could not be encoded: \(error)")
                return .malformed
            }
        case .focus(let focus):
            return terminal.encodeFocus(focus.focused).withUnsafeBytes { queue($0, sequence: nil) }
        case .mouse(let mouse):
            do {
                let encoded = try mice.encode(MouseEvent(mouse), geometry: MouseGeometry(mouse.geometry), for: terminal)
                return encoded.withUnsafeBytes { queue($0, sequence: nil) }
            } catch {
                return .malformed
            }
        default:
            return .role
        }
    }

    /// An input with a sequence is acknowledged once its last byte is written, after everything queued before it,
    /// so one that writes nothing is acknowledged in its turn. One with no bytes only marks its place, so the size
    /// of the queue never refuses it.
    private func queueInput(
        _ bytes: UnsafeRawBufferPointer, from client: Client, sequence: UInt64?, header: FrameHeader
    ) -> RefusalReason? {
        guard bytes.isEmpty || input.isEmpty || input.count + bytes.count <= options.inputQueueLimit else { return .busy }
        if bytes.isEmpty, input.isEmpty {
            if let sequence {
                lastInputAcked = sequence
                client.send(.inputAck(sequence: sequence))
            }
            return nil
        }
        if let sequence {
            guard client.queuedInputs < options.maxQueuedInputs else { return .busy }
            input.append(bytes, client: client.id, sequence: sequence, type: header.type, frame: header.sequence)
            client.queuedInputs += 1
        } else if !bytes.isEmpty {
            input.append(bytes)
        }
        return nil
    }

    private func greet(_ client: Client, _ hello: Hello) {
        guard hello.version == Wire.major else {
            drop(client, "protocol \(hello.version) does not match \(Wire.major)")
            return
        }
        let role = hello.role ?? .viewer
        client.role = role
        if role == .interactive, sizeOwner == nil {
            sizeOwner = client.id
        }
    }

    private func attach(_ client: Client, _ attach: Attach) {
        client.isAttached = true
        client.wantsOutput = attach.output
        client.format = attach.format(helperBuild: Terminal.libraryVersion)
        client.send(.state(currentState()))
        guard attach.output else { return }
        // The ring keeps bytes, not the sizes they were parsed at, so a gap across a resize cannot be replayed.
        if let resume = attach.resume, resume.epoch == clock.epoch, resume.offset >= lastResizeOffset,
           sendGap(to: client, from: resume.offset) {
            return
        }
        sendSnapshot(to: client)
    }

    private func resize(to next: TerminalSize) {
        guard next != size else { return }
        let cellWidth = next.cellWidth > 0 ? Int(next.cellWidth) : max(1, terminal.cellWidthPixels)
        let cellHeight = next.cellHeight > 0 ? Int(next.cellHeight) : max(1, terminal.cellHeightPixels)
        do {
            try terminal.resize(columns: Int(next.columns), rows: Int(next.rows), cellWidthPixels: cellWidth, cellHeightPixels: cellHeight)
        } catch {
            log?.write("resize to \(next.columns)x\(next.rows) failed: \(error)")
            return
        }
        size = next
        lastResizeOffset = ring.endOffset
        let now = Self.now()
        if master >= 0 {
            var window = window()
            if ioctl(master, TIOCSWINSZ, &window) != 0 {
                log?.write("TIOCSWINSZ failed: \(String(cString: strerror(errno)))")
            }
            resizeHeldUntil = options.resizeHold > .zero ? now &+ Self.nanoseconds(options.resizeHold) : 0
        }
        armCompression(now: now)
        let state = currentState()
        for other in clients.values where other.isAttached && !other.isDead && other.id != sizeOwner {
            other.send(.state(state))
            markDirty(other)
            bound(other)
        }
    }
}
