import Darwin
import Foundation

/// Reads a PTY master in a test, waiting in kqueue with a deadline. Tests may wait; the helper never does.
final class MasterReader {
    let fd: Int32
    private let queue: Int32
    private(set) var bytes: [UInt8] = []

    init(_ fd: Int32) {
        self.fd = fd
        queue = kqueue()
        var change = kevent(ident: UInt(fd), filter: Int16(EVFILT_READ), flags: UInt16(EV_ADD), fflags: 0, data: 0, udata: nil)
        _ = kevent(queue, &change, 1, nil, 0, nil)
    }

    deinit {
        close(queue)
    }

    var text: String { String(decoding: bytes, as: UTF8.self) }

    /// Reads until `done` holds for the text so far, the PTY closes, or the deadline passes.
    @discardableResult
    func read(until done: (String) -> Bool, timeout: Double = 10) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        var buffer = [UInt8](repeating: 0, count: 4096)
        while !done(text) {
            let left = deadline.timeIntervalSinceNow
            guard left > 0 else { return false }
            var wait = timespec(tv_sec: Int(left), tv_nsec: Int((left - Double(Int(left))) * 1e9))
            var event = kevent()
            let ready = kevent(queue, nil, 0, &event, 1, &wait)
            if ready < 0, errno == EINTR { continue }
            guard ready > 0 else { continue }
            let count = Darwin.read(fd, &buffer, buffer.count)
            if count > 0 {
                bytes += buffer[0 ..< count]
            } else if count == 0 || (errno != EAGAIN && errno != EINTR) {
                return done(text)
            }
        }
        return true
    }

    func read(untilContains marker: String, timeout: Double = 10) -> Bool {
        read(until: { $0.contains(marker) }, timeout: timeout)
    }
}

/// Waits for a child and returns its raw wait status, or nil when it does not end in time.
func reap(_ pid: pid_t, timeout: Double = 10) -> Int32? {
    let deadline = Date().addingTimeInterval(timeout)
    var status: Int32 = 0
    while Date() < deadline {
        let result = waitpid(pid, &status, WNOHANG)
        if result == pid { return status }
        if result < 0, errno != EINTR { return nil }
        usleep(2_000)
    }
    return nil
}

func exitCode(_ status: Int32) -> Int32? {
    status & 0x7F == 0 ? (status >> 8) & 0xFF : nil
}

func terminatingSignal(_ status: Int32) -> Int32? {
    let low = status & 0x7F
    return low != 0 && low != 0x7F ? low : nil
}
