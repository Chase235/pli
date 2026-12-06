import GhosttyVt

extension Terminal {
    /// The longest unfinished sequence a snapshot can carry. A longer one blocks
    /// snapshots until it ends.
    static let continuationLimitBytes = 64 * 1024

    /// The most bytes one APC sequence may buffer. With images off, no APC pli accepts needs more.
    static let apcLimitBytes = 64 * 1024

    /// The libghostty-vt version this process loaded. Send snapshots only to a peer that
    /// reports the same version, and vt-replay to any other.
    public static var libraryVersion: String {
        String(cString: ghostty_version())
    }

    /// The size of the pieces the streamed forms of ``snapshot(chunkSize:_:)`` and
    /// ``vtReplay(chunkSize:_:)`` hand over unless asked for another.
    public static let pieceSizeBytes = 64 << 10

    /// Encodes the whole terminal as a GHOSTSNP snapshot, for a client on the same
    /// libghostty-vt build.
    public func snapshot() throws(TerminalError) -> [UInt8] {
        var pieces: [[UInt8]] = []
        try snapshot { pieces.append(Array($0)) }
        return joined(pieces)
    }

    /// Encodes the same snapshot in pieces of `chunkSize` bytes, the last one shorter, and hands
    /// each to `body` as it fills, so the whole snapshot is never held in one buffer. A piece is
    /// valid only during the call, and `body` must not use this terminal. Nothing is handed over
    /// when the snapshot is unavailable; after any other throw, the pieces form no snapshot.
    public func snapshot(chunkSize: Int = pieceSizeBytes, _ body: (UnsafeRawBufferPointer) -> Void) throws(TerminalError) {
        enter()
        defer { leave() }
        requireIdle("encode a snapshot")
        try streaming(chunkSize, body) { sink throws(TerminalError) in
            let result = ghostty_snapshot_encode(handle, sink.writer)
            switch result {
            case GHOSTTY_SUCCESS: return
            case GHOSTTY_INVALID_VALUE: throw .snapshotUnavailable
            default: throw TerminalError(result, call: "ghostty_snapshot_encode")
            }
        }
    }

    private func streaming(
        _ chunkSize: Int,
        _ body: (UnsafeRawBufferPointer) -> Void,
        _ produce: (PieceSink) throws(TerminalError) -> Void
    ) throws(TerminalError) {
        guard chunkSize > 0 else { throw .invalidArgument("chunkSize") }
        let result: Result<Void, TerminalError> = withoutActuallyEscaping(body) { escaping in
            let sink = PieceSink(size: chunkSize, deliver: escaping)
            isEncoding = true
            defer { isEncoding = false }
            do throws(TerminalError) {
                try produce(sink)
                sink.finish()
                return .success(())
            } catch {
                return .failure(error)
            }
        }
        try result.get()
    }

    /// Restores a terminal from snapshot bytes. The new terminal has no handlers.
    public convenience init(snapshot bytes: some Collection<UInt8>, scrollbackLimitBytes: Int) throws(TerminalError) {
        try self.init(snapshot: bytes, scrollbackLimitBytes: scrollbackLimitBytes, allocator: nil)
    }

    convenience init(
        snapshot bytes: some Collection<UInt8>,
        scrollbackLimitBytes: Int,
        allocator: UnsafePointer<GhosttyAllocator>?
    ) throws(TerminalError) {
        guard scrollbackLimitBytes >= 0 else { throw .invalidArgument("scrollbackLimitBytes") }
        let decoded = bytes.withContiguousStorageIfAvailable { Self.decode($0, allocator: allocator) }
            ?? Array(bytes).withUnsafeBufferPointer { Self.decode($0, allocator: allocator) }
        let handle = try decoded.get()
        do {
            try Self.configure(handle, scrollbackLimitBytes: scrollbackLimitBytes)
        } catch {
            ghostty_terminal_free(handle)
            throw error
        }
        self.init(adopting: handle, scrollbackLimitBytes: scrollbackLimitBytes, allocator: allocator)
    }

    private static func decode(
        _ buffer: UnsafeBufferPointer<UInt8>,
        allocator: UnsafePointer<GhosttyAllocator>?
    ) -> Result<GhosttyTerminal, TerminalError> {
        guard let base = buffer.baseAddress, !buffer.isEmpty else { return .failure(.invalidSnapshot) }
        var created: GhosttySnapshotDecoder?
        let made = ghostty_snapshot_decoder_new_buf(allocator, &created, base, buffer.count)
        guard made == GHOSTTY_SUCCESS, let decoder = created else {
            return .failure(TerminalError(made, call: "ghostty_snapshot_decoder_new_buf"))
        }
        defer { ghostty_snapshot_decoder_free(decoder) }
        var limit = continuationLimitBytes
        var retain = true
        var compress = true
        var images: UInt64 = 0
        // The decoder applies its own image limit, not the source's, so images stay off here too.
        let configured = [
            ghostty_snapshot_decoder_set(decoder, GHOSTTY_SNAPSHOT_DECODER_OPT_MAX_CONTINUATION_BYTES, &limit),
            ghostty_snapshot_decoder_set(decoder, GHOSTTY_SNAPSHOT_DECODER_OPT_RETAIN_CONTINUATION, &retain),
            ghostty_snapshot_decoder_set(decoder, GHOSTTY_SNAPSHOT_DECODER_OPT_COMPRESS_HISTORY, &compress),
            ghostty_snapshot_decoder_set(decoder, GHOSTTY_SNAPSHOT_DECODER_OPT_KITTY_IMAGE_STORAGE_LIMIT, &images),
        ]
        if let failure = configured.first(where: { $0 != GHOSTTY_SUCCESS }) {
            return .failure(TerminalError(failure, call: "ghostty_snapshot_decoder_set"))
        }
        var restored: GhosttyTerminal?
        let decoded = ghostty_snapshot_decoder_decode(decoder, &restored)
        guard decoded == GHOSTTY_SUCCESS, let terminal = restored else {
            return .failure(decoded == GHOSTTY_OUT_OF_MEMORY ? .outOfMemory : .invalidSnapshot)
        }
        var consumed = 0
        let offset = ghostty_snapshot_decoder_get(decoder, GHOSTTY_SNAPSHOT_DECODER_DATA_SOURCE_OFFSET, &consumed)
        guard offset == GHOSTTY_SUCCESS, consumed == buffer.count else {
            ghostty_terminal_free(terminal)
            return .failure(.invalidSnapshot)
        }
        return .success(terminal)
    }

    /// VT bytes that redraw this terminal in a fresh terminal of the same size, for a client on
    /// another libghostty-vt build: screen, history, styles, modes, cursor position and shape,
    /// palette, program colors, working directory, title, and any sequence left unfinished, so
    /// later output parses the same. They leave synchronized output off and carry only the
    /// alternate screen while it is active. A cursor saved with DECSC is lost, since the C API
    /// hides it, so send a GHOSTSNP snapshot to a client on the same build. Throws
    /// `snapshotUnavailable` while the unfinished sequence is over the continuation limit. A
    /// render state that follows this terminal redraws in full on its next update.
    public func vtReplay() throws(TerminalError) -> [UInt8] {
        var pieces: [[UInt8]] = []
        try vtReplay { pieces.append(Array($0)) }
        return joined(pieces)
    }

    /// The same replay in pieces, handed over as ``snapshot(chunkSize:_:)`` hands over a snapshot's.
    public func vtReplay(chunkSize: Int = pieceSizeBytes, _ body: (UnsafeRawBufferPointer) -> Void) throws(TerminalError) {
        enter()
        defer { leave() }
        requireIdle("encode a replay")
        guard chunkSize > 0 else { throw .invalidArgument("chunkSize") }
        let (unfinished, continuation) = ByteSink.collect { ghostty_terminal_continuation_write(handle, $0) }
        switch unfinished {
        case GHOSTTY_SUCCESS: break
        case GHOSTTY_INVALID_VALUE: throw .snapshotUnavailable
        default: throw TerminalError(unfinished, call: "ghostty_terminal_continuation_write")
        }
        // Read first, so its render state of the whole viewport is freed before the long output.
        let cursorShape = try cursorShapeReplay()
        try streaming(chunkSize, body) { sink throws(TerminalError) in
            try format(.replay, selection: nil, to: sink.writer)
            sink.append(cursorShape)
            sink.append(programColorReplay())
            let title = self.title.unicodeScalars.filter { !isControl($0) }
            if !title.isEmpty {
                sink.append(Array("\u{1b}]2;".utf8) + Array(String(title).utf8) + [0x1B, 0x5C])
            }
            if isEnabled(.synchronizedOutput) {
                sink.append(Array("\u{1b}[?2026l".utf8))
            }
            sink.append(continuation)
        }
    }

    // The C API shows the cursor shape only through a render state. A hollow block comes only
    // from the host's default shape, which DECSCUSR 0 restores.
    private func cursorShapeReplay() throws(TerminalError) -> [UInt8] {
        let reader = try RenderState(allocator: allocator)
        try reader.update(from: self)
        dirtyMarksTaken = true
        let blinking = reader.cursor.isBlinking
        let shape = switch reader.cursor.style {
        case .block: blinking ? 1 : 2
        case .underline: blinking ? 3 : 4
        case .bar: blinking ? 5 : 6
        case .blockHollow: 0
        }
        return Array("\u{1b}[\(shape) q".utf8)
    }

    // The formatter restores the palette but not the colors a program set with OSC 10, 11 and 12.
    private func programColorReplay() -> [UInt8] {
        let colors: [(osc: Int, current: GhosttyTerminalData, base: GhosttyTerminalData)] = [
            (10, GHOSTTY_TERMINAL_DATA_COLOR_FOREGROUND, GHOSTTY_TERMINAL_DATA_COLOR_FOREGROUND_DEFAULT),
            (11, GHOSTTY_TERMINAL_DATA_COLOR_BACKGROUND, GHOSTTY_TERMINAL_DATA_COLOR_BACKGROUND_DEFAULT),
            (12, GHOSTTY_TERMINAL_DATA_COLOR_CURSOR, GHOSTTY_TERMINAL_DATA_COLOR_CURSOR_DEFAULT),
        ]
        var bytes: [UInt8] = []
        for color in colors {
            var current = GhosttyColorRgb()
            var base = GhosttyColorRgb()
            guard ghostty_terminal_get(handle, color.current, &current) == GHOSTTY_SUCCESS else { continue }
            let value = RGB(current)
            if ghostty_terminal_get(handle, color.base, &base) == GHOSTTY_SUCCESS, RGB(base) == value { continue }
            bytes += Array("\u{1b}]\(color.osc);rgb:\(hexPair(value.red))/\(hexPair(value.green))/\(hexPair(value.blue))".utf8)
            bytes += [0x1B, 0x5C]
        }
        return bytes
    }

    func allText() throws(TerminalError) -> String {
        enter()
        defer { leave() }
        return String(decoding: try format(.plainText, selection: nil), as: UTF8.self)
    }
}

extension FormatOptions {
    static let replay = FormatOptions(
        emit: GHOSTTY_FORMATTER_FORMAT_VT, unwrap: false, trim: false, extras: GHOSTTY_FORMATTER_EXTRAS_ALL)
}

func isControl(_ scalar: Unicode.Scalar) -> Bool {
    scalar.value < 0x20 || (0x7F...0x9F).contains(scalar.value)
}

private func hexPair(_ value: UInt8) -> String {
    let digits = String(value, radix: 16)
    return value < 0x10 ? "0" + digits : digits
}
