import Foundation
import Testing
@testable import PliGit

/// SPEC 10.2: pli fetches only when asked and when it creates a worktree.
@Suite(.enabled(if: gitAvailable)) struct FetchTests {
    /// A clone of `repo` with a remote, and a teammate's commit pushed there that it has not fetched.
    private func staleClone(_ fixture: GitFixture) async throws -> (repo: String, latest: String) {
        let repo = try await fixture.repository(remote: true)
        let teammate = fixture.root + "/teammate"
        try await fixture.run(["clone", "-q", fixture.root + "/repo-remote.git", teammate], in: fixture.root)
        try await fixture.commit("theirs.txt", in: teammate)
        try await fixture.run(["push", "-q", "origin", "main"], in: teammate)
        return (repo, try await fixture.run(["rev-parse", "HEAD"], in: teammate))
    }

    @Test func aRemoteBaseIsFetchedBeforeTheCreate() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let (repo, latest) = try await staleClone(fixture)
        let repository = try await fixture.client.repository(containing: repo)

        let created = try await fixture.client.createWorktree(branch: "agent-2", base: "origin/main", in: repository)
        #expect(created.fetchError == nil)
        #expect(try await fixture.run(["rev-parse", "HEAD"], in: created.path) == latest)
    }

    @Test func aFailedFetchStillCreatesFromTheLastFetchedTip() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let repo = try await fixture.repository(remote: true)
        let fetched = try await fixture.run(["rev-parse", "origin/main"], in: repo)
        try await fixture.run(["remote", "set-url", "origin", fixture.root + "/moved-away.git"], in: repo)
        let repository = try await fixture.client.repository(containing: repo)

        let created = try await fixture.client.createWorktree(branch: "offline", base: "origin/main", in: repository)
        guard case .commandFailed = created.fetchError else {
            Issue.record("expected the fetch to fail, got \(String(describing: created.fetchError))")
            return
        }
        #expect(try await fixture.run(["rev-parse", "HEAD"], in: created.path) == fetched)
    }

    @Test func aLocalBaseIsNotFetched() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let repo = try await fixture.repository(remote: true)
        try await fixture.run(["remote", "set-url", "origin", fixture.root + "/moved-away.git"], in: repo)
        let repository = try await fixture.client.repository(containing: repo)

        let named = try await fixture.client.createWorktree(branch: "local", base: "main", in: repository)
        #expect(named.fetchError == nil)
        let defaulted = try await fixture.client.createWorktree(branch: "local-2", in: repository)
        #expect(defaulted.base == "main")
        #expect(defaulted.fetchError == nil)
    }

    @Test func wtStartsFromTheFetchedTip() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let (repo, _) = try await staleClone(fixture)
        let seen = fixture.root + "/seen"
        let wt = fixture.root + "/bin/wt"
        try fixture.write(wt, """
        #!/bin/sh
        '\(fixture.git)' -C '\(repo)' rev-parse origin/main > '\(seen)'
        exit 1
        """)
        chmod(wt, 0o755)
        let client = GitClient(git: fixture.git, wt: wt, environment: fixture.environment)
        let repository = try await client.repository(containing: repo)

        _ = await #expect(throws: GitError.self) { try await client.createWorktree(branch: "agent-6", base: "origin/main", in: repository) }
        let latest = try await fixture.run(["rev-parse", "HEAD"], in: fixture.root + "/teammate")
        #expect(try String(contentsOfFile: seen, encoding: .utf8) == latest)
    }

    @Test func fetchOnRequestUpdatesTheRemoteBranches() async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let (repo, latest) = try await staleClone(fixture)

        try await fixture.client.fetch(remote: "origin", in: repo)
        #expect(try await fixture.run(["rev-parse", "origin/main"], in: repo) == latest)

        try await fixture.commit("more.txt", in: fixture.root + "/teammate")
        try await fixture.run(["push", "-q", "origin", "main"], in: fixture.root + "/teammate")
        try await fixture.client.fetch(in: repo)
        let newest = try await fixture.run(["rev-parse", "HEAD"], in: fixture.root + "/teammate")
        #expect(try await fixture.run(["rev-parse", "origin/main"], in: repo) == newest)
    }

    @Test(arguments: ["upstream", "/tmp/elsewhere.git", "-x", "", "origin/main", "file:///x"])
    func fetchRefusesWhatIsNotAConfiguredRemote(remote: String) async throws {
        let fixture = try GitFixture()
        defer { fixture.remove() }
        let repo = try await fixture.repository(remote: true)
        let error = await #expect(throws: GitError.self) { try await fixture.client.fetch(remote: remote, in: repo) }
        guard case .invalidArgument = error else {
            Issue.record("expected invalidArgument, got \(String(describing: error))")
            return
        }
    }
}
