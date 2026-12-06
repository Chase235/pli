import Darwin
import Foundation

public struct ResolvedTools: Sendable, Hashable {
    public enum Source: Sendable, Hashable {
        case loginShell(String)
        case fallback(reason: String)
    }

    public var git: String?
    public var wt: String?
    /// The directories of the PATH children should see, in order.
    public var searchPath: [String]
    /// The login environment, for spawning `git`, `wt` and the hooks `wt` runs.
    public var environment: [String: String]
    public var source: Source

    public init(git: String?, wt: String?, searchPath: [String], environment: [String: String], source: Source) {
        self.git = git
        self.wt = wt
        self.searchPath = searchPath
        self.environment = environment
        self.source = source
    }
}

/// Finds `git` and `wt` on the user's login PATH. An app launched from the Dock inherits
/// launchd's PATH, which lacks Homebrew, so the login shell is asked once and the answer cached.
public actor ToolResolver {
    public struct Configuration: Sendable, Hashable {
        /// `nil` means the account's login shell.
        public var shell: String?
        public var environment: [String: String]
        public var fallbackSearchPath: [String]
        /// `/usr/bin/git` is an xcrun shim that adds about 6 ms to every call.
        public var gitShim: String
        public var xcrun: String
        public var timeout: Duration

        public static let standardSearchPath = ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin"]

        public init(
            shell: String? = nil, environment: [String: String] = ProcessInfo.processInfo.environment,
            fallbackSearchPath: [String] = Configuration.standardSearchPath, gitShim: String = "/usr/bin/git",
            xcrun: String = "/usr/bin/xcrun", timeout: Duration = .seconds(6)
        ) {
            self.shell = shell
            self.environment = environment
            self.fallbackSearchPath = fallbackSearchPath
            self.gitShim = gitShim
            self.xcrun = xcrun
            self.timeout = timeout
        }
    }

    private let configuration: Configuration
    private let runner: Runner
    private var pending: Task<ResolvedTools, Never>?

    public init(configuration: Configuration = Configuration(), runner: Runner = Runner()) {
        self.configuration = configuration
        self.runner = runner
    }

    public func resolve() async -> ResolvedTools {
        if let pending { return await pending.value }
        let configuration = configuration
        let runner = runner
        let task = Task { await Self.perform(configuration, runner) }
        pending = task
        return await task.value
    }

    /// Asks the login shell again, as after the user installs a tool.
    public func refresh() async -> ResolvedTools {
        pending = nil
        return await resolve()
    }

    private static func perform(_ configuration: Configuration, _ runner: Runner) async -> ResolvedTools {
        let shell = configuration.shell ?? accountShell() ?? "/bin/zsh"
        var environment: [String: String]
        var searchPath: [String]
        let source: ResolvedTools.Source

        switch await loginEnvironment(shell, configuration, runner) {
        case .found(let login):
            environment = login
            searchPath = LoginEnvironment.searchPath(login["PATH"] ?? "")
            source = .loginShell(shell)
        case .unavailable(let reason):
            searchPath = LoginEnvironment.unique(
                configuration.fallbackSearchPath + LoginEnvironment.searchPath(configuration.environment["PATH"] ?? "")
            )
            environment = configuration.environment
            environment["PATH"] = searchPath.joined(separator: ":")
            source = .fallback(reason: reason)
        }

        let lookup = LoginEnvironment.unique(searchPath + configuration.fallbackSearchPath)
        var git = executable(named: "git", in: lookup)
        if let found = git, FileCheck.sameFile(found, configuration.gitShim) {
            git = await xcrunGit(configuration, environment, runner) ?? found
        }
        let wt = executable(named: "wt", in: lookup)
        return ResolvedTools(git: git, wt: wt, searchPath: searchPath, environment: environment, source: source)
    }

    private enum Login {
        case found([String: String])
        case unavailable(String)
    }

    private static func loginEnvironment(_ shell: String, _ configuration: Configuration, _ runner: Runner) async -> Login {
        let command = Command(
            shell, ["-l", "-c", "/usr/bin/env -0"], environment: configuration.environment,
            timeout: configuration.timeout, outputLimit: 1 << 20
        )
        do {
            let result = try await runner.run(command)
            guard let login = LoginEnvironment.parse(result.output) else {
                return .unavailable("the login shell printed no environment")
            }
            guard !LoginEnvironment.searchPath(login["PATH"] ?? "").isEmpty else {
                return .unavailable("the login shell printed no PATH")
            }
            return .found(login)
        } catch {
            return .unavailable("the login shell failed: \(error)")
        }
    }

    private static func xcrunGit(_ configuration: Configuration, _ environment: [String: String], _ runner: Runner) async -> String? {
        guard FileCheck.isExecutableFile(configuration.xcrun) else { return nil }
        let command = Command(configuration.xcrun, ["--find", "git"], environment: environment, timeout: .seconds(5), outputLimit: 64 << 10)
        guard let result = try? await runner.run(command), result.status.isSuccess else { return nil }
        let path = trimmedText(result.output)
        guard FileCheck.isExecutableFile(path), !FileCheck.sameFile(path, configuration.gitShim) else { return nil }
        return path
    }

    private static func executable(named name: String, in directories: [String]) -> String? {
        for directory in directories {
            let candidate = directory == "/" ? "/" + name : directory + "/" + name
            if FileCheck.isExecutableFile(candidate) { return candidate }
        }
        return nil
    }

    private static func accountShell() -> String? {
        var record = passwd()
        var match: UnsafeMutablePointer<passwd>?
        var buffer = [CChar](repeating: 0, count: 4096)
        guard getpwuid_r(getuid(), &record, &buffer, buffer.count, &match) == 0, match != nil,
              let shell = record.pw_shell
        else { return nil }
        let path = String(cString: shell)
        return FileCheck.isExecutableFile(path) ? path : nil
    }
}

enum FileCheck {
    static func isExecutableFile(_ path: String) -> Bool {
        var info = stat()
        guard path.hasPrefix("/"), stat(path, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { return false }
        return access(path, X_OK) == 0
    }

    static func isDirectory(_ path: String) -> Bool {
        var info = stat()
        return path.hasPrefix("/") && stat(path, &info) == 0 && info.st_mode & S_IFMT == S_IFDIR
    }

    static func realPath(_ path: String) -> String? {
        guard let resolved = realpath(path, nil) else { return nil }
        defer { free(resolved) }
        return String(cString: resolved)
    }

    /// Where the kernel would take `path`, whose tail may not exist yet, as git's leading-folder creation walks it.
    /// realpath folds each existing folder's case and follows its links, so only this spelling compares safely.
    static func resolved(_ path: String) -> String {
        var current = "/"
        for part in path.split(separator: "/") where part != "." {
            var next = part == ".." ? String(current[..<(current.lastIndex(of: "/") ?? current.startIndex)]) : current + "/" + part
            if next.hasPrefix("//") { next.removeFirst() }
            if next.isEmpty { next = "/" }
            current = realPath(next) ?? next
        }
        return current
    }

    static func sameFile(_ first: String, _ second: String) -> Bool {
        (realPath(first) ?? first) == (realPath(second) ?? second)
    }
}

enum LoginEnvironment {
    /// Parses `env -0`. Login profiles can write text ahead of the first record. That text
    /// ends in a newline, so the first record keeps only what follows its last newline.
    static func parse(_ output: [UInt8]) -> [String: String]? {
        var environment: [String: String] = [:]
        var start = 0
        var first = true
        while start < output.count, let end = output[start...].firstIndex(of: 0) {
            var record = output[start..<end]
            start = end + 1
            if first, !startsWithName(record), let newline = record.lastIndex(of: UInt8(ascii: "\n")) {
                record = record[(newline + 1)...]
            }
            first = false
            guard let equals = record.firstIndex(of: UInt8(ascii: "=")), isName(record[record.startIndex..<equals]) else {
                continue
            }
            let name = String(decoding: record[record.startIndex..<equals], as: UTF8.self)
            environment[name] = String(decoding: record[(equals + 1)...], as: UTF8.self)
        }
        return environment.isEmpty ? nil : environment
    }

    static func searchPath(_ value: String) -> [String] {
        unique(value.split(separator: ":").map { PathText.trimmingTrailingSlashes(String($0)) }.filter { $0.hasPrefix("/") })
    }

    static func unique(_ list: [String]) -> [String] {
        var seen = Set<String>()
        return list.filter { seen.insert($0).inserted }
    }

    private static func startsWithName(_ record: ArraySlice<UInt8>) -> Bool {
        guard let equals = record.firstIndex(of: UInt8(ascii: "=")) else { return false }
        return isName(record[record.startIndex..<equals])
    }

    private static func isName(_ bytes: ArraySlice<UInt8>) -> Bool {
        guard let head = bytes.first, head == UInt8(ascii: "_") || isLetter(head) else { return false }
        return bytes.dropFirst().allSatisfy { $0 == UInt8(ascii: "_") || isLetter($0) || (0x30...0x39).contains($0) }
    }

    private static func isLetter(_ byte: UInt8) -> Bool {
        (0x41...0x5A).contains(byte) || (0x61...0x7A).contains(byte)
    }
}
