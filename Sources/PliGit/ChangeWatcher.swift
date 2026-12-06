import CoreServices
import Darwin
import Dispatch
import Foundation
import os

public enum WatchKind: Hashable, Sendable {
    case gitDirectory, worktree
}

public struct DebounceTiming: Hashable, Sendable {
    /// Deliver once events have stopped for this long.
    public var quiet: Duration
    /// Deliver no later than this after the first event, even if events never stop.
    public var cap: Duration

    public init(quiet: Duration, cap: Duration) {
        self.quiet = quiet
        self.cap = cap
    }

    public static let gitDirectory = DebounceTiming(quiet: .milliseconds(100), cap: .seconds(1))
    public static let worktree = DebounceTiming(quiet: .milliseconds(300), cap: .seconds(3))

    public static func standard(for kind: WatchKind) -> DebounceTiming {
        kind == .gitDirectory ? .gitDirectory : .worktree
    }
}

public struct GitChanges: OptionSet, Hashable, Sendable {
    public let rawValue: UInt16
    public init(rawValue: UInt16) { self.rawValue = rawValue }

    public static let files = GitChanges(rawValue: 1 << 0)
    public static let ignoreRules = GitChanges(rawValue: 1 << 1)
    public static let worktrees = GitChanges(rawValue: 1 << 2)
    public static let head = GitChanges(rawValue: 1 << 3)
    public static let index = GitChanges(rawValue: 1 << 4)
    public static let refs = GitChanges(rawValue: 1 << 5)
    public static let stash = GitChanges(rawValue: 1 << 6)
    public static let config = GitChanges(rawValue: 1 << 7)
    /// A merge, rebase, cherry-pick, revert or bisect started or ended.
    public static let operation = GitChanges(rawValue: 1 << 8)
    public static let other = GitChanges(rawValue: 1 << 9)
    /// A folder appeared, which may be ignored build output that only a fresh listing of ignored folders names.
    public static let folders = GitChanges(rawValue: 1 << 10)
}

public struct ChangeBatch: Hashable, Sendable {
    public var root: String
    public var kind: WatchKind
    public var changes: GitChanges = []
    /// Admin folder names under `worktrees/` whose HEAD, index or state changed.
    public var linkedWorktrees: Set<String> = []
    public var mainWorktree = false
    public var eventCount = 0
    /// The FSEvents id of the batch's last event. A watcher started `since` it replays every change that followed.
    public var lastEventID: UInt64 = 0
    /// Events were dropped. Reread everything this stream covers.
    public var needsRescan = false
    /// The root moved or was deleted; a worktree stream misses a parent folder's move.
    public var rootChanged = false

    public init(root: String, kind: WatchKind) {
        self.root = root
        self.kind = kind
    }
}

public enum WatchError: Error, Hashable, Sendable {
    case notADirectory(String)
    case streamFailed(String)
}

extension Repository {
    /// Maps the admin folder names a git directory batch reports to worktree paths. Git derives
    /// a name from the folder's basename and numbers duplicates, so only each admin folder's
    /// `gitdir` file says which worktree it is. That file outlives a deleted worktree folder.
    public func linkedWorktreePathsByAdminID() -> [String: String] {
        let admin = commonDirectory + "/worktrees"
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: admin) else { return [:] }
        var paths: [String: String] = [:]
        for name in names {
            let folder = admin + "/" + name
            guard let data = FileManager.default.contents(atPath: folder + "/gitdir") else { continue }
            var pointer = trimmedText(Array(data))
            if !pointer.hasPrefix("/") { pointer = folder + "/" + pointer }
            var path = PathText.normalized(pointer)
            if path.hasSuffix("/.git") { path.removeLast(5) }
            if let listed = worktrees.first(where: { $0.path == path }) {
                paths[name] = listed.path
                continue
            }
            let resolved = FileCheck.realPath(path)
            let listed = resolved.flatMap { target in worktrees.first { FileCheck.realPath($0.path) == target } }
            paths[name] = listed?.path ?? path
        }
        return paths
    }
}

/// One FSEvents stream on one root. Events arm a one-shot timer that delivers a single batch
/// after the quiet period or at the cap, then goes away, so nothing runs while nothing changes.
/// FSEvents latency does not fold bursts on macOS 27, which is why the folding happens here.
public final class ChangeWatcher: Sendable {
    public let root: String
    public let kind: WatchKind
    private let stream: WatchStream

    /// The handler runs on the watcher's own serial queue. `excluding` takes absolute folders: the ignored ones
    /// `ignoredDirectories(in:)` lists, then linked worktrees nested inside this one. The first six outermost
    /// go to the kernel, after .git and node_modules. With `since`, a batch's `lastEventID`, the stream first
    /// replays what changed after that batch.
    public init(
        root: String, kind: WatchKind, excluding: [String] = [], timing: DebounceTiming? = nil, since: UInt64? = nil,
        handler: @escaping @Sendable (ChangeBatch) -> Void
    ) throws(WatchError) {
        var info = stat()
        guard root.hasPrefix("/"), let canonical = FileCheck.realPath(root), stat(canonical, &info) == 0,
              info.st_mode & S_IFMT == S_IFDIR
        else { throw .notADirectory(root) }
        self.root = canonical
        self.kind = kind
        stream = WatchStream(
            root: canonical, given: root, identity: (info.st_dev, info.st_ino), kind: kind, excluding: excluding,
            timing: timing ?? .standard(for: kind), handler: handler
        )
        try stream.start(since: since ?? FSEventStreamEventId(kFSEventStreamEventIdSinceNow))
    }

    /// No handler call starts after this returns. Safe from any thread, the handler included. From any other
    /// thread it waits for a handler call already running, so a handler must not wait on a thread that stops it.
    public func stop() { stream.stop() }

    var hasPendingTimer: Bool { stream.hasPendingTimer }

    var delivered: (callbacks: Int, events: Int) { stream.delivered }

    deinit { stream.stop() }
}

struct Debounce {
    let quiet: UInt64
    let cap: UInt64
    private(set) var first: UInt64?
    private(set) var last: UInt64?

    init(_ timing: DebounceTiming) {
        quiet = timing.quiet.nanoseconds
        cap = timing.cap.nanoseconds
    }

    var deadline: UInt64? {
        guard let first, let last else { return nil }
        return min(last &+ quiet, first &+ cap)
    }

    mutating func record(at now: UInt64) -> UInt64 {
        let start = first ?? now
        first = start
        last = now
        return min(now &+ quiet, start &+ cap)
    }

    mutating func reset() {
        first = nil
        last = nil
    }
}

extension Duration {
    var nanoseconds: UInt64 {
        let (seconds, attoseconds) = components
        guard seconds >= 0 else { return 0 }
        let (whole, overflow) = UInt64(seconds).multipliedReportingOverflow(by: 1_000_000_000)
        return overflow ? .max : whole &+ UInt64(max(0, attoseconds) / 1_000_000_000)
    }
}

/// @unchecked Sendable: every mutable property is touched only on `queue`, except `stopped`,
/// which has its own lock.
final class WatchStream: @unchecked Sendable {
    private static let rescanFlags = FSEventStreamEventFlags(
        kFSEventStreamEventFlagMustScanSubDirs | kFSEventStreamEventFlagUserDropped
            | kFSEventStreamEventFlagKernelDropped | kFSEventStreamEventFlagMount | kFSEventStreamEventFlagUnmount
    )
    private static let skippedFlags = FSEventStreamEventFlags(
        kFSEventStreamEventFlagHistoryDone | kFSEventStreamEventFlagEventIdsWrapped
    )
    private static let contentFlags = FSEventStreamEventFlags(
        kFSEventStreamEventFlagItemCreated | kFSEventStreamEventFlagItemRemoved | kFSEventStreamEventFlagItemRenamed
            | kFSEventStreamEventFlagItemModified | kFSEventStreamEventFlagItemInodeMetaMod
            | kFSEventStreamEventFlagItemChangeOwner | kFSEventStreamEventFlagItemCloned
    )
    /// macOS writes provenance xattrs on its own; git's fsmonitor drops these events too.
    private static let metadataFlags = FSEventStreamEventFlags(
        kFSEventStreamEventFlagItemXattrMod | kFSEventStreamEventFlagItemFinderInfoMod
    )
    private static let goneFlags = FSEventStreamEventFlags(kFSEventStreamEventFlagItemRemoved | kFSEventStreamEventFlagItemRenamed)
    private static let newFolderFlags = FSEventStreamEventFlags(kFSEventStreamEventFlagItemCreated | kFSEventStreamEventFlagItemIsDir)
    private static let queueKey = DispatchSpecificKey<ObjectIdentifier>()

    /// Flags are hints: fseventsd can fold an earlier creation into a later xattr event,
    /// which then counts as content. That costs one extra status, never a wrong row.
    static func isMetadataOnly(_ flag: FSEventStreamEventFlags) -> Bool {
        flag & contentFlags == 0 && flag & metadataFlags != 0
    }

    let queue = DispatchQueue(label: "pli.git.watch", qos: .utility)
    private let rootPath: String
    private let root: [UInt8]
    private let identity: (device: dev_t, inode: ino_t)
    private let kind: WatchKind
    private let handler: @Sendable (ChangeBatch) -> Void
    private let excludedNames: [[UInt8]]
    private let excludedPrefixes: [[UInt8]]
    private let kernelExclusions: [String]
    private let stopped = OSAllocatedUnfairLock(initialState: false)
    private var debounce: Debounce
    private var pending: ChangeBatch?
    private var timer: DispatchSourceTimer?
    private var stream: FSEventStreamRef?
    /// The callback drops excluded paths as well, so only this count shows what the kernel's exclusions kept out.
    private var deliveries = (callbacks: 0, events: 0)

    init(
        root: String, given: String, identity: (dev_t, ino_t), kind: WatchKind, excluding: [String],
        timing: DebounceTiming, handler: @escaping @Sendable (ChangeBatch) -> Void
    ) {
        rootPath = root
        self.root = Array(root.utf8)
        self.identity = identity
        self.kind = kind
        self.handler = handler
        debounce = Debounce(timing)

        switch kind {
        case .gitDirectory:
            excludedNames = []
            excludedPrefixes = []
            kernelExclusions = ["objects", "logs", "wt", "lfs", "modules", "rr-cache", "hooks"].map { root + "/" + $0 }
        case .worktree:
            let folders = excluding.compactMap { Self.inside(root, given: given, $0) }
            excludedNames = PathClassifier.defaultExcludedNames.map { Array($0.utf8) }
            excludedPrefixes = folders.map { Array($0.utf8) }
            kernelExclusions = Self.kernelFolders(folders).map { root + "/" + $0 }
        }
        queue.setSpecific(key: Self.queueKey, value: ObjectIdentifier(self))
    }

    /// FSEvents honors eight exclusions at most, and a ninth turns them all off, so a folder another one covers
    /// gives up its slot. The callback drops whatever is left past the eighth.
    static func kernelFolders(_ folders: [String]) -> [String] {
        let listed = LoginEnvironment.unique(PathClassifier.defaultExcludedNames + folders)
        let all = Set(listed)
        var kept: [String] = []
        for folder in listed where !hasListedAncestor(folder, in: all) {
            kept.append(folder)
            if kept.count == 8 { break }
        }
        return kept
    }

    private static func hasListedAncestor(_ folder: String, in listed: Set<String>) -> Bool {
        var end = folder.endIndex
        while let slash = folder[..<end].lastIndex(of: "/") {
            if slash > folder.startIndex, listed.contains(String(folder[..<slash])) { return true }
            end = slash
        }
        return false
    }

    /// The part of `path` under `root`, accepting a path spelled through a symlink of the root.
    private static func inside(_ root: String, given: String, _ path: String) -> String? {
        var absolute = FileCheck.realPath(path) ?? PathText.trimmingTrailingSlashes(path)
        let spelled = PathText.trimmingTrailingSlashes(given)
        if !absolute.hasPrefix(root + "/"), absolute.hasPrefix(spelled + "/") {
            absolute = root + absolute.dropFirst(spelled.count)
        }
        guard absolute.hasPrefix(root + "/") else { return nil }
        return String(absolute.dropFirst(root.count + 1))
    }

    func start(since: FSEventStreamEventId) throws(WatchError) {
        let started: Result<Void, WatchError> = queue.sync {
            var context = FSEventStreamContext(
                version: 0, info: Unmanaged.passUnretained(self).toOpaque(),
                retain: { info in
                    guard let info else { return nil }
                    _ = Unmanaged<WatchStream>.fromOpaque(info).retain()
                    return info
                },
                release: { info in
                    guard let info else { return }
                    Unmanaged<WatchStream>.fromOpaque(info).release()
                },
                copyDescription: nil
            )
            // WatchRoot holds a descriptor on every folder above the root, which a stream per worktree cannot afford.
            let watchRoot = kind == .gitDirectory ? kFSEventStreamCreateFlagWatchRoot : 0
            let flags = FSEventStreamCreateFlags(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagNoDefer | watchRoot)
            let latency: CFTimeInterval = 0.05
            guard let created = FSEventStreamCreate(
                kCFAllocatorDefault,
                { _, info, count, paths, flags, ids in
                    guard let info else { return }
                    Unmanaged<WatchStream>.fromOpaque(info).takeUnretainedValue()
                        .receive(count: count, paths: paths, flags: flags, ids: ids)
                },
                &context, [rootPath] as CFArray, since, latency, flags
            ) else { return .failure(.streamFailed("FSEventStreamCreate returned nothing")) }
            FSEventStreamSetDispatchQueue(created, queue)
            if !kernelExclusions.isEmpty { _ = FSEventStreamSetExclusionPaths(created, kernelExclusions as CFArray) }
            guard FSEventStreamStart(created) else {
                FSEventStreamInvalidate(created)
                FSEventStreamRelease(created)
                return .failure(.streamFailed("FSEventStreamStart failed"))
            }
            stream = created
            return .success(())
        }
        try started.get()
    }

    func stop() {
        let already = stopped.withLock { state in
            defer { state = true }
            return state
        }
        if DispatchQueue.getSpecific(key: Self.queueKey) == ObjectIdentifier(self) {
            if !already { queue.async { self.teardown() } }
            return
        }
        // fire() reads the flag and then calls the handler, so one that read it just before it was set is waited out.
        queue.sync { if !already { teardown() } }
    }

    var hasPendingTimer: Bool {
        if DispatchQueue.getSpecific(key: Self.queueKey) == ObjectIdentifier(self) { return timer != nil }
        return queue.sync { timer != nil }
    }

    var delivered: (callbacks: Int, events: Int) {
        if DispatchQueue.getSpecific(key: Self.queueKey) == ObjectIdentifier(self) { return deliveries }
        return queue.sync { deliveries }
    }

    private var isStopped: Bool { stopped.withLock { $0 } }

    private func teardown() {
        cancelTimer()
        pending = nil
        debounce.reset()
        if let stream {
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
            self.stream = nil
        }
    }

    private func receive(
        count: Int, paths: UnsafeMutableRawPointer, flags: UnsafePointer<FSEventStreamEventFlags>,
        ids: UnsafePointer<FSEventStreamEventId>
    ) {
        deliveries.callbacks += 1
        deliveries.events += count
        guard !isStopped else { return }
        let names = paths.assumingMemoryBound(to: UnsafePointer<CChar>.self)
        let resumed = pending != nil
        var batch = pending ?? ChangeBatch(root: rootPath, kind: kind)
        pending = nil
        var relevant = 0
        for index in 0..<count {
            let flag = flags[index]
            batch.lastEventID = max(batch.lastEventID, ids[index])
            if flag & Self.skippedFlags != 0 { continue }
            if flag & Self.rescanFlags != 0 {
                batch.needsRescan = true
                relevant += 1
                continue
            }
            if flag & FSEventStreamEventFlags(kFSEventStreamEventFlagRootChanged) != 0 {
                batch.rootChanged = true
                relevant += 1
                continue
            }
            if Self.isMetadataOnly(flag) { continue }
            let name = names[index]
            let full = UnsafeRawBufferPointer(start: UnsafeRawPointer(name), count: strlen(name))
            guard let relative = relativePath(full) else {
                batch.changes.insert(.other)
                relevant += 1
                continue
            }
            // Without WatchRoot the root's own removal or rename arrives as an event on the root path, and fseventsd
            // can fold an older creation into its flags, so the root's identity decides.
            if relative.isEmpty {
                guard flag & Self.goneFlags != 0, !rootIsIntact() else { continue }
                batch.rootChanged = true
                relevant += 1
                continue
            }
            switch kind {
            case .worktree:
                let changes = PathClassifier.worktree(
                    relative, newFolder: flag & Self.newFolderFlags == Self.newFolderFlags,
                    excludedNames: excludedNames, excludedPrefixes: excludedPrefixes
                )
                if changes.isEmpty { continue }
                batch.changes.formUnion(changes)
            case .gitDirectory:
                let found = PathClassifier.gitDirectory(relative)
                if found.changes.isEmpty { continue }
                batch.changes.formUnion(found.changes)
                if found.mainWorktree { batch.mainWorktree = true }
                if let id = found.linkedWorktree { batch.linkedWorktrees.insert(String(decoding: id, as: UTF8.self)) }
            }
            relevant += 1
        }
        guard relevant > 0 else {
            if resumed { pending = batch }
            return
        }
        batch.eventCount += relevant
        pending = batch
        arm()
    }

    private func rootIsIntact() -> Bool {
        var info = stat()
        return lstat(rootPath, &info) == 0 && info.st_dev == identity.device && info.st_ino == identity.inode
    }

    /// `nil` when FSEvents reports a path outside the root, which only a rename of the root does.
    private func relativePath(_ path: UnsafeRawBufferPointer) -> UnsafeRawBufferPointer? {
        guard path.count >= root.count, let base = path.baseAddress else { return nil }
        let same = root.withUnsafeBytes { memcmp(base, $0.baseAddress, root.count) == 0 }
        guard same else { return nil }
        if path.count == root.count { return UnsafeRawBufferPointer(start: base, count: 0) }
        guard path[root.count] == UInt8(ascii: "/") else { return nil }
        return UnsafeRawBufferPointer(rebasing: path[(root.count + 1)...])
    }

    private func arm() {
        let deadline = DispatchTime(uptimeNanoseconds: debounce.record(at: DispatchTime.now().uptimeNanoseconds))
        if let timer {
            timer.schedule(deadline: deadline, repeating: .never, leeway: .milliseconds(5))
            return
        }
        let source = DispatchSource.makeTimerSource(queue: queue)
        source.setEventHandler { [weak self] in self?.fire() }
        source.schedule(deadline: deadline, repeating: .never, leeway: .milliseconds(5))
        timer = source
        source.resume()
    }

    private func fire() {
        guard let deadline = debounce.deadline else { return cancelTimer() }
        if DispatchTime.now().uptimeNanoseconds &+ 2_000_000 < deadline {
            timer?.schedule(deadline: DispatchTime(uptimeNanoseconds: deadline), repeating: .never, leeway: .milliseconds(5))
            return
        }
        let batch = pending
        pending = nil
        debounce.reset()
        cancelTimer()
        if let batch, !isStopped { handler(batch) }
    }

    private func cancelTimer() {
        timer?.cancel()
        timer = nil
    }
}

struct GitPathClass {
    var changes: GitChanges = []
    var linkedWorktree: UnsafeRawBufferPointer?
    var mainWorktree = false
}

/// Classifies one event path, relative to its root, without allocating.
enum PathClassifier {
    /// Build output is excluded by ignore status, since dist/ or build/ can hold tracked files.
    static let defaultExcludedNames = [".git", "node_modules"]

    /// The kernel keeps out only the root's own node_modules, so one that appears deeper, as in a package of a
    /// workspace, raises `.folders` alone: only a fresh listing of the ignored folders can give it a kernel slot.
    static func worktree(
        _ path: UnsafeRawBufferPointer, newFolder: Bool, excludedNames: [[UInt8]], excludedPrefixes: [[UInt8]]
    ) -> GitChanges {
        guard !path.isEmpty else { return [] }
        for prefix in excludedPrefixes where startsWithFolder(path, prefix) { return [] }
        var start = 0
        var lastStart = 0
        for index in 0...path.count where index == path.count || path[index] == UInt8(ascii: "/") {
            let component = UnsafeRawBufferPointer(rebasing: path[start..<index])
            if excludedNames.contains(where: { component.elementsEqual($0) }) {
                return newFolder && index == path.count ? .folders : []
            }
            lastStart = start
            start = index + 1
        }
        let last = ByteText(bytes: path)
        var changes: GitChanges = last.equals(lastStart..<path.count, ".gitignore") ? [.files, .ignoreRules] : .files
        if newFolder { changes.insert(.folders) }
        return changes
    }

    static func gitDirectory(_ path: UnsafeRawBufferPointer) -> GitPathClass {
        let text = ByteText(bytes: path)
        let parts = Parts(path)
        var result = GitPathClass()
        guard let top = parts.first, !isLock(text, parts.last) else { return result }
        for name in ignoredTopLevel where text.equals(top, name) { return result }

        if text.equals(top, "worktrees") {
            guard let id = parts.second else {
                result.changes = .worktrees
                return result
            }
            guard let entry = parts.third else {
                result.changes = .worktrees
                result.linkedWorktree = text.slice(id)
                return result
            }
            let changes: GitChanges
            if text.equals(entry, "locked") || text.equals(entry, "gitdir") {
                changes = .worktrees
            } else if text.equals(entry, "HEAD") {
                changes = .head
            } else if text.equals(entry, "index") {
                changes = .index
            } else if isOperation(text, entry) {
                changes = .operation
            } else if text.equals(entry, "config.worktree") {
                changes = .config
            } else if text.equals(entry, "reftable") {
                changes = .refs
            } else if isNoise(text, entry) || text.equals(entry, "logs") || text.equals(entry, "refs") || text.equals(entry, "commondir") {
                return result
            } else {
                changes = .other
            }
            result.changes = changes
            result.linkedWorktree = text.slice(id)
            return result
        }

        if parts.count == 1 {
            if text.equals(top, "HEAD") {
                result.changes = .head
                result.mainWorktree = true
            } else if text.equals(top, "index") {
                result.changes = .index
                result.mainWorktree = true
            } else if isOperation(text, top) {
                result.changes = .operation
                result.mainWorktree = true
            } else if text.equals(top, "packed-refs") || text.equals(top, "shallow") || text.equals(top, "refs") || text.equals(top, "reftable") {
                result.changes = .refs
            } else if text.equals(top, "config") || text.equals(top, "config.worktree") {
                result.changes = .config
            } else if !isNoise(text, top), !text.equals(top, "description") {
                result.changes = .other
            }
            return result
        }

        if text.equals(top, "refs") {
            let stash = parts.count == 2 && parts.second.map { text.equals($0, "stash") } == true
            result.changes = stash ? .stash : .refs
        } else if text.equals(top, "reftable") {
            result.changes = .refs
        } else if text.equals(top, "info") {
            if let second = parts.second, text.equals(second, "exclude") {
                result.changes = .ignoreRules
            } else if let second = parts.second, text.equals(second, "sparse-checkout") {
                result.changes = .index
            } else {
                result.changes = .other
            }
        } else if isOperation(text, top) {
            result.changes = .operation
            result.mainWorktree = true
        } else {
            result.changes = .other
        }
        return result
    }

    private static let ignoredTopLevel: [StaticString] = ["objects", "logs", "wt", "lfs", "modules", "rr-cache", "hooks"]

    private static func isLock(_ text: ByteText, _ range: Range<Int>) -> Bool {
        range.count > 5 && text.equals((range.upperBound - 5)..<range.upperBound, ".lock")
    }

    private static func isNoise(_ text: ByteText, _ range: Range<Int>) -> Bool {
        text.equals(range, "COMMIT_EDITMSG") || text.equals(range, "ORIG_HEAD") || text.equals(range, "FETCH_HEAD")
            || text.equals(range, "AUTO_MERGE") || text.hasPrefix("gc.", in: range)
    }

    private static func isOperation(_ text: ByteText, _ range: Range<Int>) -> Bool {
        text.hasPrefix("MERGE_", in: range) || text.hasPrefix("BISECT_", in: range)
            || text.equals(range, "CHERRY_PICK_HEAD") || text.equals(range, "REVERT_HEAD")
            || text.equals(range, "rebase-merge") || text.equals(range, "rebase-apply") || text.equals(range, "sequencer")
    }

    private static func startsWithFolder(_ path: UnsafeRawBufferPointer, _ prefix: [UInt8]) -> Bool {
        guard path.count >= prefix.count, path.prefix(prefix.count).elementsEqual(prefix) else { return false }
        return path.count == prefix.count || path[prefix.count] == UInt8(ascii: "/")
    }

    /// The first three components and the last one.
    private struct Parts {
        private(set) var first: Range<Int>?
        private(set) var second: Range<Int>?
        private(set) var third: Range<Int>?
        private(set) var last = 0..<0
        private(set) var count = 0

        init(_ path: UnsafeRawBufferPointer) {
            var start = 0
            for index in 0...path.count where index == path.count || path[index] == UInt8(ascii: "/") {
                if index > start {
                    let range = start..<index
                    switch count {
                    case 0: first = range
                    case 1: second = range
                    case 2: third = range
                    default: break
                    }
                    count += 1
                    last = range
                }
                start = index + 1
            }
        }
    }
}
