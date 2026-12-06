import Darwin
import Foundation
import Testing
@testable import PliGit

private struct Sandbox {
    let root: TemporaryDirectory

    init() throws { root = try TemporaryDirectory() }

    var path: String { root.path }

    @discardableResult
    func script(_ relative: String, _ body: String, executable: Bool = true) throws -> String {
        let file = path + "/" + relative
        try FileManager.default.createDirectory(
            atPath: (file as NSString).deletingLastPathComponent, withIntermediateDirectories: true
        )
        try ("#!/bin/sh\n" + body + "\n").write(toFile: file, atomically: true, encoding: .utf8)
        chmod(file, executable ? 0o755 : 0o644)
        return file
    }

    func directory(_ relative: String) throws -> String {
        let directory = path + "/" + relative
        try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        return directory
    }

    /// A shell that ignores its arguments and prints a login environment with `PATH` set to `$FAKE_PATH`.
    func loginShell(junk: String = "", extra: String = "") throws -> String {
        try script("shell", """
        printf '\(junk)'
        printf 'HOME=/tmp/fake-home\\0PATH=%s\\0EDITOR=vi\\0\(extra)' "$FAKE_PATH"
        """)
    }

    func configuration(shell: String, path: [String], fallback: [String] = [], xcrun: String? = nil) -> ToolResolver.Configuration {
        ToolResolver.Configuration(
            shell: shell,
            environment: ["FAKE_PATH": path.joined(separator: ":"), "PATH": "/usr/bin:/bin"],
            fallbackSearchPath: fallback,
            gitShim: self.path + "/shim/git",
            xcrun: xcrun ?? self.path + "/no-xcrun",
            timeout: .seconds(5)
        )
    }
}

@Suite struct ToolResolverTests {
    @Test func resolvesBothToolsFromTheLoginShellPath() async throws {
        let box = try Sandbox()
        defer { box.root.remove() }
        let git = try box.script("one/git", "exit 0")
        let wt = try box.script("two/wt", "exit 0")
        let shell = try box.loginShell(junk: "Welcome to a chatty profile\\n")
        let resolver = ToolResolver(configuration: box.configuration(
            shell: shell, path: [box.path + "/one", "relative/bin", "", box.path + "/two"]
        ))

        let tools = await resolver.resolve()
        #expect(tools.git == git)
        #expect(tools.wt == wt)
        #expect(tools.source == .loginShell(shell))
        #expect(tools.searchPath == [box.path + "/one", box.path + "/two"])
        #expect(tools.environment["HOME"] == "/tmp/fake-home")
        #expect(tools.environment["EDITOR"] == "vi")
    }

    @Test func passesTheLoginAndCommandFlags() async throws {
        let box = try Sandbox()
        defer { box.root.remove() }
        let record = box.path + "/args"
        let shell = try box.script("shell", """
        printf '%s|' "$@" > '\(record)'
        printf 'PATH=/usr/bin\\0'
        """)
        _ = await ToolResolver(configuration: box.configuration(shell: shell, path: [])).resolve()
        #expect(try String(contentsOfFile: record, encoding: .utf8) == "-l|-c|/usr/bin/env -0|")
    }

    @Test func skipsFilesThatAreNotExecutableAndFoldersNamedLikeTheTool() async throws {
        let box = try Sandbox()
        defer { box.root.remove() }
        try box.script("a/git", "exit 0", executable: false)
        _ = try box.directory("b/git")
        let git = try box.script("c/git", "exit 0")
        let shell = try box.loginShell()
        let tools = await ToolResolver(configuration: box.configuration(
            shell: shell, path: [box.path + "/a", box.path + "/b", box.path + "/c"]
        )).resolve()
        #expect(tools.git == git)
        #expect(tools.wt == nil)
    }

    @Test func replacesTheShimWithTheBinaryXcrunFinds() async throws {
        let box = try Sandbox()
        defer { box.root.remove() }
        try box.script("shim/git", "exit 0")
        let real = try box.script("Developer/usr/bin/git", "exit 0")
        let xcrun = try box.script("xcrun", "[ \"$1 $2\" = '--find git' ] && echo '\(real)'")
        let shell = try box.loginShell()
        let tools = await ToolResolver(configuration: box.configuration(
            shell: shell, path: [box.path + "/shim"], xcrun: xcrun
        )).resolve()
        #expect(tools.git == real)
    }

    @Test(arguments: ["exit 1", "echo relative/git", "echo /nonexistent/git", "echo SHIM", "printf ''"])
    func keepsTheShimWhenXcrunHasNoBetterAnswer(body: String) async throws {
        let box = try Sandbox()
        defer { box.root.remove() }
        let shim = try box.script("shim/git", "exit 0")
        let xcrun = try box.script("xcrun", body.replacingOccurrences(of: "SHIM", with: shim))
        let shell = try box.loginShell()
        let tools = await ToolResolver(configuration: box.configuration(
            shell: shell, path: [box.path + "/shim"], xcrun: xcrun
        )).resolve()
        #expect(tools.git == shim)
    }

    @Test func fallsBackWhenTheShellHangs() async throws {
        let box = try Sandbox()
        defer { box.root.remove() }
        let git = try box.script("fallback/git", "exit 0")
        let shell = try box.script("shell", "sleep 30")
        var configuration = box.configuration(shell: shell, path: [], fallback: [box.path + "/fallback"])
        configuration.timeout = .milliseconds(300)
        let clock = ContinuousClock()
        let start = clock.now
        let tools = await ToolResolver(configuration: configuration).resolve()
        #expect(clock.now - start < .seconds(3))
        #expect(tools.git == git)
        #expect(tools.searchPath.first == box.path + "/fallback")
        guard case .fallback = tools.source else {
            Issue.record("expected a fallback, got \(tools.source)")
            return
        }
    }

    @Test(arguments: ["exit 1", "printf 'no environment here'", "printf 'HOME=/x\\0'"])
    func fallsBackWhenTheShellPrintsNoPath(body: String) async throws {
        let box = try Sandbox()
        defer { box.root.remove() }
        let shell = try box.script("shell", body)
        let tools = await ToolResolver(configuration: box.configuration(shell: shell, path: [], fallback: ["/opt/pli-test/bin", "/bin"])).resolve()
        guard case .fallback = tools.source else {
            Issue.record("expected a fallback, got \(tools.source)")
            return
        }
        #expect(tools.environment["PATH"] == "/opt/pli-test/bin:/bin:/usr/bin")
        #expect(tools.searchPath == ["/opt/pli-test/bin", "/bin", "/usr/bin"])
    }

    @Test func fallsBackWhenTheShellIsMissing() async throws {
        let box = try Sandbox()
        defer { box.root.remove() }
        let tools = await ToolResolver(configuration: box.configuration(shell: "/nonexistent/shell", path: [])).resolve()
        guard case .fallback = tools.source else {
            Issue.record("expected a fallback, got \(tools.source)")
            return
        }
    }

    @Test func findsNothingWhenNoDirectoryHoldsTheTools() async throws {
        let box = try Sandbox()
        defer { box.root.remove() }
        let shell = try box.loginShell()
        let empty = try box.directory("empty")
        let tools = await ToolResolver(configuration: box.configuration(shell: shell, path: [empty], fallback: [empty])).resolve()
        #expect(tools.git == nil)
        #expect(tools.wt == nil)
    }

    @Test func multilineValuesDoNotDisturbOtherRecords() async throws {
        let box = try Sandbox()
        defer { box.root.remove() }
        let git = try box.script("bin/git", "exit 0")
        let shell = try box.loginShell(extra: "MULTI=one\\ntwo\\0")
        let tools = await ToolResolver(configuration: box.configuration(shell: shell, path: [box.path + "/bin"])).resolve()
        #expect(tools.git == git)
        #expect(tools.environment["MULTI"] == "one\ntwo")
    }

    @Test func runsTheShellOnceAndCachesTheAnswer() async throws {
        let box = try Sandbox()
        defer { box.root.remove() }
        let counter = box.path + "/count"
        let shell = try box.script("shell", """
        echo x >> '\(counter)'
        sleep 0.2
        printf 'PATH=/usr/bin\\0'
        """)
        let resolver = ToolResolver(configuration: box.configuration(shell: shell, path: []))
        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<6 { group.addTask { _ = await resolver.resolve() } }
        }
        _ = await resolver.resolve()
        #expect(try String(contentsOfFile: counter, encoding: .utf8) == "x\n")

        _ = await resolver.refresh()
        #expect(try String(contentsOfFile: counter, encoding: .utf8) == "x\nx\n")
    }
}

@Suite struct LoginEnvironmentTests {
    @Test func parsesRecordsAndSkipsJunk() {
        let parsed = LoginEnvironment.parse(Array("motd line\nbanner\nA=1\0B=two=parts\0bad record\0_=x\0C=\0".utf8))
        #expect(parsed == ["A": "1", "B": "two=parts", "_": "x", "C": ""])
    }

    @Test func ignoresTrailingBytesAfterTheLastRecord() {
        let parsed = LoginEnvironment.parse(Array("A=1\0logout chatter".utf8))
        #expect(parsed == ["A": "1"])
    }

    @Test func emptyOrJunkOnlyIsNil() {
        #expect(LoginEnvironment.parse([]) == nil)
        #expect(LoginEnvironment.parse(Array("no records at all".utf8)) == nil)
    }

    @Test func searchPathKeepsOnlyAbsoluteDirectoriesOnce() {
        #expect(LoginEnvironment.searchPath("/a::b:/c:/a/:./d:/c") == ["/a", "/c"])
    }
}
