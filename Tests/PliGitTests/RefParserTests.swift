import Foundation
import Testing
@testable import PliGit

/// Builds for-each-ref output: each field ends in NUL, each ref ends in a newline.
private func refOutput(_ refs: [[String]]) -> [UInt8] {
    var bytes: [UInt8] = []
    for fields in refs {
        for field in fields {
            bytes.append(contentsOf: field.utf8)
            bytes.append(0)
        }
        bytes.append(UInt8(ascii: "\n"))
    }
    return bytes
}

@Suite struct BranchListParserTests {
    @Test func formatNamesEveryFieldAndTerminatesEachWithNul() {
        #expect(Branch.listFormat(base: nil)
            == "%(refname)%00%(objectname)%00%(upstream)%00%(upstream:track,nobracket)%00%(worktreepath)%00")
        #expect(Branch.listFormat(base: "origin/main").hasSuffix("%(ahead-behind:origin/main)%00"))
    }

    @Test func parsesUpstreamStatesAndWorktreePaths() throws {
        let branches = try Branch.parseList(refOutput([
            ["refs/heads/main", oidA, "refs/remotes/origin/main", "", "/repos/main"],
            ["refs/heads/feat", oidB, "refs/remotes/origin/feat", "ahead 2", ""],
            ["refs/heads/old", oidC, "refs/remotes/origin/old", "behind 5", ""],
            ["refs/heads/both", oidA, "refs/remotes/origin/both", "ahead 1, behind 3", ""],
            ["refs/heads/gone", oidB, "refs/remotes/origin/gone", "gone", ""],
            ["refs/heads/local", oidC, "", "", ""],
            ["refs/heads/stacked", oidC, "refs/heads/main", "ahead 4", ""],
            ["refs/heads/fix/émoji🌊", oidA, "", "", "/repos/a b\nc"],
        ]), includesBase: false)
        #expect(branches.count == 8)

        #expect(branches[0].name == "main")
        #expect(branches[0].oid == oidA)
        #expect(branches[0].upstream == .tracking(name: "origin/main", counts: .zero))
        #expect(branches[0].worktreePath == "/repos/main")
        #expect(branches[0].base == nil)

        #expect(branches[1].upstream == .tracking(name: "origin/feat", counts: AheadBehind(ahead: 2, behind: 0)))
        #expect(branches[1].worktreePath == nil)
        #expect(branches[2].upstream == .tracking(name: "origin/old", counts: AheadBehind(ahead: 0, behind: 5)))
        #expect(branches[3].upstream == .tracking(name: "origin/both", counts: AheadBehind(ahead: 1, behind: 3)))
        #expect(branches[4].upstream == .gone(name: "origin/gone"))
        #expect(branches[5].upstream == nil)
        #expect(branches[6].upstream == .tracking(name: "main", counts: AheadBehind(ahead: 4, behind: 0)))
        #expect(branches[7].name == "fix/émoji🌊")
        #expect(branches[7].worktreePath == "/repos/a b\nc")
    }

    @Test func parsesBaseCounts() throws {
        let branches = try Branch.parseList(refOutput([
            ["refs/heads/main", oidA, "", "", "", "0 0"],
            ["refs/heads/feat", oidB, "", "", "", "3 17"],
        ]), includesBase: true)
        #expect(branches[0].base == .zero)
        #expect(branches[1].base == AheadBehind(ahead: 3, behind: 17))
    }

    @Test func emptyOutputIsAnEmptyList() throws {
        #expect(try Branch.parseList([], includesBase: false).isEmpty)
    }

    @Test func malformedOutputsAreErrors() {
        let cases: [[UInt8]] = [
            refOutput([["refs/heads/a", oidA, "", "sideways 3", ""]]),
            refOutput([["refs/heads/a", oidA, "", "ahead", ""]]),
            refOutput([["refs/heads/a", oidA, "", "ahead 1, ahead 2", ""]]),
            refOutput([["refs/heads/a", "nothex", "", "", ""]]),
            refOutput([["refs/heads/a", oidA, "", ""]]),
            refOutput([["refs/heads/a", oidA, "", "", "", "extra"]]),
            refOutput([["", oidA, "", "", ""]]),
            refOutput([["refs/heads/a", oidA, "", "", "relative/path"]]),
            Array(refOutput([["refs/heads/a", oidA, "", "", ""]]).dropLast()),
        ]
        for bytes in cases {
            #expect(throws: ParseError.self) { try Branch.parseList(bytes, includesBase: false) }
        }
        #expect(throws: ParseError.self) {
            try Branch.parseList(refOutput([["refs/heads/a", oidA, "", "", "", "x y"]]), includesBase: true)
        }
    }
}

@Suite struct RevListCountParserTests {
    @Test func leftIsBehindAndRightIsAhead() throws {
        #expect(try AheadBehind.parseLeftRightCount(Array("0\t1\n".utf8)) == AheadBehind(ahead: 1, behind: 0))
        #expect(try AheadBehind.parseLeftRightCount(Array("12\t340".utf8)) == AheadBehind(ahead: 340, behind: 12))
    }

    @Test(arguments: ["", "\n", "1 2\n", "a\tb\n", "1\t2\t3\n", "-1\t2\n", "1\t\n", "99999999999999999999\t1\n", "1\t2\n\n"])
    func malformedCountsAreErrors(text: String) {
        #expect(throws: ParseError.self) { try AheadBehind.parseLeftRightCount(Array(text.utf8)) }
    }

    @Test func plainCount() throws {
        #expect(try parseCount(Array("42\n".utf8)) == 42)
        #expect(throws: ParseError.self) { try parseCount(Array("4 2\n".utf8)) }
        #expect(throws: ParseError.self) { try parseCount([]) }
    }
}

@Suite struct StashListParserTests {
    private let stashes = nulTerminated([
        "WIP on main: \(oidA.prefix(7)) subject",
        "On main: a message",
        "On feature: other",
        "On mainline: not main",
        "WIP on (no branch): \(oidB.prefix(7)) detached work",
        "autostash",
    ])

    @Test func countsEntriesThatNameTheBranch() throws {
        #expect(try StashList.count(naming: "main", in: stashes) == 2)
        #expect(try StashList.count(naming: "feature", in: stashes) == 1)
        #expect(try StashList.count(naming: "absent", in: stashes) == 0)
    }

    @Test func detachedCountsNoBranchEntries() throws {
        #expect(try StashList.count(naming: nil, in: stashes) == 1)
    }

    @Test func emptyListCountsZero() throws {
        #expect(try StashList.count(naming: "main", in: []) == 0)
    }

    @Test func unterminatedListIsAnError() {
        #expect(throws: ParseError.self) { try StashList.count(naming: "main", in: Array("On main: x".utf8)) }
    }
}

@Suite struct IndexListParserTests {
    @Test func countsOnlyGitlinksWhoseFolderHoldsARepository() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let root = directory.path
        try FileManager.default.createDirectory(atPath: root + "/lib é/.git", withIntermediateDirectories: true)
        try FileManager.default.createDirectory(atPath: root + "/empty", withIntermediateDirectories: true)
        try FileManager.default.createDirectory(atPath: root + "/file-link", withIntermediateDirectories: true)
        try "gitdir: elsewhere\n".write(toFile: root + "/file-link/.git", atomically: true, encoding: .utf8)
        let output = nulTerminated([
            "100644 \(oidA) 0\tREADME.md",
            "160000 \(oidB) 0\tlib é",
            "160000 \(oidC) 0\tempty",
            "160000 \(oidA) 0\tfile-link",
            "100644 \(oidB) 0\tnotes\twith tab.txt",
        ])
        #expect(try IndexList.populatedGitlinks(output, under: root) == 2)
        #expect(try IndexList.populatedGitlinks([], under: root) == 0)
    }

    @Test(arguments: [Array("160000 \(oidA) 0\tlib".utf8), nulTerminated(["160000 \(oidA) 0 lib"]), nulTerminated(["160000 \(oidA) 0\t"])])
    func malformedEntriesAreErrors(output: [UInt8]) {
        #expect(throws: ParseError.self) { try IndexList.populatedGitlinks(output, under: "/nonexistent") }
    }

    /// A pipe hands output over in pieces of any size, so a record can end in the next piece.
    @Test func recordsSplitAcrossPiecesStillCount() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        try FileManager.default.createDirectory(atPath: directory.path + "/lib/.git", withIntermediateDirectories: true)
        let output = nulTerminated(["100644 \(oidA) 0\tREADME.md", "160000 \(oidB) 0\tlib", "100644 \(oidC) 0\tz"])
        let scan = GitlinkScan(root: directory.path)
        for byte in output { [byte].withUnsafeBytes { scan.feed($0) } }
        #expect(try scan.finish() == 1)
    }
}

@Suite struct IgnoredFolderScanTests {
    private func scan(_ records: [String], limit: Int = 1 << 20) throws(GitError) -> [String] {
        let scan = IgnoredFolderScan(root: "/r", limit: limit)
        nulTerminated(records).withUnsafeBytes { scan.feed($0) }
        return try scan.finish()
    }

    @Test func keepsOnlyIgnoredFolders() throws {
        let rename = "2 R. N... 100644 100644 100644 \(hashes) R100 moved/"
        #expect(try scan(["# stash 1", "? new.txt", "! debug.log", "! build/", rename, "! old/", "! cache é/"]) == ["/r/build", "/r/cache é"])
    }

    @Test func keepsNoMoreThanItsLimit() {
        #expect(throws: GitError.run(.outputTooLarge(limit: 11))) { try scan(["! one/", "! two/"], limit: 11) }
    }

    @Test(arguments: [["x"], ["!"], ["2 R. N... 100644 100644 100644 \(hashes) R100 moved"]])
    func malformedListingsAreErrors(records: [String]) {
        #expect(throws: GitError.self) { try scan(records) }
    }
}

@Suite struct DefaultBranchRefsParserTests {
    @Test func readsHeadsAndWhatOriginsHeadNames() throws {
        let refs = try DefaultBranchRefs.parse(refOutput([
            ["refs/heads/main", ""],
            ["refs/heads/feature/é", ""],
            ["refs/remotes/origin/HEAD", "refs/remotes/origin/develop"],
        ]))
        #expect(refs.heads == ["main", "feature/é"])
        #expect(refs.originHead == "develop")
        #expect(try DefaultBranchRefs.parse([]) == DefaultBranchRefs())
    }

    @Test func malformedListsAreErrors() {
        for output in [Array("refs/heads/main\0".utf8), Array("refs/heads/main\0\0".utf8), Array("refs/heads/main\0\0x".utf8)] {
            #expect(throws: ParseError.self) { try DefaultBranchRefs.parse(output) }
        }
    }
}
