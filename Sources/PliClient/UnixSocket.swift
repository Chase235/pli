import Darwin
import PliProtocol

public enum ClientError: Error, Hashable, Sendable {
    case socketPathTooLong(bytes: Int)
    case connect(path: String, errno: Int32)
    case systemCall(String, errno: Int32)
    case timedOut
    /// The helper closed the connection.
    case closed
    case frame(FrameError)
    case encode(EncodeError)
    case versionMismatch(local: UInt16, remote: UInt16)
    case unexpected(String)
}

extension ClientError: CustomStringConvertible {
    public var description: String {
        switch self {
        case .socketPathTooLong(let bytes): "the socket path is \(bytes) bytes, over the \(RuntimeDirectory.maxSocketPathBytes) a socket allows"
        case .connect(let path, let code): "cannot connect to \(path): \(String(cString: strerror(code)))"
        case .systemCall(let call, let code): "\(call) failed: \(String(cString: strerror(code)))"
        case .timedOut: "the helper did not answer in time"
        case .closed: "the helper closed the connection"
        case .frame(let error): "the helper's stream is unreadable: \(error)"
        case .encode(let error): "a message could not be encoded: \(error)"
        case .versionMismatch(let local, let remote): "protocol \(remote) does not match \(local)"
        case .unexpected(let what): what
        }
    }
}

public enum UnixSocket {
    public static func withAddress<Result>(
        _ path: String, _ body: (UnsafePointer<sockaddr>, socklen_t) -> Result
    ) throws(ClientError) -> Result {
        var address = sockaddr_un()
        let bytes = Array(path.utf8)
        let room = MemoryLayout.size(ofValue: address.sun_path)
        guard !bytes.isEmpty, bytes.count < room, !bytes.contains(0) else { throw .socketPathTooLong(bytes: bytes.count) }
        address.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &address.sun_path) { raw in
            raw.copyBytes(from: bytes)
            raw[bytes.count] = 0
        }
        address.sun_len = UInt8(MemoryLayout<sockaddr_un>.offset(of: \.sun_path).map { $0 + bytes.count + 1 } ?? 0)
        let length = socklen_t(address.sun_len)
        return withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { body($0, length) }
        }
    }

    /// A new stream socket that is close-on-exec, raises no SIGPIPE, and is non-blocking when asked.
    public static func makeStream(nonblocking: Bool) throws(ClientError) -> Int32 {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw .systemCall("socket", errno: errno) }
        do {
            try configure(fd, nonblocking: nonblocking)
        } catch {
            close(fd)
            throw error
        }
        return fd
    }

    public static func configure(_ fd: Int32, nonblocking: Bool, bufferBytes: Int32 = 256 << 10) throws(ClientError) {
        guard fcntl(fd, F_SETFD, FD_CLOEXEC) == 0 else { throw .systemCall("fcntl(FD_CLOEXEC)", errno: errno) }
        var on: Int32 = 1
        guard setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size)) == 0 else {
            throw .systemCall("setsockopt(SO_NOSIGPIPE)", errno: errno)
        }
        // macOS gives a local stream socket 8 KiB each way, so bulk output would wake the helper every 8 KiB.
        var size = bufferBytes
        _ = setsockopt(fd, SOL_SOCKET, SO_SNDBUF, &size, socklen_t(MemoryLayout<Int32>.size))
        _ = setsockopt(fd, SOL_SOCKET, SO_RCVBUF, &size, socklen_t(MemoryLayout<Int32>.size))
        if nonblocking {
            let flags = fcntl(fd, F_GETFL)
            guard flags >= 0, fcntl(fd, F_SETFL, flags | O_NONBLOCK) == 0 else { throw .systemCall("fcntl(O_NONBLOCK)", errno: errno) }
        }
    }

    /// Connects to the socket at `path`. The returned descriptor is non-blocking.
    public static func connect(path: String) throws(ClientError) -> Int32 {
        let fd = try makeStream(nonblocking: false)
        let result = try withAddress(path) { address, length in
            var outcome: Int32
            repeat { outcome = Darwin.connect(fd, address, length) } while outcome != 0 && errno == EINTR
            return outcome == 0 ? 0 : errno
        }
        guard result == 0 else {
            close(fd)
            throw .connect(path: path, errno: result)
        }
        let flags = fcntl(fd, F_GETFL)
        guard flags >= 0, fcntl(fd, F_SETFL, flags | O_NONBLOCK) == 0 else {
            let code = errno
            close(fd)
            throw .systemCall("fcntl(O_NONBLOCK)", errno: code)
        }
        return fd
    }
}
