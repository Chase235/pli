import Testing
@testable import PliGit

private let ms: UInt64 = 1_000_000

@Suite struct DebounceTests {
    @Test func defaultTimingsMatchTheSpec() {
        #expect(DebounceTiming.gitDirectory == DebounceTiming(quiet: .milliseconds(100), cap: .seconds(1)))
        #expect(DebounceTiming.worktree == DebounceTiming(quiet: .milliseconds(300), cap: .seconds(3)))
        #expect(DebounceTiming.standard(for: .gitDirectory) == .gitDirectory)
        #expect(DebounceTiming.standard(for: .worktree) == .worktree)
    }

    @Test func oneEventWaitsOneQuietPeriod() {
        var debounce = Debounce(.gitDirectory)
        #expect(debounce.deadline == nil)
        #expect(debounce.record(at: 1_000 * ms) == 1_100 * ms)
        #expect(debounce.deadline == 1_100 * ms)
    }

    @Test func eachEventPushesTheDeadlineBack() {
        var debounce = Debounce(.gitDirectory)
        _ = debounce.record(at: 0)
        _ = debounce.record(at: 50 * ms)
        #expect(debounce.record(at: 90 * ms) == 190 * ms)
    }

    @Test func theCapHoldsAgainstEventsThatNeverStop() {
        var debounce = Debounce(.gitDirectory)
        var deadline: UInt64 = 0
        for step in 0..<100 { deadline = debounce.record(at: UInt64(step) * 40 * ms) }
        #expect(deadline == 1_000 * ms)

        var tree = Debounce(.worktree)
        for step in 0..<1_000 { deadline = tree.record(at: 5_000 * ms + UInt64(step) * 10 * ms) }
        #expect(deadline == 8_000 * ms)
    }

    @Test func resetStartsAFreshBurst() {
        var debounce = Debounce(.worktree)
        _ = debounce.record(at: 0)
        debounce.reset()
        #expect(debounce.deadline == nil)
        #expect(debounce.record(at: 10_000 * ms) == 10_300 * ms)
    }
}

@Suite struct EventFlagTests {
    @Test func onlyMetadataChangesAreDropped() {
        #expect(WatchStream.isMetadataOnly(0x18000))
        #expect(WatchStream.isMetadataOnly(0x10000 | 0x40000 | 0x2000))
        #expect(!WatchStream.isMetadataOnly(0x19100))
        #expect(!WatchStream.isMetadataOnly(0x10400))
        #expect(!WatchStream.isMetadataOnly(0x10800))
        #expect(!WatchStream.isMetadataOnly(0))
        #expect(!WatchStream.isMetadataOnly(0x20000))
    }
}

@Suite struct PathClassificationTests {
    private func git(_ path: String) -> (GitChanges, String?, Bool) {
        Array(path.utf8).withUnsafeBytes { raw in
            let result = PathClassifier.gitDirectory(raw)
            return (result.changes, result.linkedWorktree.map { String(decoding: $0, as: UTF8.self) }, result.mainWorktree)
        }
    }

    private func tree(
        _ path: String, newFolder: Bool = false, excluding names: [String] = PathClassifier.defaultExcludedNames,
        prefixes: [String] = []
    ) -> GitChanges {
        let nameBytes = names.map { Array($0.utf8) }
        let prefixBytes = prefixes.map { Array($0.utf8) }
        return Array(path.utf8).withUnsafeBytes { raw in
            PathClassifier.worktree(raw, newFolder: newFolder, excludedNames: nameBytes, excludedPrefixes: prefixBytes)
        }
    }

    @Test func gitDirectoryPaths() {
        #expect(git("HEAD") == (.head, nil, true))
        #expect(git("index") == (.index, nil, true))
        #expect(git("refs/heads/feature/é") == (.refs, nil, false))
        #expect(git("refs/remotes/origin/main") == (.refs, nil, false))
        #expect(git("refs/stash") == (.stash, nil, false))
        #expect(git("packed-refs") == (.refs, nil, false))
        #expect(git("reftable/tables.list") == (.refs, nil, false))
        #expect(git("config") == (.config, nil, false))
        #expect(git("info/exclude") == (.ignoreRules, nil, false))
        #expect(git("MERGE_HEAD") == (.operation, nil, true))
        #expect(git("rebase-merge/done") == (.operation, nil, true))
        #expect(git("worktrees") == (.worktrees, nil, false))
        #expect(git("worktrees/wt-one-é") == (.worktrees, "wt-one-é", false))
        #expect(git("worktrees/wt1/locked") == (.worktrees, "wt1", false))
        #expect(git("worktrees/wt1/gitdir") == (.worktrees, "wt1", false))
        #expect(git("worktrees/wt1/HEAD") == (.head, "wt1", false))
        #expect(git("worktrees/wt1/index") == (.index, "wt1", false))
        #expect(git("worktrees/wt1/rebase-apply/patch") == (.operation, "wt1", false))
        #expect(git("worktrees/wt1/config.worktree") == (.config, "wt1", false))
    }

    @Test func gitDirectoryNoiseIsDropped() {
        for path in [
            "", "index.lock", "HEAD.lock", "refs/heads/main.lock", "worktrees/wt1/index.lock",
            "COMMIT_EDITMSG", "ORIG_HEAD", "FETCH_HEAD", "AUTO_MERGE", "logs/HEAD", "objects/ab/cdef",
            "wt/cache/ahead-behind/x", "hooks/pre-commit", "lfs/objects/x", "modules/sub/HEAD",
            "worktrees/wt1/logs/HEAD", "worktrees/wt1/ORIG_HEAD", "worktrees/wt1/COMMIT_EDITMSG", "gc.pid",
        ] {
            #expect(git(path).0.isEmpty, "\(path) should be dropped")
        }
    }

    @Test func unknownGitPathsStillCount() {
        #expect(git("something-new") == (.other, nil, false))
        #expect(git("worktrees/wt1/something-new") == (.other, "wt1", false))
    }

    @Test func worktreePaths() {
        #expect(tree("src/main.swift") == .files)
        #expect(tree("a file é 🌊.txt") == .files)
        #expect(tree(".gitignore") == [.files, .ignoreRules])
        #expect(tree("docs/.gitignore") == [.files, .ignoreRules])
        #expect(tree("") == [])
        #expect(tree("node_modules/pkg/index.js") == [])
        #expect(tree("packages/a/node_modules/x.js") == [])
        #expect(tree(".build/debug/x.o", prefixes: [".build"]) == [])
        #expect(tree(".git/index") == [])
        #expect(tree(".git") == [])
        #expect(tree("node_modules_like/x.js") == .files)
        #expect(tree(".claude/worktrees/x/file", prefixes: [".claude/worktrees"]) == [])
        #expect(tree(".claude/worktrees-notes.md", prefixes: [".claude/worktrees"]) == .files)
        #expect(tree(".claude/settings.json", prefixes: [".claude/worktrees"]) == .files)
    }

    /// Only the folder an excluded name covers raises .folders, once, so an install inside it asks for one listing.
    @Test func aNewFolderUnderAnExcludedNameIsFlaggedForItselfAlone() {
        #expect(tree("generated", newFolder: true) == [.files, .folders])
        #expect(tree("packages/a/node_modules", newFolder: true) == .folders)
        #expect(tree("packages/a/node_modules", newFolder: false) == [])
        #expect(tree("packages/a/node_modules/pkg", newFolder: true) == [])
        #expect(tree(".build", newFolder: true, prefixes: [".build"]) == [])
        #expect(tree(".build/debug", newFolder: true, prefixes: [".build"]) == [])
    }

    /// Committed action bundles live in dist/, Go and CI scripts in build/. Ignore status decides.
    @Test func foldersNamedLikeBuildOutputStillCount() {
        for path in ["dist/index.js", "build/ci.sh", "src/target/arch.c", "packages/cli/src/build/plan.ts", ".build/x", "DerivedData/x", ".next/x", ".turbo/x"] {
            #expect(tree(path) == .files, "\(path)")
        }
    }
}
