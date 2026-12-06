import Darwin
import Foundation

/// Runs the user's own git. Each read turns off fsmonitor and optional locks, so a read never
/// starts an fsmonitor daemon, takes `index.lock`, or rewrites the index under an agent. Like
/// Runner, it needs SIGCHLD left at its default and no reaper for children it did not spawn.
public struct GitClient: Sendable {
    public let git: String
    public let wt: String?
    public var readTimeout: Duration = .seconds(10)
    public var readOutputLimit = 64 << 20
    public var writeTimeout: Duration = .seconds(120)
    /// Creation runs the user's wt hooks, which may install dependencies.
    public var createTimeout: Duration = .seconds(600)
    let gitEnvironment: [String: String]
    let wtEnvironment: [String: String]
    let runner: Runner

    /// The default runner allows four git children at once. Share one client to share that bound.
    public init(git: String, wt: String? = nil, environment: [String: String], runner: Runner = Runner(maxConcurrent: 4)) {
        self.git = git
        self.wt = wt
        self.runner = runner
        var base = environment.filter { !Self.selectsARepository($0.key) }
        base["GIT_TERMINAL_PROMPT"] = "0"
        wtEnvironment = base
        base["GIT_OPTIONAL_LOCKS"] = "0"
        gitEnvironment = base
    }

    public init(tools: ResolvedTools, runner: Runner = Runner(maxConcurrent: 4)) throws(GitError) {
        guard let git = tools.git else { throw .toolNotFound("git") }
        self.init(git: git, wt: tools.wt, environment: tools.environment, runner: runner)
    }

    @concurrent
    public func status(of worktree: String) async throws(GitError) -> BranchStatus {
        let result = try await runGit(
            ["status", "--porcelain=v2", "--branch", "-z", "--untracked-files=normal", "--show-stash"], in: worktree
        )
        do { return try BranchStatus.parse(result.output) } catch { throw .parse(error) }
    }

    @concurrent
    public func worktrees(of path: String) async throws(GitError) -> [Worktree] {
        let result = try await runGit(["worktree", "list", "--porcelain", "-z"], in: path)
        do { return try Worktree.parseList(result.output) } catch { throw .parse(error) }
    }

    @concurrent
    public func commonDirectory(of path: String) async throws(GitError) -> String {
        let result = try await runGit(["rev-parse", "--path-format=absolute", "--git-common-dir"], in: path)
        var bytes = result.output
        if bytes.last == UInt8(ascii: "\n") { bytes.removeLast() }
        let directory = String(decoding: bytes, as: UTF8.self)
        guard directory.hasPrefix("/"), !directory.utf8.contains(0) else {
            throw .parse(ParseError(.revParse, at: 0, "expected an absolute path"))
        }
        return PathText.trimmingTrailingSlashes(directory)
    }

    @concurrent
    public func repository(containing path: String) async throws(GitError) -> Repository {
        async let common = Result { () async throws(GitError) -> String in try await commonDirectory(of: path) }
        async let list = Result { () async throws(GitError) -> [Worktree] in try await worktrees(of: path) }
        return Repository(commonDirectory: try await common.get(), worktrees: try await list.get())
    }

    /// One call answers every branch: upstream, counts, worktree, and counts against `base`.
    @concurrent
    public func branches(of path: String, base: String? = nil) async throws(GitError) -> [Branch] {
        if let base { try Self.requireRevision(base) }
        let result = try await runGit(["for-each-ref", "--format=" + Branch.listFormat(base: base), "refs/heads"], in: path)
        do { return try Branch.parseList(result.output, includesBase: base != nil) } catch { throw .parse(error) }
    }

    /// Counts for a worktree `for-each-ref` cannot describe, such as a detached one.
    @concurrent
    public func aheadBehind(in worktree: String, of head: String = "HEAD", against base: String) async throws(GitError) -> AheadBehind {
        try Self.requireRevision(head)
        try Self.requireRevision(base)
        let result = try await runGit(
            ["rev-list", "--left-right", "--count", "--end-of-options", "\(base)...\(head)", "--"], in: worktree
        )
        do { return try AheadBehind.parseLeftRightCount(result.output) } catch { throw .parse(error) }
    }

    /// Folders an ignore pattern matches, which a watcher can exclude. A folder whose files are
    /// ignored one by one is left out, since it can gain a file that is not. Folders an ignore file
    /// names by a plain path come too before they exist, so a first build is excluded from its first file.
    @concurrent
    public func ignoredDirectories(in worktree: String) async throws(GitError) -> [String] {
        let root = PathText.trimmingTrailingSlashes(worktree)
        let scan = IgnoredFolderScan(root: root, limit: readOutputLimit)
        _ = try await runGit(
            ["status", "--porcelain=v2", "-z", "--ignored=matching", "--untracked-files=normal"], in: worktree,
            streamingOutput: { scan.feed($0) }
        )
        return LoginEnvironment.unique(try scan.finish() + (try await declaredIgnoredFolders(in: root)))
    }

    /// git decides each path the ignore files name, which keeps negations, precedence and tracked files right.
    private func declaredIgnoredFolders(in root: String) async throws(GitError) -> [String] {
        let tracked = try await runGit(["ls-files", "-z", "--", ":(glob)**/.gitignore"], in: root)
        var files = tracked.output.split(separator: 0).map { entry in
            let relative = String(decoding: entry, as: UTF8.self)
            return (path: root + "/" + relative, base: relative == ".gitignore" ? "" : String(relative.dropLast("/.gitignore".count)))
        }
        if !files.contains(where: { $0.base.isEmpty }) { files.insert((root + "/.gitignore", ""), at: 0) }
        let exclude = try await runGit(["rev-parse", "--path-format=absolute", "--git-path", "info/exclude"], in: root)
        files.append((trimmedText(exclude.output), ""))

        var rules = IgnoreRules()
        for file in files {
            if let data = FileManager.default.contents(atPath: file.path) { rules.read(Array(data), base: file.base) }
        }
        let candidates = rules.paths.filter { Self.canAskAbout($0, under: root) }.prefix(256)
        guard !candidates.isEmpty else { return [] }
        let ignored: [String]
        let listed: RunResult
        do {
            // Each goes as a folder, which is what a watcher leaves out. That skips git's index check for a file of
            // the same name, so ls-files names the tracked paths.
            let checked = try await runGit(["-c", "core.quotePath=false", "check-ignore", "--"] + candidates.map { $0 + "/" }, in: root)
            ignored = checked.output.split(separator: UInt8(ascii: "\n")).map { line in
                PathText.trimmingTrailingSlashes(String(decoding: line, as: UTF8.self))
            }
            listed = try await runGit(["ls-files", "-z", "--"] + ignored, in: root)
        } catch .commandFailed {
            // 1 when git ignores none of them, 128 when it refuses one, as inside a submodule that is not checked out.
            return []
        }
        var inIndex = Set<String>()
        for entry in listed.output.split(separator: 0) {
            var path = String(decoding: entry, as: UTF8.self)
            while inIndex.insert(path).inserted, let slash = path.lastIndex(of: "/") { path = String(path[..<slash]) }
        }
        return ignored.filter { !inIndex.contains($0) }.map { root + "/" + $0 }
    }

    /// A path not on disk yet that git will judge. git refuses a path past a symlink or inside a submodule, and
    /// one refusal fails the whole check, so neither is asked about. A leading colon would read as pathspec magic.
    private static func canAskAbout(_ path: String, under root: String) -> Bool {
        var info = stat()
        guard !path.hasPrefix(":"), lstat(root + "/" + path, &info) != 0 else { return false }
        var folder = root
        for part in path.split(separator: "/").dropLast() {
            folder += "/" + part
            guard lstat(folder, &info) == 0 else { return true }
            if info.st_mode & S_IFMT == S_IFLNK || lstat(folder + "/.git", &info) == 0 { return false }
        }
        return true
    }

    /// Fetches a configured remote, or git's default remote when `remote` is nil, with that
    /// remote's own refspecs. GIT_TERMINAL_PROMPT is 0, so git never waits on a terminal for credentials.
    @concurrent
    public func fetch(remote: String? = nil, in path: String) async throws(GitError) {
        var arguments = ["fetch", "--quiet"]
        if let remote {
            try Self.requireRevision(remote)
            guard try await remoteNames(in: path).contains(remote) else {
                throw .invalidArgument("not a configured remote: \(remote)")
            }
            arguments += ["--", remote]
        }
        _ = try await runGit(arguments, in: path, timeout: writeTimeout)
    }

    func remoteNames(in path: String) async throws(GitError) -> [String] {
        let result = try await runGit(["remote"], in: path)
        return result.output.split(separator: UInt8(ascii: "\n")).map { String(decoding: $0, as: UTF8.self) }
    }

    func runGit(
        _ arguments: [String], in directory: String, timeout: Duration? = nil, outputLimit: Int? = nil,
        streamingOutput visit: (@Sendable (UnsafeRawBufferPointer) -> Void)? = nil
    ) async throws(GitError) -> RunResult {
        try Self.requireAbsolute(directory)
        let command = Command(
            git, ["-C", directory, "-c", "core.fsmonitor=false"] + arguments, environment: gitEnvironment,
            timeout: timeout ?? readTimeout, outputLimit: outputLimit ?? readOutputLimit
        )
        return try await run(command, streamingOutput: visit)
    }

    func run(_ command: Command, streamingOutput visit: (@Sendable (UnsafeRawBufferPointer) -> Void)? = nil) async throws(GitError) -> RunResult {
        let result: RunResult
        do { result = try await runner.run(command, streamingOutput: visit) } catch { throw .run(error) }
        guard result.status.isSuccess else {
            throw .commandFailed(CommandFailure(
                executable: command.executable, arguments: command.arguments, status: result.status, message: result.errorText
            ))
        }
        return result
    }

    static func requireAbsolute(_ path: String) throws(GitError) {
        guard path.hasPrefix("/"), !path.utf8.contains(0) else {
            throw .invalidArgument("not an absolute path: \(path)")
        }
    }

    /// A revision may not read as an option, a range, a path or a format atom.
    static func requireRevision(_ revision: String) throws(GitError) {
        let forbidden = revision.unicodeScalars.contains { scalar in
            scalar.value < 0x21 || scalar.value == 0x7F || scalar == ")" || scalar == "%" || scalar == ":"
        }
        guard !revision.isEmpty, !revision.hasPrefix("-"), !revision.contains(".."), !forbidden else {
            throw .invalidArgument("not a plain revision: \(revision)")
        }
    }

    /// git's own list of variables that point a command at another repository, from environment.c.
    static func selectsARepository(_ key: String) -> Bool {
        repositoryVariables.contains(key) || key.hasPrefix("GIT_CONFIG_KEY_") || key.hasPrefix("GIT_CONFIG_VALUE_")
    }

    private static let repositoryVariables: Set<String> = [
        "GIT_ALTERNATE_OBJECT_DIRECTORIES", "GIT_CONFIG", "GIT_CONFIG_PARAMETERS", "GIT_CONFIG_COUNT",
        "GIT_OBJECT_DIRECTORY", "GIT_DIR", "GIT_WORK_TREE", "GIT_IMPLICIT_WORK_TREE", "GIT_GRAFT_FILE",
        "GIT_INDEX_FILE", "GIT_NO_REPLACE_OBJECTS", "GIT_REPLACE_REF_BASE", "GIT_PREFIX", "GIT_SHALLOW_FILE",
        "GIT_COMMON_DIR", "GIT_NAMESPACE", "GIT_QUARANTINE_PATH",
    ]
}
