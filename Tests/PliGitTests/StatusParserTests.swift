import Testing
@testable import PliGit

@Suite struct StatusParserTests {
    @Test func cleanBranchInSyncWithItsUpstream() throws {
        let status = try BranchStatus.parse(nulTerminated([
            "# branch.oid \(oidA)",
            "# branch.head main",
            "# branch.upstream origin/main",
            "# branch.ab +0 -0",
        ]))
        #expect(status.oid == oidA)
        #expect(status.branch == "main")
        #expect(status.upstream == .tracking(name: "origin/main", counts: .zero))
        #expect(status.ahead == 0)
        #expect(status.behind == 0)
        #expect(status.dirty.isClean)
        #expect(!status.isDetached)
        #expect(status.stashCount == 0)
    }

    @Test func aheadAndBehindCounts() throws {
        let status = try BranchStatus.parse(nulTerminated([
            "# branch.oid \(oidA)",
            "# branch.head feat/x",
            "# branch.upstream origin/feat/x",
            "# branch.ab +3 -12",
        ]))
        #expect(status.ahead == 3)
        #expect(status.behind == 12)
        #expect(status.upstream == .tracking(name: "origin/feat/x", counts: AheadBehind(ahead: 3, behind: 12)))
    }

    @Test func detachedHeadHasNoBranchOrUpstream() throws {
        let status = try BranchStatus.parse(nulTerminated([
            "# branch.oid \(oidB)",
            "# branch.head (detached)",
        ]))
        #expect(status.isDetached)
        #expect(status.branch == nil)
        #expect(status.upstream == nil)
        #expect(status.oid == oidB)
    }

    @Test func initialCommitHasNoObjectID() throws {
        let status = try BranchStatus.parse(nulTerminated([
            "# branch.oid (initial)",
            "# branch.head main",
        ]))
        #expect(status.oid == nil)
        #expect(status.branch == "main")
        #expect(status.isUnborn)
    }

    @Test func upstreamWithoutCountsIsGone() throws {
        let status = try BranchStatus.parse(nulTerminated([
            "# branch.oid \(oidA)",
            "# branch.head topic",
            "# branch.upstream origin/topic",
        ]))
        #expect(status.upstream == .gone(name: "origin/topic"))
        #expect(status.ahead == 0)
        #expect(status.behind == 0)
    }

    @Test func noUpstreamLineMeansNone() throws {
        let status = try BranchStatus.parse(nulTerminated([
            "# branch.oid \(oidA)",
            "# branch.head local-only",
        ]))
        #expect(status.upstream == nil)
    }

    @Test func stashHeaderAndUnknownHeaders() throws {
        let status = try BranchStatus.parse(nulTerminated([
            "# branch.oid \(oidA)",
            "# branch.head main",
            "# branch.future something new",
            "# stash 3",
        ]))
        #expect(status.stashCount == 3)
    }

    @Test func countsEveryEntryKindWithSpacesAndUnicodeInPaths() throws {
        let status = try BranchStatus.parse(nulTerminated([
            "# branch.oid \(oidA)",
            "# branch.head main",
            "1 .M N... \(modes) \(hashes) a file with spaces.txt",
            "1 A. N... 000000 100644 100644 \(oidZero) \(oidB) new é.txt",
            "1 MM N... \(modes) \(hashes) both.txt",
            "2 R. N... \(modes) \(hashes) R100 renamed 🌊.txt",
            "old name 1 .M looks like an entry.txt",
            "u UU N... 100644 100644 100644 100644 \(oidA) \(oidB) \(oidC) conflict.txt",
            "? untracked é/",
            "? a\nb",
            "! build/",
        ]))
        #expect(status.dirty.changedPaths == 5)
        #expect(status.dirty.staged == 3)
        #expect(status.dirty.unstaged == 2)
        #expect(status.dirty.conflicted == 1)
        #expect(status.dirty.untracked == 2)
        #expect(status.dirty.ignored == 1)
        #expect(!status.dirty.isClean)
        #expect(status.dirty.total == 7)
    }

    @Test func visitorSeesEveryPathOnce() throws {
        var seen: [String] = []
        _ = try StatusParser.parse(nulTerminated([
            "# branch.oid \(oidA)",
            "# branch.head main",
            "1 .M N... \(modes) \(hashes) a b.txt",
            "2 R. N... \(modes) \(hashes) R090 to.txt",
            "from.txt",
            "? é.txt",
        ])) { entry in
            seen.append(String(decoding: entry.path, as: UTF8.self))
            if let original = entry.originalPath {
                seen.append("<" + String(decoding: original, as: UTF8.self))
            }
        }
        #expect(seen == ["a b.txt", "to.txt", "<from.txt", "é.txt"])
    }

    @Test(arguments: [
        ["# branch.head main"],
        ["# branch.oid \(oidA)"],
    ])
    func missingBranchHeadersAreErrors(records: [String]) {
        #expect(throws: ParseError.self) { try BranchStatus.parse(nulTerminated(records)) }
    }

    @Test(arguments: [
        "# branch.oid xyz",
        "# branch.oid \(oidA.dropLast())",
        "# branch.ab +1",
        "# branch.ab 1 2",
        "# branch.ab +a -2",
        "# stash many",
        "1 .M N... \(modes) \(hashes)",
        "1 .M",
        "2 R. N... \(modes) \(hashes) R100",
        "u UU N... 100644 100644 100644 100644 \(oidA) \(oidB) \(oidC)",
        "?",
        "? ",
        "z unknown entry",
        "1 . N... \(modes) \(hashes) short-xy.txt",
    ])
    func malformedRecordsAreErrors(record: String) {
        let bytes = nulTerminated(["# branch.oid \(oidA)", "# branch.head main", record])
        #expect(throws: ParseError.self) { try BranchStatus.parse(bytes) }
    }

    @Test func renameWithoutItsOriginalPathIsTruncated() {
        var bytes = nulTerminated(["# branch.oid \(oidA)", "# branch.head main"])
        bytes.append(contentsOf: Array("2 R. N... \(modes) \(hashes) R100 to.txt".utf8))
        bytes.append(0)
        #expect(throws: ParseError.self) { try BranchStatus.parse(bytes) }
    }

    @Test func outputMustEndInNul() {
        var bytes = nulTerminated(["# branch.oid \(oidA)"])
        bytes.append(contentsOf: Array("# branch.head main".utf8))
        #expect(throws: ParseError.self) { try BranchStatus.parse(bytes) }
    }

    @Test func emptyRecordInTheMiddleIsAnError() {
        let bytes = nulTerminated(["# branch.oid \(oidA)", "", "# branch.head main"])
        #expect(throws: ParseError.self) { try BranchStatus.parse(bytes) }
    }

    @Test func invalidUTF8InBranchNameIsAnError() {
        var bytes = nulTerminated(["# branch.oid \(oidA)"])
        bytes.append(contentsOf: Array("# branch.head ".utf8) + [0xFF, 0xFE])
        bytes.append(0)
        #expect(throws: ParseError.self) { try BranchStatus.parse(bytes) }
    }
}
