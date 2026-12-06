/// One entry record, valid only inside the visitor call.
struct StatusEntry {
    enum Kind { case ordinary, renamed, unmerged, untracked, ignored }

    let kind: Kind
    let record: UnsafeRawBufferPointer
    let path: UnsafeRawBufferPointer
    let originalPath: UnsafeRawBufferPointer?
}

extension BranchStatus {
    /// Parses `git status --porcelain=v2 --branch -z`. Grammar: git's Documentation/git-status.adoc.
    public static func parse(_ output: [UInt8]) throws(ParseError) -> BranchStatus {
        try StatusParser.parse(output)
    }
}

enum StatusParser {
    private static let space = UInt8(ascii: " ")

    static func parse(_ output: [UInt8], visit: ((StatusEntry) -> Void)? = nil) throws(ParseError) -> BranchStatus {
        try output.withByteText { (text) throws(ParseError) -> BranchStatus in
            try parse(text, visit: visit)
        }
    }

    private static func fail(_ offset: Int, _ reason: String) -> ParseError {
        ParseError(.status, at: offset, reason)
    }

    static func parse(_ text: ByteText, visit: ((StatusEntry) -> Void)?) throws(ParseError) -> BranchStatus {
        var header = Header()
        var dirty = DirtyCounts()
        var position = 0
        let end = text.count

        while position < end {
            guard let nul = text.firstIndex(of: 0, in: position..<end) else {
                throw fail(position, "record does not end in NUL")
            }
            let record = position..<nul
            position = nul + 1
            guard !record.isEmpty else { throw fail(record.lowerBound, "empty record") }

            switch text[record.lowerBound] {
            case UInt8(ascii: "#"):
                try header.read(text, record)
            case UInt8(ascii: "1"), UInt8(ascii: "2"), UInt8(ascii: "u"):
                let kind: StatusEntry.Kind
                switch text[record.lowerBound] {
                case UInt8(ascii: "1"): kind = .ordinary
                case UInt8(ascii: "2"): kind = .renamed
                default: kind = .unmerged
                }
                let (codes, path) = try changeFields(text, record, kind: kind)
                var original: Range<Int>?
                if kind == .renamed {
                    guard position < end, let next = text.firstIndex(of: 0, in: position..<end), next > position else {
                        throw fail(record.lowerBound, "rename lacks its original path")
                    }
                    original = position..<next
                    position = next + 1
                }
                dirty.changedPaths += 1
                if kind == .unmerged {
                    dirty.conflicted += 1
                } else {
                    if text[codes.lowerBound] != UInt8(ascii: ".") { dirty.staged += 1 }
                    if text[codes.lowerBound + 1] != UInt8(ascii: ".") { dirty.unstaged += 1 }
                }
                visit?(StatusEntry(
                    kind: kind, record: text.slice(record), path: text.slice(path),
                    originalPath: original.map { text.slice($0) }
                ))
            case UInt8(ascii: "?"), UInt8(ascii: "!"):
                guard record.count > 2, text[record.lowerBound + 1] == space else {
                    throw fail(record.lowerBound, "entry lacks a path")
                }
                let path = (record.lowerBound + 2)..<record.upperBound
                let untracked = text[record.lowerBound] == UInt8(ascii: "?")
                if untracked { dirty.untracked += 1 } else { dirty.ignored += 1 }
                visit?(StatusEntry(
                    kind: untracked ? .untracked : .ignored, record: text.slice(record),
                    path: text.slice(path), originalPath: nil
                ))
            default:
                throw fail(record.lowerBound, "unknown record type")
            }
        }

        guard header.sawOid else { throw fail(end, "missing the branch.oid header") }
        guard header.sawHead else { throw fail(end, "missing the branch.head header") }
        return BranchStatus(
            oid: header.oid, branch: header.branch, upstream: header.upstream,
            stashCount: header.stash, dirty: dirty
        )
    }

    /// Returns the XY codes and the path. Ordinary entries carry 7 fields before the path,
    /// renames 8, unmerged entries 9.
    private static func changeFields(
        _ text: ByteText, _ record: Range<Int>, kind: StatusEntry.Kind
    ) throws(ParseError) -> (codes: Range<Int>, path: Range<Int>) {
        let fieldCount = kind == .ordinary ? 7 : (kind == .renamed ? 8 : 9)
        var cursor = record.lowerBound + 1
        var codes = cursor..<cursor
        for field in 0..<fieldCount {
            guard cursor < record.upperBound, text[cursor] == space,
                  let next = text.firstIndex(of: space, in: (cursor + 1)..<record.upperBound),
                  next > cursor + 1
            else { throw fail(record.lowerBound, "entry is missing a field") }
            if field == 0 { codes = (cursor + 1)..<next }
            cursor = next
        }
        let path = (cursor + 1)..<record.upperBound
        guard !path.isEmpty else { throw fail(record.lowerBound, "entry lacks a path") }
        guard codes.count == 2 else { throw fail(record.lowerBound, "status codes are not two characters") }
        return (codes, path)
    }

    private struct Header {
        var oid: String?
        var sawOid = false
        var branch: String?
        var sawHead = false
        var upstreamName: String?
        var counts: AheadBehind?
        var stash = 0

        var upstream: Upstream? {
            guard let upstreamName else { return nil }
            if let counts { return .tracking(name: upstreamName, counts: counts) }
            return oid == nil ? .tracking(name: upstreamName, counts: .zero) : .gone(name: upstreamName)
        }

        mutating func read(_ text: ByteText, _ record: Range<Int>) throws(ParseError) {
            guard text.hasPrefix("# ", in: record) else { throw fail(record.lowerBound, "malformed header") }
            let keyStart = record.lowerBound + 2
            let gap = text.firstIndex(of: space, in: keyStart..<record.upperBound)
            let key = keyStart..<(gap ?? record.upperBound)
            let value = (gap.map { $0 + 1 } ?? record.upperBound)..<record.upperBound

            if text.equals(key, "branch.oid") {
                if text.equals(value, "(initial)") {
                    oid = nil
                } else {
                    guard let id = text.objectID(value) else { throw fail(record.lowerBound, "invalid object name") }
                    oid = id
                }
                sawOid = true
            } else if text.equals(key, "branch.head") {
                if text.equals(value, "(detached)") {
                    branch = nil
                } else {
                    guard !value.isEmpty, let name = text.string(value) else {
                        throw fail(record.lowerBound, "invalid branch name")
                    }
                    branch = name
                }
                sawHead = true
            } else if text.equals(key, "branch.upstream") {
                guard !value.isEmpty, let name = text.string(value) else {
                    throw fail(record.lowerBound, "invalid upstream name")
                }
                upstreamName = name
            } else if text.equals(key, "branch.ab") {
                counts = try aheadBehind(text, value, record: record)
            } else if text.equals(key, "stash") {
                guard let count = text.decimal(value) else { throw fail(record.lowerBound, "invalid stash count") }
                stash = count
            }
        }

        private func aheadBehind(_ text: ByteText, _ value: Range<Int>, record: Range<Int>) throws(ParseError) -> AheadBehind {
            guard value.count >= 4, text[value.lowerBound] == UInt8(ascii: "+"),
                  let gap = text.firstIndex(of: space, in: value),
                  gap + 1 < value.upperBound, text[gap + 1] == UInt8(ascii: "-"),
                  let ahead = text.decimal((value.lowerBound + 1)..<gap),
                  let behind = text.decimal((gap + 2)..<value.upperBound)
            else { throw fail(record.lowerBound, "invalid ahead and behind counts") }
            return AheadBehind(ahead: ahead, behind: behind)
        }
    }
}
