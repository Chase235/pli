import Darwin
import Foundation
import PliClient
import PliProtocol
import Testing
@testable import PliHelperCore

/// A helper started from the built `pli-helper`, the way the app starts one.
final class BuiltHelper {
    let spec: LaunchSpec
    let program: ChildProgram
    let socket: String
    let info: String
    let environment: [String: String]

    /// The spec carries the session's environment and the helper runs with none of its own, as the app starts it.
    init(home: String, shell: String = "/bin/sh") throws {
        environment = RunningHelper.environment(home: home, shell: shell)
        spec = LaunchSpec(session: SessionID(), kind: .shell, worktree: home, size: .standard, environment: environment)
        let runtime = TestPaths.runtime
        socket = try runtime.socketPath(for: spec.session)
        info = runtime.infoPath(for: spec.session)
        let executable = ChildProgram.products + "/pli-helper"
        try #require(FileManager.default.isExecutableFile(atPath: executable), "build the products first: \(executable)")
        program = try ChildProgram(executable, [], environment: [:], newSession: true)
        program.write(try spec.encoded())
        program.closeInput()
    }

    var pid: pid_t { program.pid }

    func cli(_ arguments: [String]) throws -> ChildProgram {
        try ChildProgram(ChildProgram.products + "/pli", arguments, environment: environment)
    }

    func connect(role: Role) throws -> TestClient {
        try TestClient(path: socket, role: role)
    }

    var log: String { TestPaths.runtime.path + "/" + spec.session.short + ".log" }

    func logCount(_ marker: String) -> Int {
        let text = (try? String(contentsOfFile: log, encoding: .utf8)) ?? ""
        return text.split(separator: "\n").filter { $0.contains(marker) }.count
    }

    /// Polls the helper's log, which only a test may do, until `marker` is in it more than `after` times.
    func waitForLog(_ marker: String, after: Int = 0, timeout: Double = 10) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if logCount(marker) > after { return true }
            usleep(20_000)
        }
        return false
    }
}
