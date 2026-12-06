import Darwin
import Foundation
import PliProtocol

enum TestPaths {
    static let packageRoot: String = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .path

    /// Sockets must fit `sun_path`, so the runtime folder sits as high in the package as it can. A checkout too deep
    /// for that falls back to a folder named for tests under the user's temporary directory, never the live `pli`.
    static let runtimeBase: String = {
        let local = packageRoot + "/.build/r"
        if let probe = try? RuntimeDirectory(temporaryDirectory: local), (try? probe.socketPath(for: SessionID())) != nil {
            return local
        }
        return RuntimeDirectory.default(environment: ProcessInfo.processInfo.environment).path + "-tests"
    }()

    /// The base stands in for TMPDIR, which always exists, so it is made here. It is absolute either way.
    static var runtime: RuntimeDirectory {
        try? FileManager.default.createDirectory(atPath: runtimeBase, withIntermediateDirectories: true)
        return try! RuntimeDirectory(temporaryDirectory: runtimeBase)
    }

    /// A new empty folder for one test's files. Its path may be long, because no socket is bound in it.
    static func scratch(_ label: String = "t") throws -> String {
        let path = packageRoot + "/.build/pli-tests/\(label)-\(UUID().uuidString.prefix(8))"
        try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        return realpath(path)
    }

    static func remove(_ path: String) {
        try? FileManager.default.removeItem(atPath: path)
    }

    static func realpath(_ path: String) -> String {
        guard let resolved = Darwin.realpath(path, nil) else { return path }
        defer { free(resolved) }
        return String(cString: resolved)
    }

    static func writeScript(_ path: String, _ body: String) throws {
        try body.write(toFile: path, atomically: true, encoding: .utf8)
        guard chmod(path, 0o755) == 0 else { throw POSIXError(.EPERM) }
    }
}
