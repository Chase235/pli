import Darwin
import Foundation
import PliProtocol
import Testing

/// The products folder beside the test bundle, which holds the built `pli-helper`.
enum BuiltProducts {
    static let directory: URL = {
        for bundle in Bundle.allBundles where bundle.bundlePath.hasSuffix(".xctest") {
            return bundle.bundleURL.deletingLastPathComponent()
        }
        return URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().appending(path: ".build/debug")
    }()

    static func helper() throws -> URL {
        let url = directory.appending(path: "pli-helper")
        try #require(FileManager.default.isExecutableFile(atPath: url.path), "build the products first: \(url.path)")
        return url
    }
}

/// A home for a login /bin/sh whose `.profile` sets a plain prompt, so the session shows nothing of the machine
/// and never reads the owner's own profile.
func shellHome(_ test: TestRuntime) throws -> String {
    let home = test.base.appendingPathComponent("home", isDirectory: true)
    try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
    try Data("PS1='$ '\nexport PS1\n".utf8).write(to: home.appendingPathComponent(".profile"))
    return home.path
}

/// The environment a test session starts from: no profile of the owner's and a PATH with no `claude` on it.
func shellEnvironment(home: String) -> [String: String] {
    ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "HOME": home, "SHELL": "/bin/sh", "LANG": "en_US.UTF-8"]
}

/// Every helper whose info file is in the folder, by pid.
func helperPIDs(in runtime: RuntimeDirectory) -> [pid_t] {
    let names = (try? FileManager.default.contentsOfDirectory(atPath: runtime.path)) ?? []
    return names.filter { $0.hasSuffix(".json") }.compactMap { name in
        guard let data = FileManager.default.contents(atPath: runtime.path + "/" + name),
              let info = try? JSONDecoder().decode(HelperInfo.self, from: data)
        else { return nil }
        return info.pid
    }
}

/// The live helpers a test's app started, found by the folder their installed binary runs from, so helpers of
/// other tests running beside it never count.
func launchedHelpers(_ test: TestRuntime) -> [pid_t] {
    var children = [pid_t](repeating: 0, count: 2048)
    let count = proc_listchildpids(getpid(), &children, Int32(children.count * MemoryLayout<pid_t>.stride))
    guard count > 0 else { return [] }
    let folder = test.base.lastPathComponent
    return children.prefix(Int(count)).filter { pid in
        var path = [UInt8](repeating: 0, count: 4 * Int(MAXPATHLEN))
        let length = Int(proc_pidpath(pid, &path, UInt32(path.count)))
        guard length > 0 else { return false }
        return String(decoding: path.prefix(length), as: UTF8.self).contains("/" + folder + "/") && isRunning(pid)
    }
}

/// A process that has exited but is not yet reaped still answers `kill(pid, 0)`, so its state is read instead.
func isRunning(_ pid: pid_t) -> Bool {
    var info = kinfo_proc()
    var size = MemoryLayout<kinfo_proc>.stride
    var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
    guard sysctl(&mib, 4, &info, &size, nil, 0) == 0, size > 0 else { return false }
    return info.kp_proc.p_stat != SZOMB
}

/// Ends every helper still listed in a test's runtime folder, so a test that fails leaves no session behind.
func endHelpers(in runtime: RuntimeDirectory) {
    let pids = helperPIDs(in: runtime)
    for pid in pids { kill(pid, SIGTERM) }
    let deadline = Date().addingTimeInterval(5)
    while pids.contains(where: isRunning), Date() < deadline { usleep(20_000) }
    for pid in pids where isRunning(pid) { kill(pid, SIGKILL) }
}

/// A plain interactive client that writes one large Input and never waits for its acknowledgment, which fills a
/// helper's input queue while the program reads nothing.
final class FloodingClient {
    let fd: Int32

    init(socket path: String) throws {
        fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw POSIXError(.EMFILE) }
        var on: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: Array(path.utf8)) }
        let connected = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard connected == 0 else {
            close(fd)
            throw POSIXError(.ECONNREFUSED)
        }
    }

    deinit {
        close(fd)
    }

    /// Sends `bytes` and then a small Input that the full queue must refuse, and returns once that refusal arrives,
    /// which shows the helper holds the flood.
    func flood(_ bytes: [UInt8], timeout: Double = 10) throws -> Bool {
        var encoder = FrameEncoder()
        try encoder.encode(.hello(Hello(build: "pli test", capabilities: [], role: .interactive)))
        try encoder.encodeInput(sequence: 1, bytes: bytes)
        try encoder.encodeInput(sequence: 2, bytes: [UInt8](repeating: UInt8(ascii: "a"), count: 64 << 10))
        while encoder.pendingCount > 0 {
            let written = encoder.pending.withUnsafeBytes { write(fd, $0.baseAddress, $0.count) }
            guard written > 0 else { throw POSIXError(.EIO) }
            encoder.consume(written)
        }
        var decoder = FrameDecoder()
        var buffer = [UInt8](repeating: 0, count: 4096)
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            var entry = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            guard poll(&entry, 1, 50) > 0 else { continue }
            let count = read(fd, &buffer, buffer.count)
            guard count > 0 else { return false }
            decoder.append(buffer[0 ..< count])
            while let frame = try decoder.next() {
                if case .refused(let refused) = try? Message(decoding: frame), refused.reason == .busy { return true }
            }
        }
        return false
    }
}
