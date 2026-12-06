import Darwin

/// The helper's log beside its socket. Past `limit` bytes the file moves to `<path>.1`, replacing an older one, so
/// the log never holds more than about twice its limit. When it stands in for standard output and error, a rotation
/// points them at the new file too.
final class HelperLog {
    let path: String
    let limit: Int
    private(set) var fd: Int32
    private var size: Int
    private var redirectsStandardStreams = false

    init(path: String, limit: Int) throws(HelperError) {
        self.path = path
        self.limit = max(1024, limit)
        fd = try Self.open(path)
        var info = stat()
        size = fstat(fd, &info) == 0 ? Int(info.st_size) : 0
    }

    deinit {
        close(fd)
    }

    func takeStandardStreams() {
        redirectsStandardStreams = true
        dup2(fd, STDOUT_FILENO)
        dup2(fd, STDERR_FILENO)
    }

    func write(_ message: String) {
        var line = Self.timestamp() + " " + message + "\n"
        line.withUTF8 { _ = writeAll(fd, UnsafeRawBufferPointer($0)) }
        size += line.utf8.count
        if size > limit { rotate() }
    }

    func remove() {
        unlink(path)
        unlink(path + ".1")
    }

    private func rotate() {
        var info = stat()
        if fstat(fd, &info) == 0 { size = Int(info.st_size) }
        guard size > limit else { return }
        rename(path, path + ".1")
        guard let next = try? Self.open(path) else { return }
        close(fd)
        fd = next
        size = 0
        if redirectsStandardStreams { takeStandardStreams() }
    }

    private static func open(_ path: String) throws(HelperError) -> Int32 {
        let fd = Darwin.open(path, O_WRONLY | O_CREAT | O_APPEND | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { throw .systemCall("open(\(path))", errno: errno) }
        return fd
    }

    private static func timestamp() -> String {
        var now = timespec()
        clock_gettime(CLOCK_REALTIME, &now)
        var parts = tm()
        var seconds = now.tv_sec
        gmtime_r(&seconds, &parts)
        func pad(_ value: Int32, _ width: Int) -> String {
            let digits = String(value)
            return String(repeating: "0", count: max(0, width - digits.count)) + digits
        }
        return pad(parts.tm_year + 1900, 4) + "-" + pad(parts.tm_mon + 1, 2) + "-" + pad(parts.tm_mday, 2) + "T"
            + pad(parts.tm_hour, 2) + ":" + pad(parts.tm_min, 2) + ":" + pad(parts.tm_sec, 2) + "."
            + pad(Int32(now.tv_nsec / 1_000_000), 3) + "Z"
    }
}
