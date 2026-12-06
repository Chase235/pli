public struct AheadBehind: Hashable, Sendable {
    public var ahead: Int
    public var behind: Int

    public init(ahead: Int, behind: Int) {
        self.ahead = ahead
        self.behind = behind
    }

    public static let zero = AheadBehind(ahead: 0, behind: 0)

    public var label: String { CountLabel.pair(ahead: ahead, behind: behind) }
}

public enum Upstream: Hashable, Sendable {
    /// `name` is short, such as `origin/main`.
    case tracking(name: String, counts: AheadBehind)
    /// Configured, but the ref no longer exists.
    case gone(name: String)

    public var name: String {
        switch self {
        case .tracking(let name, _), .gone(let name): name
        }
    }

    public var counts: AheadBehind {
        switch self {
        case .tracking(_, let counts): counts
        case .gone: .zero
        }
    }

    public var isGone: Bool {
        if case .gone = self { return true }
        return false
    }
}

public struct DirtyCounts: Hashable, Sendable {
    /// Tracked paths with any change, conflicts included. A path counts once here.
    public var changedPaths = 0
    public var staged = 0
    public var unstaged = 0
    public var conflicted = 0
    /// An untracked folder counts once unless git was asked to list every file.
    public var untracked = 0
    public var ignored = 0

    public init() {}

    public var total: Int { changedPaths + untracked }
    public var isClean: Bool { total == 0 }
}

public struct BranchStatus: Hashable, Sendable {
    /// `nil` before the first commit.
    public var oid: String?
    /// `nil` when HEAD is detached.
    public var branch: String?
    public var upstream: Upstream?
    /// Repository-wide, and only when `--show-stash` was passed.
    public var stashCount: Int
    public var dirty: DirtyCounts

    public init(oid: String?, branch: String?, upstream: Upstream?, stashCount: Int, dirty: DirtyCounts) {
        self.oid = oid
        self.branch = branch
        self.upstream = upstream
        self.stashCount = stashCount
        self.dirty = dirty
    }

    public var isDetached: Bool { branch == nil }
    public var isUnborn: Bool { oid == nil }
    public var ahead: Int { upstream?.counts.ahead ?? 0 }
    public var behind: Int { upstream?.counts.behind ?? 0 }
}

public struct Worktree: Hashable, Sendable {
    public var path: String
    /// `nil` for a bare repository or before the first commit.
    public var head: String?
    public var branch: String?
    public var isBare: Bool
    public var isDetached: Bool
    public var isLocked: Bool
    public var lockReason: String?
    /// The folder is gone; `git worktree prune` would drop the record.
    public var isPrunable: Bool
    public var prunableReason: String?
    /// Git lists the main worktree, or the bare repository, first.
    public var isMain: Bool

    public init(
        path: String, head: String? = nil, branch: String? = nil, isBare: Bool = false,
        isDetached: Bool = false, isLocked: Bool = false, lockReason: String? = nil,
        isPrunable: Bool = false, prunableReason: String? = nil, isMain: Bool = false
    ) {
        self.path = path
        self.head = head
        self.branch = branch
        self.isBare = isBare
        self.isDetached = isDetached
        self.isLocked = isLocked
        self.lockReason = lockReason
        self.isPrunable = isPrunable
        self.prunableReason = prunableReason
        self.isMain = isMain
    }
}

public struct Branch: Hashable, Sendable {
    public var name: String
    public var oid: String
    public var upstream: Upstream?
    public var worktreePath: String?
    /// Counts against the base ref the listing asked for.
    public var base: AheadBehind?

    public init(name: String, oid: String, upstream: Upstream? = nil, worktreePath: String? = nil, base: AheadBehind? = nil) {
        self.name = name
        self.oid = oid
        self.upstream = upstream
        self.worktreePath = worktreePath
        self.base = base
    }
}

public struct Repository: Hashable, Sendable {
    public var commonDirectory: String
    public var worktrees: [Worktree]

    public init(commonDirectory: String, worktrees: [Worktree]) {
        self.commonDirectory = commonDirectory
        self.worktrees = worktrees
    }

    public var main: Worktree? { worktrees.first(where: \.isMain) }

    public func worktree(at path: String) -> Worktree? {
        let target = PathText.trimmingTrailingSlashes(path)
        return worktrees.first { PathText.trimmingTrailingSlashes($0.path) == target }
    }

    /// The deepest root wins, since linked worktrees often sit inside the main one.
    public func worktree(containing path: String) -> Worktree? {
        var best: Worktree?
        for worktree in worktrees where !worktree.isBare && PathText.contains(worktree.path, path) {
            if best.map({ $0.path.utf8.count < worktree.path.utf8.count }) ?? true {
                best = worktree
            }
        }
        return best
    }

    public func worktrees(nestedIn path: String) -> [Worktree] {
        let root = PathText.trimmingTrailingSlashes(path)
        return worktrees.filter { worktree in
            let candidate = PathText.trimmingTrailingSlashes(worktree.path)
            return candidate != root && PathText.contains(root, candidate)
        }
    }
}

enum PathText {
    static func trimmingTrailingSlashes(_ path: String) -> String {
        var trimmed = Substring(path)
        while trimmed.count > 1, trimmed.hasSuffix("/") { trimmed = trimmed.dropLast() }
        return String(trimmed)
    }

    /// Resolves `.` and `..` by text alone. Git writes relative `gitdir` files under
    /// `worktree.useRelativePaths`, and the folder they name may no longer exist.
    static func normalized(_ path: String) -> String {
        var parts: [Substring] = []
        for part in path.split(separator: "/") {
            if part == "." { continue }
            if part == ".." {
                if !parts.isEmpty { parts.removeLast() }
                continue
            }
            parts.append(part)
        }
        return "/" + parts.joined(separator: "/")
    }

    static func contains(_ root: String, _ path: String) -> Bool {
        let root = trimmingTrailingSlashes(root)
        let path = trimmingTrailingSlashes(path)
        if path == root { return true }
        if root == "/" { return path.hasPrefix("/") }
        return path.hasPrefix(root + "/")
    }
}
