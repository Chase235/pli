import Darwin

/// Proof that the user saw a specific report. Only a report can make one.
public struct ForceToken: Hashable, Sendable {
    let path: String
    let fingerprint: UInt64
}

/// A process working inside a worktree, such as a session's shell or agent. It blocks removal, since what it
/// writes after the check would be deleted unseen. This process, its own children, and what its git runs start,
/// such as the git a status read runs inside a submodule, never count.
public struct WorktreeProcess: Hashable, Sendable {
    public var pid: Int32
    public var name: String

    public init(pid: Int32, name: String) {
        self.pid = pid
        self.name = name
    }
}

/// What removing a worktree would refuse or lose. Neither git nor wt checks every case here:
/// both skip commits a detached HEAD alone holds, and stashes.
public struct RemovalReport: Hashable, Sendable {
    public enum Blocker: Hashable, Sendable {
        case mainWorktree
        /// Removing the folder would delete these registered worktrees too.
        case containsWorktrees([String])
        case inUse([WorktreeProcess])
    }

    public enum Risk: Hashable, Sendable {
        case locked(reason: String?)
        case uncommittedChanges(DirtyCounts)
        case untrackedFiles(Int)
        /// A submodule is checked out here, or its repository is kept in this worktree's admin
        /// folder. Removal deletes both, along with any commits that exist only there.
        case submodules
        /// Commits only this detached HEAD holds. They become unreachable once its folder goes.
        case orphanedCommits(Int)
        /// Commits on no remote. The branch keeps them.
        case unpushedCommits(Int)
        case noUpstream
        case upstreamGone(String)
        case stashes(Int)
        case folderMissing
    }

    public let worktree: Worktree
    public let blockers: [Blocker]
    public let risks: [Risk]
    /// Covers every fact above plus the size and write time of each changed path,
    /// so an agent's edit while the prompt is up changes it.
    public let fingerprint: UInt64

    public var isClean: Bool { blockers.isEmpty && risks.isEmpty }

    /// Present when removal needs confirmation and is allowed at all.
    public var forceToken: ForceToken? {
        guard blockers.isEmpty, !risks.isEmpty else { return nil }
        return ForceToken(path: worktree.path, fingerprint: fingerprint)
    }
}

extension GitClient {
    @concurrent
    public func removalReport(forWorktreeAt path: String, inRepositoryAt repository: String) async throws(GitError) -> RemovalReport {
        try Self.requireAbsolute(path)
        let list = try await worktrees(of: repository)
        guard let record = Self.match(path, in: list) else { throw .worktreeNotFound(path) }
        return try await report(for: record, among: list, repository: repository)
    }

    func report(for record: Worktree, among list: [Worktree], repository: String) async throws(GitError) -> RemovalReport {
        var blockers: [RemovalReport.Blocker] = []
        if record.isMain || record.isBare { blockers.append(.mainWorktree) }
        let nested = list.filter { $0.path != record.path && PathText.contains(record.path, $0.path) }.map(\.path)
        if !nested.isEmpty { blockers.append(.containsWorktrees(nested)) }
        var risks: [RemovalReport.Risk] = []
        if record.isLocked { risks.append(.locked(reason: record.lockReason)) }

        var fingerprint = Fingerprint()
        fingerprint.add(record.path)
        fingerprint.add(record.lockReason)
        fingerprint.add(record.isLocked ? 1 : 0)
        nested.forEach { fingerprint.add($0) }
        let otherHeads = list.filter { $0.path != record.path }.compactMap(\.head)

        if record.isBare {
            return RemovalReport(worktree: record, blockers: blockers, risks: risks, fingerprint: fingerprint.value)
        }
        if record.isPrunable {
            if let head = record.head, record.branch == nil {
                let orphaned = try await orphanedCommits(head, otherHeads: otherHeads, in: repository)
                fingerprint.add(head)
                fingerprint.add(orphaned)
                if orphaned > 0 { risks.append(.orphanedCommits(orphaned)) }
            }
            risks.append(.folderMissing)
            return RemovalReport(worktree: record, blockers: blockers, risks: risks, fingerprint: fingerprint.value)
        }

        // Before the status read, so a writer that ends after the scan has nothing left to write unseen.
        let working = ProcessScan.working(inside: record.path)
        if !working.isEmpty { blockers.append(.inUse(working)) }
        async let submodules = Result { () async throws(GitError) -> Bool in try await holdsSubmodules(record.path) }
        let (status, entries) = try await fingerprintedStatus(of: record.path)
        fingerprint.add(entries)
        fingerprint.add(status.oid)
        fingerprint.add(status.branch)
        fingerprint.add(status.upstream?.name)
        fingerprint.add(status.upstream?.isGone == true ? 1 : 0)
        fingerprint.add(status.ahead)
        fingerprint.add(status.behind)

        if status.dirty.changedPaths > 0 { risks.append(.uncommittedChanges(status.dirty)) }
        if status.dirty.untracked > 0 { risks.append(.untrackedFiles(status.dirty.untracked)) }
        let holdsSubmodules = try await submodules.get()
        fingerprint.add(holdsSubmodules ? 1 : 0)
        if holdsSubmodules { risks.append(.submodules) }

        if let oid = status.oid {
            async let unpushed = Result { () async throws(GitError) -> Int in
                status.isDetached ? 0 : try await countCommits(["rev-list", "--count", oid, "--not", "--remotes"], in: repository)
            }
            async let orphaned = Result { () async throws(GitError) -> Int in
                status.isDetached ? try await orphanedCommits(oid, otherHeads: otherHeads, in: repository) : 0
            }
            async let stashes = Result { () async throws(GitError) -> Int in
                status.stashCount > 0 ? try await stashCount(naming: status.branch, in: repository) : 0
            }
            let orphanCount = try await orphaned.get()
            let unpushedCount = try await unpushed.get()
            let stashTotal = try await stashes.get()
            fingerprint.add(orphanCount)
            fingerprint.add(unpushedCount)
            fingerprint.add(stashTotal)
            if orphanCount > 0 { risks.append(.orphanedCommits(orphanCount)) }
            if unpushedCount > 0 { risks.append(.unpushedCommits(unpushedCount)) }
            appendUpstreamRisk(status, to: &risks)
            if stashTotal > 0 { risks.append(.stashes(stashTotal)) }
        } else {
            appendUpstreamRisk(status, to: &risks)
        }
        return RemovalReport(worktree: record, blockers: blockers, risks: risks, fingerprint: fingerprint.value)
    }

    private func appendUpstreamRisk(_ status: BranchStatus, to risks: inout [RemovalReport.Risk]) {
        guard !status.isDetached else { return }
        switch status.upstream {
        case nil: risks.append(.noUpstream)
        case .gone(let name): risks.append(.upstreamGone(name))
        case .tracking: break
        }
    }

    /// Every untracked file is listed so its size and write time join the fingerprint.
    private func fingerprintedStatus(of root: String) async throws(GitError) -> (BranchStatus, UInt64) {
        let result = try await runGit(
            ["status", "--porcelain=v2", "--branch", "-z", "--untracked-files=all", "--ignore-submodules=none", "--show-stash"],
            in: root
        )
        var entries = Fingerprint()
        var path = Array(root.utf8)
        let prefix = path.count
        do {
            let status = try StatusParser.parse(result.output) { entry in
                entries.add(entry.record)
                path.removeSubrange(prefix...)
                path.append(UInt8(ascii: "/"))
                path.append(contentsOf: entry.path)
                path.append(0)
                var info = stat()
                let code = path.withUnsafeBufferPointer { bytes in
                    bytes.withMemoryRebound(to: CChar.self) { lstat($0.baseAddress, &info) }
                }
                if code == 0 {
                    entries.add(file: info)
                } else {
                    entries.add(-Int(errno))
                }
            }
            return (status, entries.value)
        } catch {
            throw .parse(error)
        }
    }

    /// git's own test before it refuses an unforced removal: a `modules` folder in the worktree's
    /// admin folder, or a gitlink whose folder holds a repository. Source: git's
    /// builtin/worktree.c, validate_no_submodules.
    private func holdsSubmodules(_ root: String) async throws(GitError) -> Bool {
        let modules = try await runGit(["rev-parse", "--path-format=absolute", "--git-path", "modules"], in: root)
        var bytes = modules.output
        if bytes.last == UInt8(ascii: "\n") { bytes.removeLast() }
        if FileCheck.isDirectory(String(decoding: bytes, as: UTF8.self)) { return true }
        let scan = GitlinkScan(root: root)
        _ = try await runGit(["ls-files", "--stage", "-z"], in: root, streamingOutput: { scan.feed($0) })
        do { return try scan.finish() > 0 } catch { throw .parse(error) }
    }

    private func orphanedCommits(_ head: String, otherHeads: [String], in repository: String) async throws(GitError) -> Int {
        try await countCommits(["rev-list", "--count", head, "--not", "--branches", "--tags", "--remotes"] + otherHeads, in: repository)
    }

    private func countCommits(_ arguments: [String], in repository: String) async throws(GitError) -> Int {
        let result = try await runGit(arguments, in: repository)
        do { return try parseCount(result.output) } catch { throw .parse(error) }
    }

    private func stashCount(naming branch: String?, in repository: String) async throws(GitError) -> Int {
        let result = try await runGit(["stash", "list", "-z", "--format=%gs"], in: repository)
        do { return try StashList.count(naming: branch, in: result.output) } catch { throw .parse(error) }
    }

    static func match(_ path: String, in list: [Worktree]) -> Worktree? {
        let wanted = PathText.trimmingTrailingSlashes(path)
        if let exact = list.first(where: { PathText.trimmingTrailingSlashes($0.path) == wanted }) { return exact }
        guard let resolved = FileCheck.realPath(wanted) else { return nil }
        return list.first { (FileCheck.realPath($0.path) ?? $0.path) == resolved }
    }
}

/// FNV-1a, 64 bits. A guard against honest change, not an adversary.
struct Fingerprint {
    private(set) var value: UInt64 = 0xCBF2_9CE4_8422_2325

    mutating func add(_ bytes: UnsafeRawBufferPointer) {
        for byte in bytes { value = (value ^ UInt64(byte)) &* 0x0000_0100_0000_01B3 }
    }

    mutating func add(_ number: Int) {
        withUnsafeBytes(of: Int64(number).littleEndian) { add($0) }
    }

    mutating func add(_ number: UInt64) {
        withUnsafeBytes(of: number.littleEndian) { add($0) }
    }

    mutating func add(_ text: String?) {
        guard var text else { return add(-1) }
        text.withUTF8 { add(UnsafeRawBufferPointer($0)) }
        add(text.utf8.count)
    }

    mutating func add(file info: stat) {
        add(Int(info.st_size))
        add(info.st_mtimespec.tv_sec)
        add(info.st_mtimespec.tv_nsec)
        add(info.st_ino)
        add(Int(info.st_mode))
    }
}

enum ProcessScan {
    /// Processes of other users are left out, since the kernel shows only this user's working directories.
    static func working(inside folder: String) -> [WorktreeProcess] {
        let root = FileCheck.realPath(folder) ?? PathText.trimmingTrailingSlashes(folder)
        let me = getpid()
        var pids = [pid_t](repeating: 0, count: max(0, Int(proc_listallpids(nil, 0))) + 64)
        let count = pids.withUnsafeMutableBytes { proc_listallpids($0.baseAddress, Int32($0.count)) }
        var found: [WorktreeProcess] = []
        for pid in pids.prefix(max(0, Int(count))) where pid > 0 && pid != me {
            var paths = proc_vnodepathinfo()
            guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &paths, Int32(MemoryLayout<proc_vnodepathinfo>.size)) > 0 else { continue }
            let directory = withUnsafeBytes(of: &paths.pvi_cdir.vip_path) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
            // A process that ended after its folder was read works nowhere.
            guard PathText.contains(root, directory), let info = bsdInfo(pid), !isOwnWork(info, of: me) else { continue }
            found.append(WorktreeProcess(pid: pid, name: name(of: info)))
        }
        return found.sorted { $0.pid < $1.pid }
    }

    /// Runner starts each child as the leader of a process group of its own, which what that child starts joins,
    /// so a group a child of this process leads is this process's work. A session's shell leads a session of its own.
    private static func isOwnWork(_ info: proc_bsdinfo, of me: pid_t) -> Bool {
        if info.pbi_ppid == UInt32(me) { return true }
        let group = pid_t(bitPattern: info.pbi_pgid)
        guard group > 0, group != pid_t(bitPattern: info.pbi_pid), let leader = bsdInfo(group) else { return false }
        return leader.pbi_ppid == UInt32(me)
    }

    private static func bsdInfo(_ pid: pid_t) -> proc_bsdinfo? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        return proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size ? info : nil
    }

    /// As proc_name reads it: the long name when the process has one, else the command.
    private static func name(of info: proc_bsdinfo) -> String {
        let long = withUnsafeBytes(of: info.pbi_name) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        guard long.isEmpty else { return long }
        return withUnsafeBytes(of: info.pbi_comm) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }
}
