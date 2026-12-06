import Darwin
import Foundation
import PliClient
import PliProtocol
@testable import PliHelperCore

/// A helper running in this process on its own thread, as the integration tests drive it.
final class RunningHelper: @unchecked Sendable {
    // @unchecked: the helper thread writes `outcome` and `stopper` before it releases `finished` or `created`, and
    // they are read only after waiting on that semaphore.
    let spec: LaunchSpec
    let options: HelperOptions
    let socket: String
    let info: String
    let log: String
    private let created = DispatchSemaphore(value: 0)
    private let finished = DispatchSemaphore(value: 0)
    private var stopper: HelperStopper?
    private var outcome: Result<Void, HelperError>?
    private var joined = false

    /// The base environment a test helper starts from: no profile of the owner's, and a PATH that cannot reach a
    /// real `claude`.
    static func environment(home: String, shell: String = "/bin/sh", path: String = "/usr/bin:/bin:/usr/sbin:/sbin") -> [String: String] {
        ["PATH": path, "HOME": home, "SHELL": shell, "LANG": "en_US.UTF-8", "TMPDIR": TestPaths.runtimeBase, "PS1": "$ "]
    }

    init(spec: LaunchSpec, environment: [String: String], adjust: (inout HelperOptions) -> Void = { _ in }) throws {
        var options = HelperOptions(environment: environment, runtime: TestPaths.runtime)
        adjust(&options)
        self.spec = spec
        self.options = options
        socket = try options.runtime.socketPath(for: spec.session)
        info = options.runtime.infoPath(for: spec.session)
        log = options.runtime.path + "/" + spec.session.short + ".log"
        let thread = Thread { [self] in
            let helper: Helper
            do throws(HelperError) {
                helper = try Helper(spec: self.spec, options: self.options)
            } catch {
                outcome = .failure(error)
                created.signal()
                finished.signal()
                return
            }
            stopper = helper.stopper
            created.signal()
            do throws(HelperError) {
                try helper.run()
                outcome = .success(())
            } catch {
                outcome = .failure(error)
            }
            finished.signal()
        }
        thread.stackSize = 8 << 20
        thread.start()
        created.wait()
    }

    static func shell(home: String, worktree: String = "/tmp", shell: String = "/bin/sh", size: TerminalSize = .standard, adjust: (inout HelperOptions) -> Void = { _ in }) throws -> RunningHelper {
        let spec = LaunchSpec(session: SessionID(), kind: .shell, worktree: worktree, size: size)
        return try RunningHelper(spec: spec, environment: environment(home: home, shell: shell), adjust: adjust)
    }

    /// Waits until the info file is written, which follows the socket listening and the child starting.
    func waitUntilReady(timeout: Double = 10) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if FileManager.default.fileExists(atPath: info) { return true }
            if currentOutcome() != nil { return false }
            usleep(5_000)
        }
        return false
    }

    func stop() {
        stopper?.stop()
    }

    /// Nil when the helper is still running after `timeout`.
    func waitForExit(timeout: Double = 10) -> Result<Void, HelperError>? {
        guard !joined else { return outcome }
        guard finished.wait(timeout: .now() + timeout) == .success else { return nil }
        joined = true
        return outcome
    }

    private func currentOutcome() -> Result<Void, HelperError>? {
        guard finished.wait(timeout: .now()) == .success else { return nil }
        joined = true
        return outcome
    }

    /// Stops the helper and waits, for a test's last line.
    func end() {
        stop()
        _ = waitForExit()
    }

    var filesExist: (socket: Bool, info: Bool, log: Bool) {
        let manager = FileManager.default
        return (manager.fileExists(atPath: socket), manager.fileExists(atPath: info), manager.fileExists(atPath: log))
    }
}

func logLines(_ helper: RunningHelper, containing marker: String) -> [String] {
    let text = (try? String(contentsOfFile: helper.log, encoding: .utf8)) ?? ""
    return text.split(separator: "\n").map(String.init).filter { $0.contains(marker) }
}

/// Waits for the log to hold at least `count` lines with `marker`, polling the file, which only a test may do.
func waitForLog(_ helper: RunningHelper, _ marker: String, count: Int, timeout: Double = 10) -> [String] {
    let deadline = Date().addingTimeInterval(timeout)
    var lines = logLines(helper, containing: marker)
    while lines.count < count, Date() < deadline {
        usleep(20_000)
        lines = logLines(helper, containing: marker)
    }
    return lines
}

extension TerminalSize {
    static let standard = TerminalSize(columns: 80, rows: 24, cellWidth: 8, cellHeight: 16) ?? TerminalSize(columns: 1, rows: 1)!
}
