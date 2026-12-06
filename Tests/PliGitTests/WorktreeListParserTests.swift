import Testing
@testable import PliGit

@Suite struct WorktreeListParserTests {
    @Test func parsesEveryKindOfRecord() throws {
        let list = try Worktree.parseList(nulTerminated([
            "worktree /repos/main tree", "HEAD \(oidA)", "branch refs/heads/main", "",
            "worktree /repos/main tree/.claude/worktrees/fix-émoji 🌊", "HEAD \(oidB)", "branch refs/heads/fix/émoji🌊", "",
            "worktree /repos/review", "HEAD \(oidC)", "detached", "locked", "",
            "worktree /repos/usb", "HEAD \(oidA)", "branch refs/heads/usb", "locked on a usb\ndrive", "",
            "worktree /repos/gone", "HEAD \(oidB)", "branch refs/heads/gone", "prunable gitdir file points to non-existent location", "",
        ]))
        #expect(list.count == 5)

        #expect(list[0].path == "/repos/main tree")
        #expect(list[0].isMain)
        #expect(list[0].branch == "main")
        #expect(list[0].head == oidA)
        #expect(!list[0].isDetached && !list[0].isLocked && !list[0].isPrunable)

        #expect(list[1].path == "/repos/main tree/.claude/worktrees/fix-émoji 🌊")
        #expect(list[1].branch == "fix/émoji🌊")
        #expect(!list[1].isMain)

        #expect(list[2].isDetached)
        #expect(list[2].branch == nil)
        #expect(list[2].isLocked)
        #expect(list[2].lockReason == nil)

        #expect(list[3].isLocked)
        #expect(list[3].lockReason == "on a usb\ndrive")

        #expect(list[4].isPrunable)
        #expect(list[4].prunableReason == "gitdir file points to non-existent location")
    }

    @Test func bareMainRecord() throws {
        let list = try Worktree.parseList(nulTerminated([
            "worktree /repos/bare.git", "bare", "",
            "worktree /repos/linked", "HEAD \(oidA)", "branch refs/heads/x", "",
        ]))
        #expect(list[0].isBare)
        #expect(list[0].isMain)
        #expect(list[0].head == nil)
        #expect(list[1].branch == "x")
    }

    @Test func unbornHeadOfAllZerosIsNil() throws {
        let list = try Worktree.parseList(nulTerminated([
            "worktree /repos/new", "HEAD \(oidZero)", "branch refs/heads/main", "",
        ]))
        #expect(list[0].head == nil)
        #expect(list[0].branch == "main")
    }

    @Test func toleratesAMissingFinalEmptyRecord() throws {
        let list = try Worktree.parseList(nulTerminated([
            "worktree /a", "HEAD \(oidA)", "branch refs/heads/main", "",
            "worktree /b", "HEAD \(oidB)", "detached",
        ]))
        #expect(list.map(\.path) == ["/a", "/b"])
        #expect(list[1].isDetached)
    }

    @Test func ignoresUnknownAttributes() throws {
        let list = try Worktree.parseList(nulTerminated([
            "worktree /a", "HEAD \(oidA)", "branch refs/heads/main", "future-flag", "future value", "",
        ]))
        #expect(list.count == 1)
    }

    @Test func emptyOutputIsAnEmptyList() throws {
        #expect(try Worktree.parseList([]).isEmpty)
    }

    @Test func pathsWithNewlinesSurvive() throws {
        let list = try Worktree.parseList(nulTerminated([
            "worktree /odd\nname", "HEAD \(oidA)", "detached", "",
        ]))
        #expect(list[0].path == "/odd\nname")
    }

    @Test(arguments: [
        ["HEAD \(oidA)", "worktree /a", ""],
        ["worktree", "HEAD \(oidA)", ""],
        ["worktree ", "HEAD \(oidA)", ""],
        ["worktree relative/path", "HEAD \(oidA)", ""],
        ["worktree /a", "HEAD", ""],
        ["worktree /a", "HEAD nothex", ""],
        ["worktree /a", "HEAD \(oidA)", "branch", ""],
    ])
    func malformedListsAreErrors(records: [String]) {
        #expect(throws: ParseError.self) { try Worktree.parseList(nulTerminated(records)) }
    }

    @Test func invalidUTF8PathIsAnError() {
        var bytes = Array("worktree /a".utf8) + [0xC3, 0x28]
        bytes.append(0)
        bytes.append(0)
        #expect(throws: ParseError.self) { try Worktree.parseList(bytes) }
    }
}
