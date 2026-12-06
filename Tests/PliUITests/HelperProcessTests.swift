import Darwin
import Foundation
import PliProtocol
@testable import PliUI
import Testing

@Suite struct HelperInstallerTests {
    private func makeSource(_ test: TestRuntime, _ contents: String) throws -> URL {
        let url = test.base.appendingPathComponent("bundle-helper-\(UUID().uuidString.prefix(4))")
        try Data(contents.utf8).write(to: url)
        return url
    }

    @Test func copiesTheHelperToAPathNamedForItsContents() throws {
        let test = try TestRuntime()
        let source = try makeSource(test, "#!/bin/sh\necho one\n")
        let installer = HelperInstaller(source: source, directory: test.support.appendingPathComponent("helpers"))
        let installed = try installer.install()
        #expect(installed.lastPathComponent == "pli-helper")
        #expect(installed.deletingLastPathComponent().lastPathComponent == (try HelperInstaller.buildID(of: source)))
        #expect(try Data(contentsOf: installed) == Data(contentsOf: source))
        let mode = try FileManager.default.attributesOfItem(atPath: installed.path)[.posixPermissions] as? Int
        #expect(mode == 0o755)
    }

    @Test func aSecondInstallReusesTheCopy() throws {
        let test = try TestRuntime()
        let source = try makeSource(test, "#!/bin/sh\necho one\n")
        let installer = HelperInstaller(source: source, directory: test.support.appendingPathComponent("helpers"))
        let first = try installer.install()
        let inode = try FileManager.default.attributesOfItem(atPath: first.path)[.systemFileNumber] as? Int
        let second = try installer.install()
        #expect(first == second)
        #expect(try FileManager.default.attributesOfItem(atPath: second.path)[.systemFileNumber] as? Int == inode)
    }

    @Test func aRebuiltHelperGetsItsOwnFolderAndTheOldOneStays() throws {
        let test = try TestRuntime()
        let helpers = test.support.appendingPathComponent("helpers")
        let old = try HelperInstaller(source: makeSource(test, "old"), directory: helpers).install()
        let new = try HelperInstaller(source: makeSource(test, "new"), directory: helpers).install()
        #expect(old != new)
        #expect(FileManager.default.fileExists(atPath: old.path))
        #expect(FileManager.default.fileExists(atPath: new.path))
    }

    @Test func aMissingHelperIsReported() throws {
        let test = try TestRuntime()
        let installer = HelperInstaller(source: test.base.appendingPathComponent("nothing"), directory: test.support)
        #expect(throws: InstallError.self) { try installer.install() }
    }

    @Test func somethingElseInTheHelpersPlaceIsReplacedNotRun() throws {
        let test = try TestRuntime()
        let source = try makeSource(test, "real")
        let helpers = test.support.appendingPathComponent("helpers")
        let target = helpers.appendingPathComponent(try HelperInstaller.buildID(of: source)).appendingPathComponent("pli-helper")
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("truncated".utf8).write(to: target)
        let installed = try HelperInstaller(source: source, directory: helpers).install()
        #expect(try Data(contentsOf: installed) == Data("real".utf8))
    }

    @Test func buildIDsFollowContents() throws {
        let test = try TestRuntime()
        let a = try makeSource(test, "same")
        let b = try makeSource(test, "same")
        let c = try makeSource(test, "other")
        #expect(try HelperInstaller.buildID(of: a) == HelperInstaller.buildID(of: b))
        #expect(try HelperInstaller.buildID(of: a) != HelperInstaller.buildID(of: c))
        #expect(try HelperInstaller.buildID(of: a).count == 16)
    }
}

@Suite struct HelperProcessTests {
    private let queue = DispatchQueue(label: "pli.test.spawn")

    private func script(_ test: TestRuntime, _ body: String) throws -> String {
        let url = test.base.appendingPathComponent("helper-\(UUID().uuidString.prefix(6)).sh")
        try Data(("#!/bin/sh\n" + body + "\n").utf8).write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        return url.path
    }

    private func spec(environment: [String: String] = [:]) throws -> LaunchSpec {
        LaunchSpec(
            session: SessionID(), kind: .shell, worktree: "/tmp", size: try gridSize(80, 24), scrollbackBytes: 1 << 20,
            environment: environment.merging(["PATH": "/usr/bin:/bin"]) { a, _ in a })
    }

    @Test func theHelperReadsItsSpecAndClosingStandardOutputMeansReady() async throws {
        let test = try TestRuntime()
        let out = test.base.appendingPathComponent("spec.json").path
        let executable = try script(test, "cat > '\(out)'\nexec 1>&-\nsleep 1")
        let spec = try spec()
        let events = Recorder<HelperProcess.Event>()
        let process = try HelperProcess.spawn(executable: executable, spec: spec, queue: queue) { events.append($0) }
        #expect(await eventually { events.all.contains(.ready) })
        let written = try Data(contentsOf: URL(fileURLWithPath: out))
        #expect(try LaunchSpec(json: Array(written)) == spec)
        #expect(getsid(process.pid) == process.pid)
        kill(process.pid, SIGTERM)
        #expect(await eventually { events.all.contains(.exited(.signal(SIGTERM))) })
    }

    @Test func theSessionsEnvironmentReachesTheHelperOnlyInItsSpec() async throws {
        let test = try TestRuntime()
        let out = test.base.appendingPathComponent("process.txt").path
        let executable = try script(test, "/usr/bin/env > '\(out)'\necho \"arguments=$#\" >> '\(out)'\nexec 1>&-")
        let events = Recorder<HelperProcess.Event>()
        _ = try HelperProcess.spawn(
            executable: executable, spec: try spec(environment: ["PLI_TEST_SECRET": "from-the-spec"]), queue: queue
        ) { events.append($0) }
        #expect(await eventually { events.all.contains(.exited(.code(0))) })
        let seen = try String(contentsOfFile: out, encoding: .utf8)
        #expect(!seen.contains("PLI_TEST_SECRET"), "\(seen)")
        #expect(!seen.contains("/usr/bin:/bin"), "\(seen)")
        #expect(seen.hasSuffix("arguments=0\n"), "\(seen)")
    }

    @Test func theHelperInheritsOnlyItsStandardStreams() async throws {
        let test = try TestRuntime()
        let out = test.base.appendingPathComponent("fds.txt").path
        let null = open("/dev/null", O_RDONLY)
        let stray = fcntl(null, F_DUPFD, 40)
        close(null)
        defer { close(stray) }
        let executable = try script(test, ": > '\(out)'\nfor fd in 3 4 5 6 7 8 9 \(stray); do if [ -e /dev/fd/$fd ]; then echo $fd >> '\(out)'; fi; done\nexec 1>&-")
        let events = Recorder<HelperProcess.Event>()
        _ = try HelperProcess.spawn(executable: executable, spec: try spec(), queue: queue) { events.append($0) }
        #expect(await eventually { events.all.contains(.exited(.code(0))) })
        let listed = try String(contentsOfFile: out, encoding: .utf8)
        #expect(listed.isEmpty, "inherited: \(listed)")
    }

    @Test func anExitBeforeReadyIsSeenAsBoth() async throws {
        let test = try TestRuntime()
        let executable = try script(test, "exit 3")
        let events = Recorder<HelperProcess.Event>()
        _ = try HelperProcess.spawn(executable: executable, spec: try spec(), queue: queue) { events.append($0) }
        #expect(await eventually { events.all.contains(.exited(.code(3))) && events.all.contains(.ready) })
    }

    @Test func aSpecLargerThanAPipeStillArrivesWhole() async throws {
        let test = try TestRuntime()
        let out = test.base.appendingPathComponent("big.json").path
        let executable = try script(test, "sleep 0.2\ncat > '\(out)'\nexec 1>&-")
        let spec = try spec(environment: ["BIG": String(repeating: "y", count: 300 << 10)])
        let events = Recorder<HelperProcess.Event>()
        _ = try HelperProcess.spawn(executable: executable, spec: spec, queue: queue) { events.append($0) }
        #expect(await eventually { events.all.contains(.ready) })
        #expect(try LaunchSpec(json: Array(Data(contentsOf: URL(fileURLWithPath: out)))) == spec)
    }

    @Test func aMissingExecutableFailsToSpawn() throws {
        let test = try TestRuntime()
        #expect(throws: SpawnError.spawn(ENOENT)) {
            try HelperProcess.spawn(executable: test.base.path + "/none", spec: try spec(), queue: queue) { _ in }
        }
    }

    @Test func anInvalidSpecIsRefusedBeforeAnythingRuns() throws {
        var bad = try spec()
        bad.worktree = "relative"
        #expect(throws: SpawnError.spec(.relativeWorktree("relative"))) {
            try HelperProcess.spawn(executable: "/bin/sh", spec: bad, queue: queue) { _ in }
        }
    }
}
