import Darwin
import Foundation
import Testing
@testable import PliGit

let testGit: String? = [
    "/Applications/Xcode.app/Contents/Developer/usr/bin/git",
    "/Library/Developer/CommandLineTools/usr/bin/git",
    "/opt/homebrew/bin/git",
    "/usr/local/bin/git",
    "/usr/bin/git",
].first { FileCheck.isExecutableFile($0) }

let gitAvailable = testGit != nil

struct FixtureError: Error, CustomStringConvertible {
    let description: String
}

/// Temporary repositories that never read the user's git config, ignore files or hooks.
struct GitFixture {
    let directory: TemporaryDirectory
    let git: String
    let environment: [String: String]
    let runner = Runner()

    init() throws {
        guard let testGit else { throw FixtureError(description: "no git on this machine") }
        directory = try TemporaryDirectory()
        git = testGit
        let config = directory.path + "/gitconfig"
        try "".write(toFile: config, atomically: true, encoding: .utf8)
        environment = [
            "HOME": directory.path,
            "XDG_CONFIG_HOME": directory.path + "/xdg",
            "GIT_CONFIG_GLOBAL": config,
            "GIT_CONFIG_NOSYSTEM": "1",
            "GIT_AUTHOR_NAME": "pli tests",
            "GIT_AUTHOR_EMAIL": "tests@pli.invalid",
            "GIT_COMMITTER_NAME": "pli tests",
            "GIT_COMMITTER_EMAIL": "tests@pli.invalid",
            "PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
        ]
    }

    var root: String { directory.path }

    var client: GitClient { GitClient(git: git, environment: environment) }

    func remove() { directory.remove() }

    @discardableResult
    func run(_ arguments: [String], in path: String) async throws -> String {
        let result = try await runner.run(Command(git, ["-C", path] + arguments, environment: environment, timeout: .seconds(30)))
        guard result.status.isSuccess else {
            throw FixtureError(description: "git \(arguments.joined(separator: " ")) failed: \(result.errorText)")
        }
        return String(decoding: result.output, as: UTF8.self)
    }

    func write(_ path: String, _ text: String = "x\n") throws {
        try FileManager.default.createDirectory(
            atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true
        )
        try text.write(toFile: path, atomically: false, encoding: .utf8)
    }

    /// A repository on `main` with one commit, and optionally a bare remote it tracks.
    func repository(_ name: String = "repo", remote: Bool = false) async throws -> String {
        let path = root + "/" + name
        try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        try await run(["init", "-q", "-b", "main"], in: path)
        try write(path + "/README.md", "pli\n")
        try await run(["add", "README.md"], in: path)
        try await run(["commit", "-q", "-m", "first"], in: path)
        if remote {
            let bare = root + "/" + name + "-remote.git"
            try await run(["init", "-q", "--bare", "-b", "main", bare], in: root)
            try await run(["remote", "add", "origin", bare], in: path)
            try await run(["push", "-q", "-u", "origin", "main"], in: path)
        }
        return path
    }

    func commit(_ file: String, in path: String, message: String = "change") async throws {
        try write(path + "/" + file, UUID().uuidString)
        try await run(["add", "--", file], in: path)
        try await run(["commit", "-q", "-m", message], in: path)
    }

    /// A pushed `feature` worktree of `app` whose `lib` submodule is checked out there.
    /// git refuses file URLs for submodules unless asked, since CVE-2022-39253.
    func worktreeWithSubmodule() async throws -> (repo: String, tree: String) {
        let allow = ["-c", "protocol.file.allow=always"]
        let library = try await repository("library")
        let repo = try await repository("app", remote: true)
        try await run(allow + ["submodule", "add", "-q", library, "lib"], in: repo)
        try await run(["commit", "-q", "-m", "add lib"], in: repo)
        try await run(["push", "-q", "origin", "main"], in: repo)
        let tree = root + "/feature"
        try await run(["worktree", "add", "-q", "-b", "feature", tree], in: repo)
        try await run(["push", "-q", "-u", "origin", "feature"], in: tree)
        try await run(allow + ["submodule", "update", "-q", "--init"], in: tree)
        return (repo, tree)
    }
}
