import Darwin
import Foundation

public enum WorktreeTool: Hashable, Sendable {
    case wt, git
}

public struct CreatedWorktree: Hashable, Sendable {
    public var path: String
    public var branch: String
    /// What the branch started from: the base passed in, the one wt reported, or the default
    /// branch found without wt. Nil when unknown, as when git fell back to the main worktree's HEAD.
    public var base: String?
    public var tool: WorktreeTool
    /// Set when the one-time index refresh failed, or never ran because the create was cancelled. The worktree
    /// is sound; its first reads may be slow.
    public var refreshError: GitError?
    /// Set when fetching a remote base failed. The worktree starts from that branch as last fetched.
    public var fetchError: GitError?
}

public enum BranchDeletion: Hashable, Sendable {
    case keep
    /// When wt removes the worktree, its integration checks decide. When git does, as it does
    /// without wt or for a worktree whose folder is gone, the branch must already be an ancestor
    /// of the main worktree's HEAD.
    case ifMerged
}

public enum BranchOutcome: Hashable, Sendable {
    case noBranch
    case kept
    case deleted
    case retained(String)
}

public struct RemovedWorktree: Hashable, Sendable {
    public var path: String
    public var branch: String?
    public var tool: WorktreeTool
    public var forced: Bool
    public var branchOutcome: BranchOutcome
}

extension GitClient {
    /// Creates `branch` in a new worktree with `wt switch --create`, so the user's path template
    /// and hooks run, or with `git worktree add` when wt is absent. Then refreshes the index once.
    /// With no base, both start from the default branch. A remote base such as `origin/main` is
    /// fetched first. A hook can fail after the worktree exists, so a failure that leaves one
    /// behind throws `partiallyCreated` with its path.
    @concurrent
    public func createWorktree(
        branch: String, base: String? = nil, in repository: Repository, path: String? = nil
    ) async throws(GitError) -> CreatedWorktree {
        let root = repository.main?.path ?? repository.commonDirectory
        try Self.requireAbsolute(root)
        if let base { try Self.requireRevision(base) }
        if let path {
            try Self.requireAbsolute(path)
            try Self.requireOutsideGitDirectory(path, of: repository)
        }
        try await requireBranchName(branch, in: root)
        var start = base
        if wt == nil, base == nil { start = try await defaultBranch(in: root, isBare: repository.main?.isBare == true) }
        let fetchError = try await fetchRemote(of: start, in: root)

        let before = Set(try await worktrees(of: root).map(\.path))
        var created: CreatedWorktree
        do {
            if let wt {
                created = try await createWithWt(wt, branch: branch, base: start, path: path, root: root)
            } else {
                created = try await createWithGit(branch: branch, start: start, path: path, root: root, repository: repository)
            }
        } catch {
            // A cancelled task spawns nothing, so the lookup that says what was left behind runs in a task of its own.
            let cancelled = Task.isCancelled
            guard let left = await Task(operation: { await newWorktree(on: branch, besides: before, in: root) }).value else {
                throw error
            }
            var partial = CreatedWorktree(path: left.path, branch: branch, base: start, tool: wt == nil ? .git : .wt)
            partial.refreshError = cancelled ? .run(.cancelled) : await refreshFailure(at: partial.path)
            partial.fetchError = fetchError
            throw .partiallyCreated(partial, cause: error)
        }
        created.refreshError = await refreshFailure(at: created.path)
        created.fetchError = fetchError
        return created
    }

    /// A failed fetch leaves the create to go on from the tip as last fetched, offline included.
    private func fetchRemote(of start: String?, in root: String) async throws(GitError) -> GitError? {
        guard let start else { return nil }
        do {
            let owners = try await remoteNames(in: root).filter { start == $0 || start.hasPrefix($0 + "/") }
            guard let remote = owners.max(by: { $0.utf8.count < $1.utf8.count }) else { return nil }
            _ = try await runGit(["fetch", "--quiet", "--", remote], in: root, timeout: writeTimeout)
            return nil
        } catch .run(.cancelled) {
            throw .run(.cancelled)
        } catch {
            return error
        }
    }

    /// wt tracks a remote branch only when the new branch takes its name, so release from origin/release
    /// tracks it and any other start gets no upstream.
    private func createWithGit(
        branch: String, start: String?, path: String?, root: String, repository: Repository
    ) async throws(GitError) -> CreatedWorktree {
        guard let target = path ?? Self.defaultPath(beside: root, branch: branch) else {
            throw .invalidArgument("no folder beside \(root) can hold a worktree")
        }
        try Self.requireOutsideGitDirectory(target, of: repository)
        var tracks = false
        if let start, start.hasSuffix("/" + branch) {
            tracks = try await remoteNames(in: root).contains { start == $0 + "/" + branch }
        }
        var arguments = ["worktree", "add", tracks ? "--track" : "--no-track", "-b", branch, "--", target]
        if let start { arguments.append(start) }
        _ = try await runGit(arguments, in: root, timeout: createTimeout)
        return CreatedWorktree(path: target, branch: branch, base: start, tool: .git)
    }

    /// Where wt starts a branch when given no base, found as wt finds it without its cache or
    /// the network: origin's HEAD, the only local branch, a bare repository's HEAD,
    /// init.defaultBranch, then a common name. Nil leaves git to use the main worktree's HEAD.
    /// Source: worktrunk's src/git/repository/config.rs, default_branch.
    func defaultBranch(in root: String, isBare: Bool) async throws(GitError) -> String? {
        let listed = try await runGit(["for-each-ref", "--format=" + DefaultBranchRefs.format] + DefaultBranchRefs.patterns, in: root)
        let refs: DefaultBranchRefs
        do { refs = try DefaultBranchRefs.parse(listed.output) } catch { throw .parse(error) }
        if let name = refs.originHead { return refs.heads.contains(name) ? name : "origin/" + name }
        if refs.heads.count == 1 { return refs.heads.first }
        if isBare, let head = await lineOutput(["symbolic-ref", "-q", "--short", "HEAD"], in: root), refs.heads.contains(head) {
            return head
        }
        if let name = await lineOutput(["config", "--get", "init.defaultBranch"], in: root), refs.heads.contains(name) {
            return name
        }
        return ["main", "master", "develop", "trunk"].first(where: refs.heads.contains)
    }

    private func lineOutput(_ arguments: [String], in root: String) async -> String? {
        guard let result = try? await runGit(arguments, in: root) else { return nil }
        let line = trimmedText(result.output)
        return line.isEmpty ? nil : line
    }

    private func newWorktree(on branch: String, besides before: Set<String>, in root: String) async -> Worktree? {
        guard let list = try? await worktrees(of: root) else { return nil }
        return list.first { $0.branch == branch && !before.contains($0.path) }
    }

    private func refreshFailure(at worktree: String) async -> GitError? {
        do {
            try await refreshIndex(at: worktree)
            return nil
        } catch {
            return error
        }
    }

    /// Removes a worktree only when its report is clean, or with the token from the report the user saw.
    /// The check runs again here, so a stale token fails with the fresh report.
    @concurrent
    public func removeWorktree(
        at path: String, inRepositoryAt repository: String, force token: ForceToken? = nil,
        deleteBranch: BranchDeletion = .keep
    ) async throws(GitError) -> RemovedWorktree {
        try Self.requireAbsolute(path)
        let list = try await worktrees(of: repository)
        guard let record = Self.match(path, in: list) else { throw .worktreeNotFound(path) }
        let report = try await report(for: record, among: list, repository: repository)
        guard report.blockers.isEmpty else { throw .removalBlocked(report) }
        let forced = !report.risks.isEmpty
        if forced {
            guard let token else { throw .removalNeedsConfirmation(report) }
            guard token == report.forceToken else { throw .removalChanged(report) }
        }
        let root = list.first(where: \.isMain)?.path ?? repository

        // wt refuses a stale worktree even with --force, so git drops the record of a missing folder.
        if let wt, !record.isPrunable {
            var arguments = ["-C", root, "remove", "--foreground", "--format=json"]
            if forced { arguments.append("--force") }
            if deleteBranch == .keep { arguments.append("--no-delete-branch") }
            arguments.append(record.path)
            // wt refuses a lock even with --force, so the lock the user confirmed comes off first, and back on if wt fails.
            let result: RunResult
            do {
                if record.isLocked { _ = try await runGit(["worktree", "unlock", "--", record.path], in: root) }
                result = try await runWt(Command(
                    wt, arguments, environment: wtEnvironment, timeout: writeTimeout, outputLimit: 4 << 20, killGrace: .seconds(5)
                ))
            } catch {
                if record.isLocked {
                    // A cancelled task spawns nothing, so the lock goes back on from a task of its own.
                    let lock = ["worktree", "lock"] + (record.lockReason.map { ["--reason=" + $0] } ?? []) + ["--", record.path]
                    _ = await Task { try? await runGit(lock, in: root) }.value
                }
                throw error
            }
            let outcome = try Self.decodeRemoval(result.output, branch: record.branch)
            return RemovedWorktree(path: record.path, branch: record.branch, tool: .wt, forced: forced, branchOutcome: outcome)
        }

        var arguments = ["worktree", "remove"]
        if forced { arguments.append("--force") }
        // git lifts a lock only when forced twice.
        if record.isLocked { arguments.append("--force") }
        arguments += ["--", record.path]
        _ = try await runGit(arguments, in: root, timeout: writeTimeout)
        var outcome: BranchOutcome = record.branch == nil ? .noBranch : .kept
        if deleteBranch == .ifMerged, let branch = record.branch {
            outcome = await deleteMergedBranch(branch, in: root)
        }
        return RemovedWorktree(path: record.path, branch: record.branch, tool: .git, forced: forced, branchOutcome: outcome)
    }

    /// A checkout writes thousands of files inside one second, and this git compares whole seconds,
    /// so every entry stays racily clean and is hashed again on each lock-free status. One refresh
    /// written in a later second repairs that. Source: git's Documentation/technical/racy-git.adoc.
    func refreshIndex(at worktree: String) async throws(GitError) {
        let result = try await runGit(["rev-parse", "--path-format=absolute", "--git-path", "index"], in: worktree)
        let index = trimmedText(result.output)
        var info = stat()
        var now = timespec()
        if stat(index, &info) == 0, clock_gettime(CLOCK_REALTIME, &now) == 0, now.tv_sec <= info.st_mtimespec.tv_sec {
            let wait = Duration.seconds(info.st_mtimespec.tv_sec + 1 - now.tv_sec) - .nanoseconds(now.tv_nsec) + .milliseconds(5)
            do { try await Task.sleep(for: wait) } catch { throw .run(.cancelled) }
        }
        _ = try await runGit(["update-index", "-q", "--refresh"], in: worktree, timeout: writeTimeout)
    }

    private func createWithWt(
        _ wt: String, branch: String, base: String?, path: String?, root: String
    ) async throws(GitError) -> CreatedWorktree {
        var arguments = ["-C", root, "switch", "--create", branch]
        if let base { arguments += ["--base", base] }
        if let path { arguments += ["--path", path] }
        arguments += ["--no-cd", "--format=json"]
        let result = try await runWt(Command(
            wt, arguments, environment: wtEnvironment, timeout: createTimeout, outputLimit: 4 << 20, killGrace: .seconds(5)
        ))
        let output = try Self.decodeSwitch(result.output)
        return CreatedWorktree(
            path: PathText.trimmingTrailingSlashes(output.path), branch: output.branch ?? branch,
            base: output.baseBranch ?? base, tool: .wt, refreshError: nil
        )
    }

    /// stdin is /dev/null, so a hook that wants approval fails fast instead of waiting.
    private func runWt(_ command: Command) async throws(GitError) -> RunResult {
        do {
            return try await run(command)
        } catch .commandFailed(let failure) where failure.message.contains("non-interactive") {
            throw .approvalRequired(failure)
        }
    }

    private func requireBranchName(_ name: String, in root: String) async throws(GitError) {
        let unsafe = name.unicodeScalars.contains { $0.value < 0x21 || $0.value == 0x7F }
        guard !name.isEmpty, !name.hasPrefix("-"), !name.contains("@{"), !unsafe else {
            throw .invalidArgument("not a valid branch name: \(name)")
        }
        do {
            _ = try await runGit(["check-ref-format", "--branch", name], in: root)
        } catch .commandFailed {
            throw .invalidArgument("not a valid branch name: \(name)")
        }
    }

    private func deleteMergedBranch(_ branch: String, in root: String) async -> BranchOutcome {
        do {
            _ = try await runGit(["merge-base", "--is-ancestor", "refs/heads/" + branch, "HEAD"], in: root)
        } catch .commandFailed(let failure) where failure.status == .exited(1) {
            return .retained("not merged")
        } catch {
            return .retained(String(describing: error))
        }
        do {
            _ = try await runGit(["branch", "-d", "--", branch], in: root)
            return .deleted
        } catch {
            return .retained(String(describing: error))
        }
    }

    /// Worktrunk's `sanitize` filter: path separators become dashes.
    static func sanitize(_ branch: String) -> String {
        String(branch.map { $0 == "/" || $0 == "\\" ? "-" : $0 })
    }

    /// Worktrunk's default template, `{{ repo_path }}/../{{ repo }}.{{ branch | sanitize }}`, which
    /// keeps a worktree out of the main one and out of a bare repository's git directory.
    /// Source: worktrunk's src/config/user/accessors.rs, default_worktree_path.
    static func defaultPath(beside root: String, branch: String) -> String? {
        var parts = PathText.trimmingTrailingSlashes(root).split(separator: "/").map(String.init)
        guard let name = parts.popLast() else { return nil }
        parts.append(name + "." + sanitize(branch))
        return "/" + parts.joined(separator: "/")
    }

    static func requireOutsideGitDirectory(_ path: String, of repository: Repository) throws(GitError) {
        let targets = [PathText.normalized(path), FileCheck.resolved(path)]
        let directories = [repository.commonDirectory, FileCheck.resolved(repository.commonDirectory)]
        guard !directories.contains(where: { directory in targets.contains { PathText.contains(directory, $0) } }) else {
            throw .invalidArgument("a worktree cannot live inside the git directory: \(path)")
        }
    }

    private struct SwitchOutput: Decodable {
        let action: String
        let branch: String?
        let path: String
        let baseBranch: String?
    }

    private struct RemoveOutput: Decodable {
        let kind: String
        let branchOutcome: String
    }

    /// Hook output belongs on stderr, but only the last JSON line is trusted.
    private static func decodeSwitch(_ output: [UInt8]) throws(GitError) -> SwitchOutput {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let lines = output.split(separator: UInt8(ascii: "\n"))
        guard let line = lines.last(where: { $0.first == UInt8(ascii: "{") }),
              let value = try? decoder.decode(SwitchOutput.self, from: Data(line)),
              value.path.hasPrefix("/")
        else { throw .parse(ParseError(.wtSwitch, at: 0, "expected one JSON object with an absolute path")) }
        return value
    }

    /// Worktrunk prints a JSON array with one object per removal.
    private static func decodeRemoval(_ output: [UInt8], branch: String?) throws(GitError) -> BranchOutcome {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        guard let start = output.firstIndex(of: UInt8(ascii: "[")),
              let values = try? decoder.decode([RemoveOutput].self, from: Data(output[start...])),
              let first = values.first
        else { throw .parse(ParseError(.wtRemove, at: 0, "expected a JSON array of removals")) }
        switch first.branchOutcome {
        case "deleted", "deferred": return .deleted
        case "not_attempted": return branch == nil ? .noBranch : .kept
        default: return .retained(first.branchOutcome)
        }
    }
}
