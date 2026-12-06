import Darwin
import Foundation
import PliProtocol
import PliSpawn
import Testing
@testable import PliHelperCore

/// The arguments of a running process, which any process on the Mac can read the way `ps` does.
func processArguments(_ pid: pid_t) -> [String] {
    var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
    var size = 0
    guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 4 else { return [] }
    var buffer = [UInt8](repeating: 0, count: size)
    guard sysctl(&mib, 3, &buffer, &size, nil, 0) == 0 else { return [] }
    let count = Int(buffer.withUnsafeBytes { $0.load(as: Int32.self) })
    var fields = buffer[4 ..< size].split(separator: 0, omittingEmptySubsequences: true).makeIterator()
    _ = fields.next()
    var arguments: [String] = []
    while arguments.count < count, let field = fields.next() {
        arguments.append(String(decoding: field, as: UTF8.self))
    }
    return arguments
}

private func helperStatus(stdin text: String?, arguments: [String] = []) throws -> (status: Int32?, output: String) {
    let home = try TestPaths.scratch("spec")
    defer { TestPaths.remove(home) }
    let program = try ChildProgram(
        ChildProgram.products + "/pli-helper", arguments, environment: RunningHelper.environment(home: home), newSession: true)
    if let text { program.write(text) }
    program.closeInput()
    let status = program.wait()
    program.read(until: { _ in false }, timeout: 0.2)
    return (status, program.text)
}

@Suite(.serialized, .timeLimit(.minutes(2))) struct SpecInputTests {
    @Test func theBuiltHelperTakesItsSpecFromStandardInputAndNothingFromItsArguments() throws {
        let home = try TestPaths.scratch("spec")
        defer { TestPaths.remove(home) }
        let helper = try BuiltHelper(home: home)
        #expect(helper.program.readToEnd(), "the helper never closed its standard output: \(helper.program.text)")
        #expect(processArguments(helper.pid) == [ChildProgram.products + "/pli-helper"])
        let client = try helper.connect(role: .interactive)
        try client.attach()
        try client.type("echo in-$((5+6))\n")
        #expect(try client.pump(untilText: "in-11"))
        try client.send(.close)
        #expect(helper.program.wait().map(exitCode) == 0)
    }

    @Test func theSpecsEnvironmentIsTheSessionsAndTheHelpersOwnStaysOut() throws {
        let home = try TestPaths.scratch("spec")
        defer { TestPaths.remove(home) }
        let session = RunningHelper.environment(home: home).merging(["PLI_SPEC_MARK": "from-the-spec"]) { $1 }
        let spec = LaunchSpec(session: SessionID(), kind: .shell, worktree: home, size: .standard, environment: session)
        let program = try ChildProgram(
            ChildProgram.products + "/pli-helper", [], environment: ["PLI_SPEC_MARK": "from-the-helper", "TMPDIR": "/nonexistent"],
            newSession: true)
        program.write(try spec.encoded())
        program.closeInput()
        #expect(program.readToEnd(), "\(program.text)")
        let client = try TestClient(path: try TestPaths.runtime.socketPath(for: spec.session), role: .interactive)
        try client.attach()
        try client.type("echo \"mark=$PLI_SPEC_MARK term=$TERM_PROGRAM\"\n")
        #expect(try client.pump(untilText: "mark=from-the-spec term=pli"), "\(client.text)")
        try client.send(.close)
        #expect(program.wait().map(exitCode) == 0)
    }

    @Test func aSpecWithoutAnEnvironmentStartsFromTheHelpersOwn() throws {
        let home = try TestPaths.scratch("spec")
        defer { TestPaths.remove(home) }
        let spec = LaunchSpec(session: SessionID(), kind: .shell, worktree: home, size: .standard)
        let own = RunningHelper.environment(home: home).merging(["PLI_SPEC_MARK": "from-the-helper"]) { $1 }
        let program = try ChildProgram(ChildProgram.products + "/pli-helper", [], environment: own, newSession: true)
        program.write(try spec.encoded())
        program.closeInput()
        #expect(program.readToEnd(), "\(program.text)")
        let client = try TestClient(path: try TestPaths.runtime.socketPath(for: spec.session), role: .interactive)
        try client.attach()
        try client.type("echo \"mark=$PLI_SPEC_MARK\"\n")
        #expect(try client.pump(untilText: "mark=from-the-helper"), "\(client.text)")
        try client.send(.close)
        #expect(program.wait().map(exitCode) == 0)
    }

    @Test func aSpecInAnArgumentIsRefusedBeforeAnythingStarts() throws {
        let spec = LaunchSpec(session: SessionID(), kind: .shell, worktree: "/tmp", size: .standard)
        let result = try helperStatus(stdin: nil, arguments: [try spec.encoded()])
        #expect(result.status.flatMap(exitCode) == 64)
        #expect(result.output.contains("standard input"), "\(result.output)")
        #expect(!FileManager.default.fileExists(atPath: try TestPaths.runtime.socketPath(for: spec.session)))
    }

    @Test func standardInputThatIsNotASpecSaysSo() throws {
        let garbage = try helperStatus(stdin: "this is not a launch spec")
        #expect(garbage.status.flatMap(exitCode) == 65)
        #expect(garbage.output == "pli-helper: invalid launch spec: not JSON\n")
        let empty = try helperStatus(stdin: nil)
        #expect(empty.status.flatMap(exitCode) == 66)
        #expect(empty.output == "pli-helper: standard input held no launch spec\n")
    }

    @Test func versionStillAnswersFromItsArgument() throws {
        let result = try helperStatus(stdin: nil, arguments: ["--version"])
        #expect(result.status.flatMap(exitCode) == 0)
        #expect(result.output == "pli-helper \(Release.version)\n")
    }
}

@Suite struct SpecReadingTests {
    private func file(holding bytes: [UInt8]) throws -> Int32 {
        let scratch = try TestPaths.scratch("spec-file")
        let path = scratch + "/spec.json"
        try Data(bytes).write(to: URL(fileURLWithPath: path))
        let fd = open(path, O_RDONLY)
        TestPaths.remove(scratch)
        try #require(fd >= 0)
        return fd
    }

    @Test func readsASpecToTheEndOfItsInput() throws {
        let spec = LaunchSpec(session: SessionID(), kind: .shell, worktree: "/tmp", size: .standard, name: "leaf")
        let fd = try file(holding: Array(try spec.encoded().utf8))
        defer { close(fd) }
        #expect(try HelperMain.readSpec(from: fd) == spec)
    }

    @Test func namesEachWayInputFailsToBeASpec() throws {
        let empty = try file(holding: [])
        defer { close(empty) }
        #expect(throws: HelperError.noSpec) { try HelperMain.readSpec(from: empty) }
        let text = try file(holding: Array("{\"session\":".utf8))
        defer { close(text) }
        #expect(throws: HelperError.invalidSpec(.undecodable("not JSON"))) { try HelperMain.readSpec(from: text) }
        let huge = try file(holding: [UInt8](repeating: 0x20, count: LaunchSpec.maxBytes + 1))
        defer { close(huge) }
        #expect(throws: HelperError.invalidSpec(.tooLarge(bytes: LaunchSpec.maxBytes + 1))) { try HelperMain.readSpec(from: huge) }
    }

    @Test func aTerminalOnStandardInputIsAUsageErrorAndIsNotRead() throws {
        // The same open the spawn makes, so a race on macOS 27 that asks for it again does not fail the test.
        let master = pli_open_master()
        try #require(master >= 0)
        defer { close(master) }
        try #require(grantpt(master) == 0 && unlockpt(master) == 0)
        let terminal = open(String(cString: ptsname(master)), O_RDWR | O_NOCTTY)
        try #require(terminal >= 0)
        defer { close(terminal) }
        #expect {
            try HelperMain.readSpec(from: terminal)
        } throws: { error in
            guard case HelperError.usage(let text) = error else { return false }
            return text.contains("standard input is a terminal")
        }
    }
}
