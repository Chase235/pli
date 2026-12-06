import Darwin

/// The folder that holds every helper's socket and info file: `pli` under the user's temporary directory,
/// with `<short-id>.sock` and `<short-id>.json` for each session.
public struct RuntimeDirectory: Hashable, Sendable {
    public static let name = "pli"
    /// `sun_path` holds 104 bytes on macOS, its terminating zero included (`sys/un.h`).
    public static let maxSocketPathBytes = 103

    public let path: String

    /// `TMPDIR` when it is an absolute path, otherwise the per-user temporary directory macOS assigns.
    public static func `default`(environment: [String: String]) -> RuntimeDirectory {
        if let temporary = environment["TMPDIR"], let runtime = try? RuntimeDirectory(temporaryDirectory: temporary) {
            return runtime
        }
        return RuntimeDirectory(absolute: userTemporaryDirectory() ?? "/tmp")
    }

    private static func userTemporaryDirectory() -> String? {
        let size = confstr(_CS_DARWIN_USER_TEMP_DIR, nil, 0)
        guard size > 1 else { return nil }
        var buffer = [CChar](repeating: 0, count: size)
        guard confstr(_CS_DARWIN_USER_TEMP_DIR, &buffer, size) == size else { return nil }
        let path = String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
        return path.hasPrefix("/") ? path : nil
    }

    public init(temporaryDirectory: String) throws(PathError) {
        guard temporaryDirectory.hasPrefix("/") else { throw .relativeRoot(temporaryDirectory) }
        self.init(absolute: temporaryDirectory)
    }

    private init(absolute temporaryDirectory: String) {
        var base = Substring(temporaryDirectory)
        while base.count > 1, base.hasSuffix("/") {
            base = base.dropLast()
        }
        path = (base == "/" ? "" : String(base)) + "/" + Self.name
    }

    public func socketPath(for session: SessionID) throws(PathError) -> String {
        let socket = path + "/" + session.short + ".sock"
        let bytes = socket.utf8.count
        guard bytes <= Self.maxSocketPathBytes else { throw .socketPathTooLong(bytes: bytes) }
        return socket
    }

    public func infoPath(for session: SessionID) -> String {
        path + "/" + session.short + ".json"
    }
}

/// `relativeRoot` is a temporary directory that is not absolute. A folder under it would resolve against each
/// process's own working directory, so a helper and its clients would look in different places.
public enum PathError: Error, Hashable, Sendable {
    case socketPathTooLong(bytes: Int)
    case relativeRoot(String)
}

/// What a helper writes beside its socket, so a client can list sessions before it connects.
/// `version` is the protocol major the helper speaks.
public struct HelperInfo: Codable, Hashable, Sendable {
    public var pid: Int32
    public var version: UInt16
    public var build: String
    public var session: SessionID
    public var kind: SessionKind
    public var worktree: String
    public var started: Timestamp

    public init(
        pid: Int32, version: UInt16, build: String, session: SessionID, kind: SessionKind, worktree: String,
        started: Timestamp
    ) {
        self.pid = pid
        self.version = version
        self.build = build
        self.session = session
        self.kind = kind
        self.worktree = worktree
        self.started = started
    }
}
