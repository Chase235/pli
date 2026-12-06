import Darwin

extension Worktree {
    /// Parses `git worktree list --porcelain -z`. Grammar: git's Documentation/git-worktree.adoc.
    public static func parseList(_ output: [UInt8]) throws(ParseError) -> [Worktree] {
        try output.withByteText { (text) throws(ParseError) -> [Worktree] in
            try WorktreeListParser.parse(text)
        }
    }
}

extension Branch {
    /// Every field ends in NUL because a worktree path may hold a newline. Git still ends each ref with one.
    public static func listFormat(base: String?) -> String {
        var format = "%(refname)%00%(objectname)%00%(upstream)%00%(upstream:track,nobracket)%00%(worktreepath)%00"
        if let base { format += "%(ahead-behind:\(base))%00" }
        return format
    }

    public static func parseList(_ output: [UInt8], includesBase: Bool) throws(ParseError) -> [Branch] {
        try output.withByteText { (text) throws(ParseError) -> [Branch] in
            try BranchListParser.parse(text, includesBase: includesBase)
        }
    }
}

extension AheadBehind {
    /// Parses `rev-list --left-right --count base...head`, whose left count is behind and right is ahead.
    public static func parseLeftRightCount(_ output: [UInt8]) throws(ParseError) -> AheadBehind {
        try output.withByteText { (text) throws(ParseError) -> AheadBehind in
            let end = trimmedEnd(text)
            guard let tab = text.firstIndex(of: UInt8(ascii: "\t"), in: 0..<end),
                  let behind = text.decimal(0..<tab),
                  let ahead = text.decimal((tab + 1)..<end)
            else { throw ParseError(.revList, at: 0, "expected two counts separated by a tab") }
            return AheadBehind(ahead: ahead, behind: behind)
        }
    }
}

/// Parses a single count, as `rev-list --count` prints it.
func parseCount(_ output: [UInt8]) throws(ParseError) -> Int {
    try output.withByteText { (text) throws(ParseError) -> Int in
        guard let count = text.decimal(0..<trimmedEnd(text)) else {
            throw ParseError(.revList, at: 0, "expected one count")
        }
        return count
    }
}

/// Drops exactly one trailing newline.
private func trimmedEnd(_ text: ByteText) -> Int {
    text.count > 0 && text[text.count - 1] == UInt8(ascii: "\n") ? text.count - 1 : text.count
}

enum WorktreeListParser {
    private static func fail(_ offset: Int, _ reason: String) -> ParseError {
        ParseError(.worktreeList, at: offset, reason)
    }

    static func parse(_ text: ByteText) throws(ParseError) -> [Worktree] {
        var list: [Worktree] = []
        var current: Worktree?
        var position = 0
        let end = text.count

        while position < end {
            guard let nul = text.firstIndex(of: 0, in: position..<end) else {
                throw fail(position, "record does not end in NUL")
            }
            let record = position..<nul
            position = nul + 1
            if record.isEmpty {
                if let finished = current { list.append(finished) }
                current = nil
                continue
            }
            let gap = text.firstIndex(of: UInt8(ascii: " "), in: record)
            let key = record.lowerBound..<(gap ?? record.upperBound)
            let value = gap.map { ($0 + 1)..<record.upperBound }

            if text.equals(key, "worktree") {
                if let finished = current { list.append(finished) }
                guard let value, !value.isEmpty, let path = text.string(value), path.hasPrefix("/") else {
                    throw fail(record.lowerBound, "worktree record needs an absolute path")
                }
                current = Worktree(path: path, isMain: list.isEmpty)
                continue
            }
            guard current != nil else { throw fail(record.lowerBound, "attribute before any worktree record") }

            if text.equals(key, "HEAD") {
                guard let value, let oid = text.objectID(value) else { throw fail(record.lowerBound, "invalid HEAD") }
                current?.head = ObjectName.isNull(oid) ? nil : oid
            } else if text.equals(key, "branch") {
                guard let value, var name = text.string(value) else { throw fail(record.lowerBound, "invalid branch") }
                if name.hasPrefix("refs/heads/") { name.removeFirst("refs/heads/".count) }
                guard !name.isEmpty else { throw fail(record.lowerBound, "invalid branch") }
                current?.branch = name
            } else if text.equals(key, "bare") {
                current?.isBare = true
            } else if text.equals(key, "detached") {
                current?.isDetached = true
            } else if text.equals(key, "locked") {
                current?.isLocked = true
                current?.lockReason = try reason(text, value, record)
            } else if text.equals(key, "prunable") {
                current?.isPrunable = true
                current?.prunableReason = try reason(text, value, record)
            }
        }
        if let finished = current { list.append(finished) }
        return list
    }

    private static func reason(_ text: ByteText, _ value: Range<Int>?, _ record: Range<Int>) throws(ParseError) -> String? {
        guard let value, !value.isEmpty else { return nil }
        guard let reason = text.string(value) else { throw fail(record.lowerBound, "reason is not UTF-8") }
        return reason
    }
}

enum BranchListParser {
    private static func fail(_ offset: Int, _ reason: String) -> ParseError {
        ParseError(.branchList, at: offset, reason)
    }

    static func parse(_ text: ByteText, includesBase: Bool) throws(ParseError) -> [Branch] {
        let fieldCount = includesBase ? 6 : 5
        var fields = [Range<Int>](repeating: 0..<0, count: 6)
        var branches: [Branch] = []
        var position = 0
        let end = text.count

        while position < end {
            let start = position
            for index in 0..<fieldCount {
                guard let nul = text.firstIndex(of: 0, in: position..<end) else {
                    throw fail(start, "ref is missing a field")
                }
                fields[index] = position..<nul
                position = nul + 1
            }
            guard position < end, text[position] == UInt8(ascii: "\n") else {
                throw fail(start, "ref does not end in a newline")
            }
            position += 1
            branches.append(try branch(text, fields, includesBase: includesBase, at: start))
        }
        return branches
    }

    private static func branch(_ text: ByteText, _ fields: [Range<Int>], includesBase: Bool, at start: Int) throws(ParseError) -> Branch {
        guard !fields[0].isEmpty, var name = text.string(fields[0]) else { throw fail(start, "invalid ref name") }
        if name.hasPrefix("refs/heads/") { name.removeFirst("refs/heads/".count) }
        guard !name.isEmpty else { throw fail(start, "invalid ref name") }
        guard let oid = text.objectID(fields[1]) else { throw fail(start, "invalid object name") }
        guard let track = track(text, fields[3]) else { throw fail(start, "invalid upstream tracking text") }

        var upstream: Upstream?
        if !fields[2].isEmpty {
            guard let ref = text.string(fields[2]) else { throw fail(start, "invalid upstream") }
            let short = shortName(ref)
            upstream = track.gone ? .gone(name: short) : .tracking(name: short, counts: track.counts)
        } else if !fields[3].isEmpty {
            throw fail(start, "tracking text without an upstream")
        }

        var worktreePath: String?
        if !fields[4].isEmpty {
            guard let path = text.string(fields[4]), path.hasPrefix("/") else { throw fail(start, "invalid worktree path") }
            worktreePath = path
        }

        var base: AheadBehind?
        if includesBase {
            let field = fields[5]
            guard let gap = text.firstIndex(of: UInt8(ascii: " "), in: field),
                  let ahead = text.decimal(field.lowerBound..<gap),
                  let behind = text.decimal((gap + 1)..<field.upperBound)
            else { throw fail(start, "invalid base counts") }
            base = AheadBehind(ahead: ahead, behind: behind)
        }
        return Branch(name: name, oid: oid, upstream: upstream, worktreePath: worktreePath, base: base)
    }

    private static func shortName(_ ref: String) -> String {
        for prefix in ["refs/remotes/", "refs/heads/"] where ref.hasPrefix(prefix) && ref.count > prefix.count {
            return String(ref.dropFirst(prefix.count))
        }
        return ref
    }

    /// `%(upstream:track,nobracket)` prints nothing in sync, `gone`, or `ahead N`, `behind M` joined by a comma.
    private static func track(_ text: ByteText, _ range: Range<Int>) -> (counts: AheadBehind, gone: Bool)? {
        if range.isEmpty { return (.zero, false) }
        if text.equals(range, "gone") { return (.zero, true) }
        var ahead: Int?
        var behind: Int?
        var cursor = range.lowerBound
        while true {
            let partEnd = text.firstIndex(of: UInt8(ascii: ","), in: cursor..<range.upperBound) ?? range.upperBound
            let part = cursor..<partEnd
            if text.hasPrefix("ahead ", in: part) {
                guard ahead == nil, let count = text.decimal((part.lowerBound + 6)..<part.upperBound) else { return nil }
                ahead = count
            } else if text.hasPrefix("behind ", in: part) {
                guard behind == nil, let count = text.decimal((part.lowerBound + 7)..<part.upperBound) else { return nil }
                behind = count
            } else {
                return nil
            }
            if partEnd == range.upperBound { break }
            guard partEnd + 2 < range.upperBound, text[partEnd + 1] == UInt8(ascii: " ") else { return nil }
            cursor = partEnd + 2
        }
        return (AheadBehind(ahead: ahead ?? 0, behind: behind ?? 0), false)
    }
}

enum StashList {
    /// Counts entries whose subject names `branch`, or the detached marker when `branch` is nil.
    /// Git writes `WIP on <branch>: ...` or `On <branch>: ...`.
    static func count(naming branch: String?, in output: [UInt8]) throws(ParseError) -> Int {
        let name = branch ?? "(no branch)"
        let wip = Array("WIP on \(name): ".utf8)
        let plain = Array("On \(name): ".utf8)
        return try output.withByteText { (text) throws(ParseError) -> Int in
            var count = 0
            var position = 0
            while position < text.count {
                guard let nul = text.firstIndex(of: 0, in: position..<text.count) else {
                    throw ParseError(.stashList, at: position, "entry does not end in NUL")
                }
                let record = text.slice(position..<nul)
                if record.starts(with: wip) || record.starts(with: plain) { count += 1 }
                position = nul + 1
            }
            return count
        }
    }
}

enum IndexList {
    static func populatedGitlinks(_ output: [UInt8], under root: String) throws(ParseError) -> Int {
        let scan = GitlinkScan(root: root)
        output.withUnsafeBytes { scan.feed($0) }
        return try scan.finish()
    }
}

/// Splits NUL-terminated records across the pieces a pipe delivers, holding at most one partial record.
struct RecordSplitter {
    static let longestRecord = 1 << 20

    private var carry: [UInt8] = []
    private(set) var consumed = 0
    private(set) var overflowed = false

    var endsMidRecord: Bool { !carry.isEmpty }

    /// Calls `body` with each whole record, without its NUL, and the record's offset in the stream.
    mutating func split(_ bytes: UnsafeRawBufferPointer, _ body: (UnsafeRawBufferPointer, Int) -> Void) {
        guard let base = bytes.baseAddress, !overflowed else { return }
        var start = 0
        while start < bytes.count, let hit = memchr(base + start, 0, bytes.count - start) {
            let end = base.distance(to: UnsafeRawPointer(hit))
            let piece = UnsafeRawBufferPointer(rebasing: bytes[start..<end])
            if carry.isEmpty {
                body(piece, consumed + start)
            } else {
                let offset = consumed + start - carry.count
                carry.append(contentsOf: piece)
                carry.withUnsafeBytes { body($0, offset) }
                carry.removeAll(keepingCapacity: true)
            }
            start = end + 1
        }
        carry.append(contentsOf: UnsafeRawBufferPointer(rebasing: bytes[start...]))
        consumed += bytes.count
        if carry.count > Self.longestRecord {
            overflowed = true
            carry = []
        }
    }
}

/// Counts the gitlinks in `git ls-files --stage -z` output whose folder under `root` holds a `.git`, as the
/// output arrives, so an index of any size is never held at once. Each record reads `<mode> <object> <stage>`
/// and a tab before the path. It is fed on one queue while a run lasts and read once the run has returned.
final class GitlinkScan: @unchecked Sendable {
    private var records = RecordSplitter()
    private var path: [UInt8]
    private let prefix: Int
    private var count = 0
    private var failure: ParseError?

    init(root: String) {
        path = Array(root.utf8)
        prefix = path.count
    }

    func feed(_ bytes: UnsafeRawBufferPointer) {
        records.split(bytes) { record, offset in self.check(record, at: offset) }
    }

    func finish() throws(ParseError) -> Int {
        if let failure { throw failure }
        guard !records.overflowed, !records.endsMidRecord else {
            throw ParseError(.indexList, at: records.consumed, "entry does not end in NUL")
        }
        return count
    }

    private func check(_ record: UnsafeRawBufferPointer, at offset: Int) {
        guard failure == nil else { return }
        let text = ByteText(bytes: record)
        guard let tab = text.firstIndex(of: UInt8(ascii: "\t"), in: 0..<text.count), tab + 1 < text.count else {
            failure = ParseError(.indexList, at: offset, "entry lacks a path")
            return
        }
        guard text.hasPrefix("160000 ", in: 0..<tab) else { return }
        path.removeSubrange(prefix...)
        path.append(UInt8(ascii: "/"))
        path.append(contentsOf: text.slice((tab + 1)..<text.count))
        path.append(contentsOf: "/.git".utf8)
        path.append(0)
        var info = stat()
        let found = path.withUnsafeBufferPointer { bytes in
            bytes.withMemoryRebound(to: CChar.self) { lstat($0.baseAddress, &info) == 0 }
        }
        if found { count += 1 }
    }
}

/// The folders `git status --porcelain=v2 -z --ignored=matching` lists, kept as the output arrives and to at
/// most `limit` bytes, since a folder of files ignored one by one lists every file and names no folder. It is
/// fed on one queue while a run lasts and read once the run has returned.
final class IgnoredFolderScan: @unchecked Sendable {
    private var records = RecordSplitter()
    private let root: String
    private let limit: Int
    private var kept = 0
    private var originalPathFollows = false
    private var folders: [String] = []
    private var failure: GitError?

    init(root: String, limit: Int) {
        self.root = root
        self.limit = limit
    }

    func feed(_ bytes: UnsafeRawBufferPointer) {
        records.split(bytes) { record, offset in self.check(record, at: offset) }
    }

    func finish() throws(GitError) -> [String] {
        if let failure { throw failure }
        guard !records.overflowed, !records.endsMidRecord, !originalPathFollows else {
            throw .parse(ParseError(.ignoredList, at: records.consumed, "record does not end in NUL"))
        }
        return folders
    }

    private func check(_ record: UnsafeRawBufferPointer, at offset: Int) {
        guard failure == nil else { return }
        if originalPathFollows {
            originalPathFollows = false
            return
        }
        switch record.first {
        case UInt8(ascii: "#"), UInt8(ascii: "1"), UInt8(ascii: "u"), UInt8(ascii: "?"):
            return
        case UInt8(ascii: "2"):
            originalPathFollows = true
        case UInt8(ascii: "!"):
            guard record.count > 2, record[1] == UInt8(ascii: " ") else {
                failure = .parse(ParseError(.ignoredList, at: offset, "entry lacks a path"))
                return
            }
            guard record.count > 3, record[record.count - 1] == UInt8(ascii: "/") else { return }
            let folder = root + "/" + String(decoding: record[2..<(record.count - 1)], as: UTF8.self)
            kept += folder.utf8.count
            if kept > limit {
                failure = .run(.outputTooLarge(limit: limit))
                return
            }
            folders.append(folder)
        default:
            failure = .parse(ParseError(.ignoredList, at: offset, "unknown record type"))
        }
    }
}

/// Local branches and origin's HEAD, from `for-each-ref --format=%(refname)%00%(symref)%00`.
struct DefaultBranchRefs: Equatable {
    static let format = "%(refname)%00%(symref)%00"
    static let patterns = ["refs/heads/", "refs/remotes/origin/HEAD"]

    var heads: Set<String> = []
    /// The branch origin's HEAD names, without the `origin/` prefix.
    var originHead: String?

    static func parse(_ output: [UInt8]) throws(ParseError) -> DefaultBranchRefs {
        try output.withByteText { (text) throws(ParseError) -> DefaultBranchRefs in
            var refs = DefaultBranchRefs()
            var position = 0
            while position < text.count {
                guard let first = text.firstIndex(of: 0, in: position..<text.count),
                      let second = text.firstIndex(of: 0, in: (first + 1)..<text.count),
                      second + 1 < text.count, text[second + 1] == UInt8(ascii: "\n")
                else { throw ParseError(.branchList, at: position, "ref does not end in two NULs and a newline") }
                if let name = text.string(position..<first), let target = text.string((first + 1)..<second) {
                    if name.hasPrefix("refs/heads/"), name.utf8.count > 11 {
                        refs.heads.insert(String(name.dropFirst(11)))
                    } else if name == "refs/remotes/origin/HEAD", target.hasPrefix("refs/remotes/origin/"), target.utf8.count > 20 {
                        refs.originHead = String(target.dropFirst(20))
                    }
                }
                position = second + 2
            }
            return refs
        }
    }
}

/// The paths ignore files name plainly, relative to the worktree, with no glob, negation, escape or quote.
/// A pattern ending in a slash names only a folder, so those come first. A pattern with no inner slash
/// matches at any depth, and only the path beside its ignore file is named.
struct IgnoreRules {
    private var folders: [String] = []
    private var others: [String] = []

    var paths: [String] { LoginEnvironment.unique(folders + others) }

    mutating func read(_ text: [UInt8], base: String) {
        for line in text.split(separator: UInt8(ascii: "\n")) {
            var pattern = Substring(String(decoding: line, as: UTF8.self))
            if pattern.hasSuffix("\r") { pattern.removeLast() }
            while pattern.hasSuffix(" ") { pattern.removeLast() }
            guard let first = pattern.first, first != "#", first != "!" else { continue }
            let plain = pattern.unicodeScalars.allSatisfy { scalar in
                scalar.value >= 0x20 && scalar.value != 0x7F && !"*?[\\\"".unicodeScalars.contains(scalar)
            }
            guard plain else { continue }
            let isFolder = pattern.hasSuffix("/")
            if pattern.hasPrefix("/") { pattern.removeFirst() }
            while pattern.hasSuffix("/") { pattern.removeLast() }
            let parts = pattern.split(separator: "/", omittingEmptySubsequences: false)
            guard !pattern.isEmpty, !parts.contains(where: { $0.isEmpty || $0 == "." || $0 == ".." }) else { continue }
            let path = base.isEmpty ? String(pattern) : base + "/" + pattern
            if isFolder { folders.append(path) } else { others.append(path) }
        }
    }
}
