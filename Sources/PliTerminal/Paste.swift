import GhosttyVt

public enum PasteSource: Hashable, Sendable {
    /// The user pasted from a clipboard.
    case clipboard
    /// Text inserted another way, such as a drop or an input method commit.
    case text

    var ghostty: GhosttyPasteSource {
        self == .clipboard ? GHOSTTY_PASTE_SOURCE_CLIPBOARD : GHOSTTY_PASTE_SOURCE_TEXT
    }
}

extension Terminal {
    /// The bytes that paste `text` into the program: bracketed when the program enabled
    /// bracketed paste, with unsafe control bytes replaced. Text that could run a command
    /// throws `unsafePaste` unless `allowUnsafe` is true, so the caller can ask first.
    public func encodePaste(
        _ text: String,
        source: PasteSource = .clipboard,
        allowUnsafe: Bool = false
    ) throws(TerminalError) -> [UInt8] {
        guard !text.isEmpty else { return [] }
        enter()
        defer { leave() }
        var text = text
        let (result, bytes) = text.withUTF8 { utf8 in
            var content = PasteBytes(bytes: utf8)
            return withUnsafeMutablePointer(to: &content) { context in
                PasteBytes.mime.withUnsafeBufferPointer { mime in
                    var mimeString = GhosttyString(ptr: mime.baseAddress, len: mime.count)
                    return withUnsafePointer(to: &mimeString) { mimes in
                        var paste = GhosttyPaste()
                        paste.size = MemoryLayout<GhosttyPaste>.stride
                        paste.location = GHOSTTY_CLIPBOARD_LOCATION_STANDARD
                        paste.source = source.ghostty
                        paste.mimes = mimes
                        paste.mimes_len = 1
                        paste.reader = GhosttyMimeReader(read: PasteBytes.read, userdata: UnsafeMutableRawPointer(context))
                        paste.allow_unsafe = allowUnsafe
                        return capturingOutput { ghostty_terminal_paste(handle, &paste, nil) }
                    }
                }
            }
        }
        switch result {
        case GHOSTTY_SUCCESS: return bytes
        case GHOSTTY_REJECTED: throw .unsafePaste
        default: throw TerminalError(result, call: "ghostty_terminal_paste")
        }
    }

    /// The focus report for the program, or no bytes while it has not enabled focus reporting.
    public func encodeFocus(_ focused: Bool) -> [UInt8] {
        guard isEnabled(.focusEvents) else { return [] }
        var written = 0
        return withUnsafeTemporaryAllocation(of: UInt8.self, capacity: 8) { buffer in
            let result = ghostty_focus_encode(
                focused ? GHOSTTY_FOCUS_GAINED : GHOSTTY_FOCUS_LOST, buffer.baseAddress, buffer.count, &written)
            return result == GHOSTTY_SUCCESS ? Array(buffer.prefix(written)) : []
        }
    }

    public var isMouseTrackingEnabled: Bool {
        enter()
        defer { leave() }
        var tracking = false
        ghostty_terminal_get(handle, GHOSTTY_TERMINAL_DATA_MOUSE_TRACKING, &tracking)
        return tracking
    }

    /// The Kitty keyboard protocol flags the program has pushed, zero when it is off.
    public var kittyKeyboardFlags: UInt8 {
        enter()
        defer { leave() }
        var flags: UInt8 = 0
        ghostty_terminal_get(handle, GHOSTTY_TERMINAL_DATA_KITTY_KEYBOARD_FLAGS, &flags)
        return flags
    }
}

private struct PasteBytes {
    static let mime: [UInt8] = Array("text/plain".utf8)

    let bytes: UnsafeBufferPointer<UInt8>

    static let read: GhosttyMimeReaderFn = { userdata, _, writer in
        guard let userdata, let write = writer.write else { return false }
        let bytes = userdata.assumingMemoryBound(to: PasteBytes.self).pointee.bytes
        guard let base = bytes.baseAddress, !bytes.isEmpty else { return true }
        return write(writer.userdata, base, bytes.count)
    }
}
