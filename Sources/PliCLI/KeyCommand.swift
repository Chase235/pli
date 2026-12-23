import Darwin
import Foundation

/// `pli key <room>`: keeps a provider's key in the login Keychain, where the room's Claude Code `apiKeyHelper` reads it.
/// `pli grok key` keeps a Grok Build key where the Grok room reads it. The key reaches `/usr/bin/security -i` on standard
/// input, so it is in no process's arguments, and `security` makes the item, so its own reads need no Keychain prompt.
enum KeyCommand {
    static let maxKeyBytes = 4096
    static let account = "pli"

    /// The item a key goes to, and the name the prompt and the answer give it.
    struct Target: Equatable {
        let service: String
        let name: String
    }

    static let grok = Target(service: "pli-grok-build-api-key", name: "Grok")

    static func target(room: Int) -> Target? {
        room == 1 ? Target(service: "pli-provider-work", name: "Work") : nil
    }

    static func service(room: Int) -> String? { target(room: room)?.service }

    /// The one line `security -i` runs, or nil for a key it cannot read back as typed. Printable ASCII passes inside its
    /// double quotes except the quote and the backslash.
    static func securityScript(service: String, key: String) -> String? {
        guard (1 ... maxKeyBytes).contains(key.utf8.count),
              key.utf8.allSatisfy({ (0x21 ... 0x7E).contains($0) && $0 != UInt8(ascii: "\"") && $0 != UInt8(ascii: "\\") })
        else { return nil }
        // No -T: on an item that exists, -T asks the Keychain to change its access list, which waits on a dialog.
        return "add-generic-password -U -s \"\(service)\" -a \"\(account)\" -w \"\(key)\"\n"
    }

    /// Claude Code marks every command it runs with `CLAUDECODE`, and the Setup agent may run pli's commands without
    /// asking, so inside it the key is refused before it is asked for.
    static func run(
        room: Int, insideClaudeCode: Bool = false, read: () -> String?, store: (String) -> Int32, kept: (String) -> String?
    ) -> Int32 {
        guard !insideClaudeCode else { return refuse("pli key runs only in a terminal frame, not inside Claude Code") }
        guard let target = target(room: room) else { return refuse("key takes room 1") }
        return keep(target, read: read, store: store, kept: kept)
    }

    static func runGrok(
        insideClaudeCode: Bool = false, read: () -> String?, store: (String) -> Int32, kept: (String) -> String?
    ) -> Int32 {
        guard !insideClaudeCode else { return refuse("pli grok key runs only in a terminal frame, not inside Claude Code") }
        return keep(grok, read: read, store: store, kept: kept)
    }

    private static func keep(_ target: Target, read: () -> String?, store: (String) -> Int32, kept: (String) -> String?) -> Int32 {
        guard let key = read()?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty else {
            return refuse("no key was pasted")
        }
        guard let script = securityScript(service: target.service, key: key) else {
            return refuse("that key has a character the Keychain step cannot take")
        }
        // `security -i` exits 0 when the add fails, so the key counts as kept only once it reads back.
        guard store(script) == 0, kept(target.service) == key else { return refuse("the Keychain refused the key") }
        print("Kept in the Keychain for \(target.name).")
        return 0
    }

    private static func refuse(_ line: String) -> Int32 {
        printError("pli: " + line)
        return 1
    }
}

extension KeyCommand {
    /// The key as pasted at the terminal, with typing hidden. The buffer holds one byte past the longest key, so a longer
    /// paste reads too long and is refused rather than cut short.
    static func readHidden(for target: Target) -> String? {
        var buffer = [CChar](repeating: 0, count: maxKeyBytes + 2)
        defer { buffer.withUnsafeMutableBytes { _ = memset_s($0.baseAddress, $0.count, 0, $0.count) } }
        guard readpassphrase("Paste the key for \(target.name) and press Return. ", &buffer, buffer.count, RPP_REQUIRE_TTY) != nil else {
            return nil
        }
        return String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    /// At a terminal the key is pasted with typing hidden; otherwise it is read from what was piped in, up to one byte
    /// past the longest key.
    static func readGrok() -> String? {
        isatty(STDIN_FILENO) == 1 ? readHidden(for: grok) : readPiped(FileHandle.standardInput)
    }

    static func readPiped(_ input: FileHandle) -> String? {
        guard let data = try? input.read(upToCount: maxKeyBytes + 1) else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    static func storeWithSecurity(_ script: String) -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/security")
        process.arguments = ["-i"]
        let input = Pipe()
        process.standardInput = input
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return 1 }
        input.fileHandleForWriting.write(Data(script.utf8))
        try? input.fileHandleForWriting.close()
        process.waitUntilExit()
        return process.terminationStatus
    }

    static func keptBySecurity(_ service: String) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/security")
        process.arguments = ["find-generic-password", "-s", service, "-a", account, "-w"]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return nil }
        return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .newlines)
    }
}
