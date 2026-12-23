import Foundation

/// A login Keychain item pli reads through `security`, which made the item and so reads it without a prompt. A key comes
/// back on the tool's output, so it never enters an argument, a log or a file.
enum KeychainItem {
    static let security = URL(fileURLWithPath: "/usr/bin/security")

    static func read(executable: URL = security, arguments: [String], timeout: TimeInterval = 3) -> String? {
        let output = Pipe()
        guard run(executable, arguments, output: output, timeout: timeout) else { return nil }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        let key = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return key.isEmpty ? nil : key
    }

    /// Whether the item is there. Without `-w` the tool prints only the item's attributes, which go nowhere, so the
    /// password is never read.
    static func exists(service: String, account: String, executable: URL = security, timeout: TimeInterval = 3) -> Bool {
        run(executable, ["find-generic-password", "-a", account, "-s", service], output: FileHandle.nullDevice, timeout: timeout)
    }

    /// Waits on the process, not the run loop, so nothing else runs inside the read, and gives up after `timeout`, as
    /// when a locked keychain asks for its password. Returns whether the tool exited 0 in time.
    private static func run(_ executable: URL, _ arguments: [String], output: Any, timeout: TimeInterval) -> Bool {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        let exited = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in exited.signal() }
        do { try process.run() } catch { return false }
        guard exited.wait(timeout: .now() + timeout) == .success else {
            process.terminate()
            return false
        }
        return process.terminationStatus == 0
    }
}
