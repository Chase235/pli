import Darwin
import Foundation
import PliProtocol

/// Reads and writes `state.json` in a folder the caller gives.
///
/// A save replaces the file whole or not at all. ``load(now:)`` never deletes a file it cannot read as state: it moves
/// it aside as `state-corrupt-<UTC time>.json` in the same folder and reports why, and pli starts from defaults.
/// A file that cannot be opened, or moved aside, makes load throw and stays in place, and a save would replace it.
/// The palette only orders ties, so a save bounds it, and leaves it out rather than fail when it would take the
/// file past ``maxFileBytes``.
public struct StateStore: Sendable {
    public static let fileName = "state.json"
    public static let maxFileBytes = 4 << 20

    public let directory: URL
    /// Room values an earlier build saved under other names, old to new (SPEC 11.13).
    public let roomAliases: [String: String]

    public init(directory: URL, roomAliases: [String: String] = [:]) {
        self.directory = directory
        self.roomAliases = roomAliases
    }

    public var file: URL { directory.appending(path: Self.fileName, directoryHint: .notDirectory) }

    public func save(_ state: AppState, now: Date = Date()) throws(StoreError) {
        do {
            try state.validate()
        } catch {
            throw .invalidState(error)
        }
        var state = state
        state.palette = PaletteUse.kept(state.palette, at: Timestamp(now))
        var data = try Self.encode(state)
        if data.count > Self.maxFileBytes, !state.palette.isEmpty {
            state.palette = [:]
            data = try Self.encode(state)
        }
        guard data.count <= Self.maxFileBytes else { throw .tooLarge(bytes: data.count) }
        do {
            try FileManager.default.createDirectory(
                at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        } catch {
            throw .createDirectory(path: directory.path(percentEncoded: false), String(describing: error))
        }
        do {
            try data.write(to: file, options: .atomic)
            // The folder may predate pli's 0700, so the file holds its own owner-only mode.
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path(percentEncoded: false))
        } catch {
            throw .write(path: file.path(percentEncoded: false), String(describing: error))
        }
    }

    public func load(now: Date = Date()) throws(StoreError) -> LoadResult {
        let problem: StateFileProblem
        switch try readFile() {
        case .missing:
            return .fresh
        case .unusable(let reason):
            problem = reason
        case .contents(let data):
            switch Self.decode(data, roomAliases: roomAliases) {
            case .state(let state): return .loaded(state)
            case .unusable(let reason): problem = reason
            }
        }
        return .recovered(movedTo: try moveAside(now: now), problem: problem)
    }

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return encoder
    }()

    private static func encode(_ state: AppState) throws(StoreError) -> Data {
        do {
            return try encoder.encode(state)
        } catch {
            throw .encode(String(describing: error))
        }
    }

    private enum FileRead {
        case missing
        case unusable(StateFileProblem)
        case contents(Data)
    }

    private enum Decoded {
        case state(AppState)
        case unusable(StateFileProblem)
    }

    private struct VersionProbe: Decodable {
        var version: Int
    }

    /// Opens without blocking, so a pipe left in the file's place cannot hang a launch.
    private func readFile() throws(StoreError) -> FileRead {
        let path = file.path(percentEncoded: false)
        let descriptor = open(path, O_RDONLY | O_NONBLOCK | O_CLOEXEC)
        guard descriptor >= 0 else {
            let code = errno
            if code == ENOENT || code == ENOTDIR { return .missing }
            throw .read(path: path, errno: code)
        }
        defer { close(descriptor) }
        var info = stat()
        guard fstat(descriptor, &info) == 0 else { throw .read(path: path, errno: errno) }
        guard info.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG) else { return .unusable(.notAFile) }
        guard info.st_size <= off_t(Self.maxFileBytes) else { return .unusable(.tooLarge(bytes: Int(info.st_size))) }
        var bytes: [UInt8] = []
        bytes.reserveCapacity(max(0, Int(info.st_size)))
        var chunk = [UInt8](repeating: 0, count: 64 * 1024)
        while true {
            let count = chunk.withUnsafeMutableBytes { Darwin.read(descriptor, $0.baseAddress, $0.count) }
            if count < 0 {
                let code = errno
                if code == EINTR { continue }
                throw .read(path: path, errno: code)
            }
            if count == 0 { break }
            bytes.append(contentsOf: chunk[0 ..< count])
            if bytes.count > Self.maxFileBytes { return .unusable(.tooLarge(bytes: bytes.count)) }
        }
        return .contents(Data(bytes))
    }

    private static func decode(_ data: Data, roomAliases: [String: String]) -> Decoded {
        let decoder = JSONDecoder()
        decoder.userInfo[.roomAliases] = roomAliases
        let version: Int
        do {
            version = try decoder.decode(VersionProbe.self, from: data).version
        } catch {
            return .unusable(.undecodable(describe(error)))
        }
        guard version == AppState.version else { return .unusable(.unsupportedVersion(version)) }
        let state: AppState
        do {
            state = try decoder.decode(AppState.self, from: data)
        } catch {
            return .unusable(.undecodable(describe(error)))
        }
        do {
            try state.validate()
        } catch {
            return .unusable(.invalid(error))
        }
        return .state(state)
    }

    private func moveAside(now: Date) throws(StoreError) -> URL {
        let source = file.path(percentEncoded: false)
        let stem = "state-corrupt-" + Self.utcStamp(now)
        for attempt in 1 ... 100 {
            let name = attempt == 1 ? stem + ".json" : stem + "-\(attempt).json"
            let target = directory.appending(path: name, directoryHint: .notDirectory)
            if renamex_np(source, target.path(percentEncoded: false), UInt32(RENAME_EXCL)) == 0 { return target }
            let code = errno
            guard code == EEXIST else { throw .moveAside(path: source, errno: code) }
        }
        throw .moveAside(path: source, errno: EEXIST)
    }

    private static func utcStamp(_ date: Date) -> String {
        let total = Timestamp(date).milliseconds
        var (seconds, milliseconds) = total.quotientAndRemainder(dividingBy: 1000)
        if milliseconds < 0 {
            seconds -= 1
            milliseconds += 1000
        }
        var time = time_t(seconds)
        var parts = tm()
        guard gmtime_r(&time, &parts) != nil else { return String(total) }
        return String(
            format: "%04d%02d%02dT%02d%02d%02d.%03dZ", parts.tm_year + 1900, parts.tm_mon + 1, parts.tm_mday,
            parts.tm_hour, parts.tm_min, parts.tm_sec, Int32(milliseconds))
    }

    private static func describe(_ error: any Error) -> String {
        guard let error = error as? DecodingError else { return String(describing: error) }
        let context: DecodingError.Context
        switch error {
        case .dataCorrupted(let found), .keyNotFound(_, let found), .typeMismatch(_, let found), .valueNotFound(_, let found):
            context = found
        @unknown default:
            return String(describing: error)
        }
        let path = context.codingPath.map(\.stringValue).joined(separator: ".")
        return path.isEmpty ? context.debugDescription : path + ": " + context.debugDescription
    }
}

/// What ``StateStore/load(now:)`` found. A recovered file was moved to `movedTo`, and ``state`` is the defaults.
public enum LoadResult: Hashable, Sendable {
    case fresh
    case loaded(AppState)
    case recovered(movedTo: URL, problem: StateFileProblem)

    public var state: AppState {
        if case .loaded(let state) = self { return state }
        return AppState()
    }
}

public enum StateFileProblem: Hashable, Sendable {
    case notAFile
    case tooLarge(bytes: Int)
    case unsupportedVersion(Int)
    case undecodable(String)
    case invalid(StateError)
}

public enum StoreError: Error, Hashable, Sendable {
    case invalidState(StateError)
    case encode(String)
    case tooLarge(bytes: Int)
    case createDirectory(path: String, String)
    case write(path: String, String)
    case read(path: String, errno: Int32)
    case moveAside(path: String, errno: Int32)
}
