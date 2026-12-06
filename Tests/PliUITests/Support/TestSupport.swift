import Darwin
import Foundation
import PliProtocol
import Testing

/// A grid size the test knows is valid, so a bad constant fails the test instead of trapping.
func gridSize(_ columns: UInt16, _ rows: UInt16, cell: (width: UInt16, height: UInt16) = (0, 0)) throws -> TerminalSize {
    try #require(TerminalSize(columns: columns, rows: rows, cellWidth: cell.width, cellHeight: cell.height))
}

func uuid(_ text: String) throws -> UUID {
    try #require(UUID(uuidString: text))
}

/// A private runtime folder for one test, short enough for socket paths, removed when the test ends.
final class TestRuntime: @unchecked Sendable {
    // @unchecked: every property is a constant set in init.
    let base: URL
    let runtime: RuntimeDirectory
    let support: URL

    init() throws {
        let name = "pliu-" + String(UInt32.random(in: .min ... .max), radix: 16)
        base = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(name, isDirectory: true)
        runtime = try RuntimeDirectory(temporaryDirectory: base.path)
        support = base.appendingPathComponent("support", isDirectory: true)
        try FileManager.default.createDirectory(atPath: runtime.path, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    }

    deinit {
        try? FileManager.default.removeItem(at: base)
    }
}

/// Collects values from any thread for a test to wait on.
final class Recorder<Value: Sendable>: @unchecked Sendable {
    // @unchecked: `values` is read and written only while holding `lock`.
    private let lock = NSLock()
    private var values: [Value] = []

    func append(_ value: Value) {
        lock.lock()
        values.append(value)
        lock.unlock()
    }

    var all: [Value] {
        lock.lock()
        defer { lock.unlock() }
        return values
    }
}

/// Waits for a condition with a deadline. Tests only: the app itself never waits this way.
///
/// Every main-actor test shares one main thread, and a test that renders or runs the menu holds it for a while. A
/// wait on that actor then resumes late, and the wake it is waiting for sits behind the same queue, so the deadline
/// can pass before the wake has had its turn. The time the actor spent on other tests is not time the condition had,
/// so each late resumption pushes the deadline back by as much as it was late.
func eventually(
    timeout: Duration = .seconds(5), isolation: isolated (any Actor)? = #isolation, _ condition: () -> Bool
) async -> Bool {
    let poll = Duration.milliseconds(2)
    var deadline = ContinuousClock.now + timeout
    while !condition() {
        let asked = ContinuousClock.now
        try? await Task.sleep(for: poll)
        let now = ContinuousClock.now
        deadline += max(.zero, now - asked - poll)
        if now >= deadline { return false }
    }
    return true
}

/// A defaults domain of the test's own, removed when the test ends.
final class TestDefaults: @unchecked Sendable {
    // @unchecked: both properties are constants set in init.
    let name = "com.chasegobble.pli.tests." + UUID().uuidString
    let defaults: UserDefaults

    init() {
        defaults = UserDefaults(suiteName: name) ?? .standard
    }

    deinit {
        defaults.removePersistentDomain(forName: name)
    }
}
