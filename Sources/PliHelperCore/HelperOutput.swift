import Darwin
import PliProtocol
import PliTerminal

extension Helper {
    /// One read per wakeup: the PTY holds at most about a kilobyte, and the queue wakes the loop again while more
    /// is waiting.
    func readPTY(now: UInt64) {
        guard master >= 0 else { return }
        let count = read(master, scratch.baseAddress, scratch.count)
        if count > 0 {
            deliver(UnsafeRawBufferPointer(rebasing: scratch[..<count]))
            noteOutput(now: now)
            holdSize(now: now)
            armCompression(now: now)
        } else if count == 0 || (errno != EAGAIN && errno != EINTR) {
            closePTY()
        }
    }

    /// Reads what is left in the PTY after the child exits, so its last output comes before the exit event.
    func drainPTY() {
        for _ in 0 ..< 64 {
            guard master >= 0 else { return }
            let count = read(master, scratch.baseAddress, scratch.count)
            if count > 0 {
                deliver(UnsafeRawBufferPointer(rebasing: scratch[..<count]))
                armCompression(now: Self.now())
            } else {
                if count == 0 || (errno != EAGAIN && errno != EINTR) { closePTY() }
                return
            }
        }
    }

    /// Output goes to every client before the terminal parses it, so an event a client sees follows the bytes
    /// that caused it. A resync waits until the terminal has the bytes, so its snapshot covers them.
    func deliver(_ bytes: UnsafeRawBufferPointer) {
        let start = ring.endOffset
        ring.append(bytes)
        for client in clients.values where client.receivesOutput {
            client.sendOutput(offset: start, bytes: bytes)
            markDirty(client)
        }
        terminal.write(bytes)
        for client in clients.values where client.receivesOutput {
            bound(client)
        }
    }

    /// Every queue is bounded (SPEC 7.4).
    func bound(_ client: Client) {
        guard !client.isDead, client.backlog > UInt64(options.clientQueueLimit) else { return }
        resync(client)
    }

    /// A client whose backlog passed the limit loses its queued frames and gets Resync and State, then a snapshot
    /// when it takes output. One that wrote nothing since its last resync is not reading, and is dropped.
    func resync(_ client: Client) {
        if let mark = client.writtenAtResync, mark == client.written {
            drop(client, "fell behind twice without reading")
            return
        }
        client.discardUnsent()
        client.writtenAtResync = client.written
        client.send(.resync)
        client.send(.state(currentState()))
        if client.receivesOutput { sendSnapshot(to: client) }
    }

    func sendSnapshot(to client: Client) {
        var format = client.format
        var data: [UInt8] = []
        do {
            if format == .ghosttySnapshot {
                do {
                    data = try terminal.snapshot()
                } catch .snapshotUnavailable {
                    format = .vtReplay
                    data = try terminal.vtReplay()
                }
            } else {
                data = try terminal.vtReplay()
            }
        } catch {
            log?.write("snapshot failed, sending an empty one: \(error)")
            format = .vtReplay
            data = []
        }
        client.sendSnapshot(SnapshotChunks(format: format, offset: ring.endOffset, data: data))
        markDirty(client)
        // A vt-replay reads every page back out of compression and leaves the activity token as it was.
        if format == .vtReplay {
            compressedActivity = nil
            armCompression(now: Self.now())
        }
    }

    /// Sends the output after `offset` from the ring. Returns false when the ring no longer holds it.
    func sendGap(to client: Client, from offset: UInt64) -> Bool {
        var next = offset
        let found = ring.withBytes(from: offset) { piece in
            client.sendOutput(offset: next, bytes: piece)
            next &+= UInt64(piece.count)
        }
        if found { markDirty(client) }
        return found
    }

    func queueReply(_ reply: UnsafeRawBufferPointer) {
        guard master >= 0 else { return }
        guard input.count + reply.count <= options.inputQueueLimit else {
            if !dropsReplies {
                dropsReplies = true
                log?.write("the program is not reading its input, dropping terminal replies")
            }
            return
        }
        dropsReplies = false
        input.append(reply)
    }

    func flushPTY() {
        guard master >= 0 else { return }
        var failure: Int32 = 0
        for _ in 0 ..< 8 where !input.isEmpty && failure == 0 {
            input.write({ bytes in
                let count = write(master, bytes.baseAddress, bytes.count)
                if count < 0 { failure = errno }
                return count
            }, completed: { pending in
                acknowledge(pending)
            })
        }
        if failure != 0, failure != EAGAIN, failure != EINTR {
            log?.write("the PTY refused input: \(String(cString: strerror(failure)))")
            clearInput()
        }
        let wantsWrite = !input.isEmpty
        if wantsWrite != ptyWriteEnabled {
            ptyWriteEnabled = wantsWrite
            queue.setWrite(master, enabled: wantsWrite)
        }
    }

    private func acknowledge(_ pending: InputQueue.Pending) {
        lastInputAcked = pending.sequence
        guard let client = client(withID: pending.client) else { return }
        client.queuedInputs = max(0, client.queuedInputs - 1)
        client.send(.inputAck(sequence: pending.sequence))
        markDirty(client)
    }

    /// The PTY's window for the helper's size, with pixels from the terminal's cell.
    func window() -> winsize {
        winsize(
            ws_row: size.rows, ws_col: size.columns,
            ws_xpixel: UInt16(clamping: Int(size.columns) * terminal.cellWidthPixels),
            ws_ypixel: UInt16(clamping: Int(size.rows) * terminal.cellHeightPixels))
    }

    func holdSize(now: UInt64) {
        guard resizeHeldUntil != 0 else { return }
        guard now <= resizeHeldUntil, master >= 0 else {
            resizeHeldUntil = 0
            return
        }
        var current = winsize()
        var wanted = window()
        guard ioctl(master, TIOCGWINSZ, &current) == 0,
              (current.ws_row, current.ws_col, current.ws_xpixel, current.ws_ypixel)
                  != (wanted.ws_row, wanted.ws_col, wanted.ws_xpixel, wanted.ws_ypixel)
        else { return }
        if ioctl(master, TIOCSWINSZ, &wanted) == 0 {
            log?.write("restored the window size, which a program set to \(current.ws_col)x\(current.ws_row)")
        }
    }

    /// Output moves the one pending compression later. Only the kernel queue's wait timeout carries it.
    func armCompression(now: UInt64) {
        compressAt = now &+ Self.nanoseconds(options.compressionDelay)
    }

    /// Compresses idle history to the end, once per change to it.
    func compressHistory() {
        compressAt = nil
        let activity = terminal.compressionActivity
        guard activity != compressedActivity else { return }
        let before = terminal.memoryUsage.residentBytes
        let start = Self.now()
        var steps = 0
        do {
            while try terminal.compressScrollback(.incremental) == .pending, steps < 1 << 20 {
                steps += 1
            }
        } catch {
            log?.write("history compression failed: \(error)")
        }
        compressedActivity = terminal.compressionActivity
        let after = terminal.memoryUsage.residentBytes
        log?.write("compressed history from \(before >> 10) KiB to \(after >> 10) KiB in \((Self.now() &- start) / 1_000_000) ms")
    }
}
