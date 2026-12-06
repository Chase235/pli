import Darwin
import Foundation
import PliClient
import PliProtocol

/// One session's files in the runtime directory: its socket, its info file and its log.
struct RuntimeFiles: Sendable {
    let session: SessionID
    let directory: String
    let socket: String
    let info: String
    let log: String

    init(runtime: RuntimeDirectory, session: SessionID) throws(HelperError) {
        self.session = session
        directory = runtime.path
        do {
            socket = try runtime.socketPath(for: session)
        } catch {
            switch error {
            case .socketPathTooLong(let bytes): throw .socketPathTooLong(bytes: bytes)
            case .relativeRoot(let root): throw .runtimeDirectory(path: root, problem: "not an absolute path")
            }
        }
        info = runtime.infoPath(for: session)
        log = runtime.path + "/" + session.short + ".log"
    }

    /// Makes the directory if it is missing and leaves it at mode 0700. A directory that is a link, belongs to
    /// another user, or is not a directory is refused.
    static func prepareDirectory(_ path: String) throws(HelperError) {
        if mkdir(path, 0o700) != 0, errno != EEXIST {
            throw .runtimeDirectory(path: path, problem: String(cString: strerror(errno)))
        }
        var info = stat()
        guard lstat(path, &info) == 0 else { throw .runtimeDirectory(path: path, problem: String(cString: strerror(errno))) }
        guard info.st_mode & S_IFMT == S_IFDIR else { throw .runtimeDirectory(path: path, problem: "not a directory") }
        guard info.st_uid == geteuid() else { throw .runtimeDirectory(path: path, problem: "owned by another user") }
        if info.st_mode & 0o777 != 0o700, chmod(path, 0o700) != 0 {
            throw .runtimeDirectory(path: path, problem: String(cString: strerror(errno)))
        }
    }

    /// Removes a socket nothing answers on. A socket a live helper answers on is left alone and refused.
    func clearStaleSocket() throws(HelperError) {
        var info = stat()
        guard lstat(socket, &info) == 0 else { return }
        if let fd = try? UnixSocket.connect(path: socket) {
            close(fd)
            throw .alreadyRunning(socket: socket)
        }
        guard unlink(socket) == 0 || errno == ENOENT else { throw .systemCall("unlink(\(socket))", errno: errno) }
    }

    /// A listening socket at mode 0600, non-blocking and close-on-exec. The directory's mode guards the moment
    /// between bind and chmod.
    func listen() throws(HelperError) -> Int32 {
        let fd: Int32
        do {
            fd = try UnixSocket.makeStream(nonblocking: true)
        } catch {
            throw HelperError(error)
        }
        do {
            let bound = try UnixSocket.withAddress(socket) { address, length in bind(fd, address, length) == 0 ? 0 : errno }
            guard bound == 0 else { throw HelperError.systemCall("bind(\(socket))", errno: bound) }
            guard chmod(socket, 0o600) == 0, Darwin.listen(fd, 16) == 0 else {
                let code = errno
                unlink(socket)
                throw HelperError.systemCall("listen(\(socket))", errno: code)
            }
        } catch let error as HelperError {
            close(fd)
            throw error
        } catch {
            close(fd)
            throw HelperError(error as? ClientError ?? .unexpected("bind"))
        }
        return fd
    }

    /// Writes the info file whole, through a private temporary file and a rename.
    func writeInfo(_ helper: HelperInfo) throws(HelperError) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let bytes: [UInt8]
        do {
            bytes = Array(try encoder.encode(helper))
        } catch {
            throw .systemCall("encode(info)", errno: EINVAL)
        }
        let temporary = info + ".\(getpid()).tmp"
        let fd = open(temporary, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { throw .systemCall("open(\(temporary))", errno: errno) }
        let written = bytes.withUnsafeBytes { writeAll(fd, $0) }
        close(fd)
        guard written else {
            let code = errno
            unlink(temporary)
            throw .systemCall("write(\(temporary))", errno: code)
        }
        guard rename(temporary, info) == 0 else {
            let code = errno
            unlink(temporary)
            throw .systemCall("rename(\(info))", errno: code)
        }
    }

    func removeAll() {
        for path in [socket, info, log, log + ".1"] {
            unlink(path)
        }
    }
}

/// Writes every byte to a blocking descriptor, retrying on interruption.
func writeAll(_ fd: Int32, _ bytes: UnsafeRawBufferPointer) -> Bool {
    var rest = bytes[...]
    while !rest.isEmpty {
        let written = write(fd, UnsafeRawBufferPointer(rebasing: rest).baseAddress, rest.count)
        if written > 0 {
            rest = rest.dropFirst(written)
        } else if written < 0, errno == EINTR {
            continue
        } else {
            return false
        }
    }
    return true
}

enum Peer {
    static func isSameUser(_ fd: Int32) -> Bool {
        var uid: uid_t = 0
        var gid: gid_t = 0
        return getpeereid(fd, &uid, &gid) == 0 && allows(uid: uid)
    }

    static func allows(uid: uid_t) -> Bool {
        uid == geteuid()
    }
}
