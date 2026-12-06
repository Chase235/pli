import Darwin
import Foundation
import PliClient
import PliProtocol
import Testing
@testable import PliHelperCore

private func mode(_ path: String) -> mode_t? {
    var info = stat()
    return lstat(path, &info) == 0 ? info.st_mode : nil
}

@Suite struct RuntimeDirectoryPreparationTests {
    @Test func createsTheDirectoryPrivate() throws {
        let scratch = try TestPaths.scratch("dir")
        defer { TestPaths.remove(scratch) }
        let path = scratch + "/pli"
        try RuntimeFiles.prepareDirectory(path)
        #expect(mode(path).map { $0 & S_IFMT } == S_IFDIR)
        #expect(mode(path).map { $0 & 0o777 } == 0o700)
        try RuntimeFiles.prepareDirectory(path)
    }

    @Test func tightensALooseDirectoryItOwns() throws {
        let scratch = try TestPaths.scratch("dir")
        defer { TestPaths.remove(scratch) }
        let path = scratch + "/pli"
        try #require(mkdir(path, 0o755) == 0)
        try RuntimeFiles.prepareDirectory(path)
        #expect(mode(path).map { $0 & 0o777 } == 0o700)
    }

    @Test func refusesAFileOrALinkInItsPlace() throws {
        let scratch = try TestPaths.scratch("dir")
        defer { TestPaths.remove(scratch) }
        let file = scratch + "/file"
        try "x".write(toFile: file, atomically: true, encoding: .utf8)
        #expect(throws: HelperError.self) { try RuntimeFiles.prepareDirectory(file) }
        let link = scratch + "/link"
        try #require(mkdir(scratch + "/target", 0o700) == 0)
        try #require(symlink(scratch + "/target", link) == 0)
        #expect(throws: HelperError.self) { try RuntimeFiles.prepareDirectory(link) }
    }
}

@Suite struct RuntimeFilesTests {
    private func files() throws -> RuntimeFiles {
        let files = try RuntimeFiles(runtime: TestPaths.runtime, session: SessionID())
        try RuntimeFiles.prepareDirectory(files.directory)
        return files
    }

    /// A relative root once came out as a socket path of 0 bytes, which points anyone reading it the wrong way.
    @Test func aRelativeRootIsNotReportedAsALongSocketPath() {
        #expect(throws: PathError.relativeRoot("relative")) {
            try RuntimeFiles(runtime: RuntimeDirectory(temporaryDirectory: "relative"), session: SessionID())
        }
    }

    @Test func theSocketIsPrivateAndListening() throws {
        let files = try files()
        let listener = try files.listen()
        defer {
            close(listener)
            files.removeAll()
        }
        #expect(mode(files.socket).map { $0 & S_IFMT } == S_IFSOCK)
        #expect(mode(files.socket).map { $0 & 0o777 } == 0o600)
        let client = try UnixSocket.connect(path: files.socket)
        close(client)
        #expect(fcntl(listener, F_GETFD) & FD_CLOEXEC != 0)
        #expect(fcntl(listener, F_GETFL) & O_NONBLOCK != 0)
    }

    @Test func aStaleSocketIsCleared() throws {
        let files = try files()
        defer { files.removeAll() }
        // Bound and never listening, so a test forking elsewhere cannot keep it answering.
        let fd = try UnixSocket.makeStream(nonblocking: false)
        let bound = try UnixSocket.withAddress(files.socket) { bind(fd, $0, $1) }
        close(fd)
        try #require(bound == 0)
        #expect(mode(files.socket) != nil)
        try files.clearStaleSocket()
        #expect(mode(files.socket) == nil)
    }

    @Test func aLiveHelperKeepsItsSocket() throws {
        let files = try files()
        let listener = try files.listen()
        defer {
            close(listener)
            files.removeAll()
        }
        #expect(throws: HelperError.alreadyRunning(socket: files.socket)) { try files.clearStaleSocket() }
        #expect(mode(files.socket) != nil)
    }

    @Test func theInfoFileIsWrittenWholeAndPrivate() throws {
        let files = try files()
        defer { files.removeAll() }
        let info = HelperInfo(
            pid: getpid(), version: Wire.major, build: "pli-helper test", session: files.session, kind: .shell,
            worktree: "/tmp/a b", started: Timestamp(milliseconds: 5))
        try files.writeInfo(info)
        #expect(mode(files.info).map { $0 & 0o777 } == 0o600)
        let decoded = try JSONDecoder().decode(HelperInfo.self, from: Data(contentsOf: URL(fileURLWithPath: files.info)))
        #expect(decoded == info)
        let leftovers = try FileManager.default.contentsOfDirectory(atPath: files.directory).filter { $0.hasPrefix(files.session.short) && $0.contains("tmp") }
        #expect(leftovers.isEmpty)
    }

    @Test func removeAllLeavesNothingOfTheSession() throws {
        let files = try files()
        let listener = try files.listen()
        close(listener)
        try files.writeInfo(HelperInfo(
            pid: 1, version: 1, build: "", session: files.session, kind: .shell, worktree: "/", started: Timestamp(milliseconds: 0)))
        let log = try HelperLog(path: files.log, limit: 1024)
        log.write("hello")
        files.removeAll()
        for path in [files.socket, files.info, files.log, files.log + ".1"] {
            #expect(mode(path) == nil, "\(path)")
        }
    }
}

@Suite struct HelperLogTests {
    @Test func staysWithinTwiceItsLimit() throws {
        let scratch = try TestPaths.scratch("log")
        defer { TestPaths.remove(scratch) }
        let path = scratch + "/a.log"
        let log = try HelperLog(path: path, limit: 4096)
        for index in 0 ..< 2_000 {
            log.write("line \(index) with some words to fill the log")
        }
        let current = try #require(FileManager.default.attributesOfItem(atPath: path)[.size] as? Int)
        let rotated = try #require(FileManager.default.attributesOfItem(atPath: path + ".1")[.size] as? Int)
        #expect(current <= 4096 + 200)
        #expect(rotated <= 4096 + 200)
        #expect(mode(path).map { $0 & 0o777 } == 0o600)
        let text = try String(contentsOfFile: path + ".1", encoding: .utf8) + String(contentsOfFile: path, encoding: .utf8)
        #expect(text.contains("line 1999"))
        #expect(!text.contains("line 0 "))
    }

    @Test func linesCarryAUTCTime() throws {
        let scratch = try TestPaths.scratch("log")
        defer { TestPaths.remove(scratch) }
        let log = try HelperLog(path: scratch + "/b.log", limit: 4096)
        log.write("started")
        let text = try String(contentsOfFile: scratch + "/b.log", encoding: .utf8)
        #expect(text.range(of: #"^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d\.\d{3}Z started\n$"#, options: .regularExpression) != nil)
    }
}

@Suite struct PeerTests {
    @Test func aSocketPairPeerIsThisUser() throws {
        var pair: [Int32] = [-1, -1]
        try #require(socketpair(AF_UNIX, SOCK_STREAM, 0, &pair) == 0)
        defer { pair.forEach { close($0) } }
        #expect(Peer.isSameUser(pair[0]))
    }

    @Test func onlyTheSameUserIsAllowed() {
        #expect(Peer.allows(uid: geteuid()))
        #expect(!Peer.allows(uid: geteuid() &+ 1))
    }
}
