import Darwin

/// The local terminal in raw mode, restored by ``restore()``. Nil when standard input is not a terminal.
struct RawMode {
    let fd: Int32
    private let saved: termios

    static func enter(_ fd: Int32) -> RawMode? {
        guard isatty(fd) != 0 else { return nil }
        var original = termios()
        guard tcgetattr(fd, &original) == 0 else { return nil }
        var raw = original
        cfmakeraw(&raw)
        guard tcsetattr(fd, TCSANOW, &raw) == 0 else { return nil }
        return RawMode(fd: fd, saved: original)
    }

    private init(fd: Int32, saved: termios) {
        self.fd = fd
        self.saved = saved
    }

    func restore() {
        var saved = saved
        while tcsetattr(fd, TCSANOW, &saved) != 0, errno == EINTR {}
    }
}

/// Turns off what a program in the session may have turned on in the local terminal: the alternate screen, a
/// hidden cursor, mouse, focus, color scheme and size reports, bracketed paste, synchronized output, application
/// cursor keys and keypad, kitty keyboard flags, modifyOtherKeys, a cursor shape, styles, and autowrap left off.
let resetModes = Array((
    "\u{1b}[?1049l\u{1b}[?25h\u{1b}[?1000l\u{1b}[?1002l\u{1b}[?1003l\u{1b}[?1006l\u{1b}[?1004l\u{1b}[?2031l\u{1b}[?2048l"
        + "\u{1b}[?2004l\u{1b}[?2026l\u{1b}[?1l\u{1b}>\u{1b}[<99u\u{1b}[>4m\u{1b}[0 q\u{1b}[0m\u{1b}[?7h\r\n").utf8)

@discardableResult
func writeAll(_ fd: Int32, _ bytes: UnsafeRawBufferPointer) -> Bool {
    var rest = bytes[...]
    while !rest.isEmpty {
        let written = write(fd, UnsafeRawBufferPointer(rebasing: rest).baseAddress, rest.count)
        if written > 0 {
            rest = rest.dropFirst(written)
        } else if written < 0, errno == EINTR {
            continue
        } else if written < 0, errno == EAGAIN {
            var entry = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
            _ = poll(&entry, 1, -1)
        } else {
            return false
        }
    }
    return true
}

@discardableResult
func writeAll(_ fd: Int32, _ bytes: [UInt8]) -> Bool {
    bytes.withUnsafeBytes { writeAll(fd, $0) }
}

func printError(_ text: String) {
    writeAll(STDERR_FILENO, Array((text + "\n").utf8))
}
