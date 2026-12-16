import Foundation
import PliProtocol
@testable import PliUI
import Testing

@MainActor @Suite struct LaunchPlanTests {
    private let runtime = try! RuntimeDirectory(temporaryDirectory: "/var/folders/x/T/")

    @Test func aSessionStartsFromTheLoginEnvironmentAsTheAppFoundIt() {
        let base = [
            "HOME": "/Users/me", "PATH": "/usr/bin:/bin", "TERM": "xterm-ghostty", "TERM_PROGRAM": "ghostty",
            "CLAUDECODE": "1", "ITERM_SESSION_ID": "w0", "ANTHROPIC_API_KEY": "secret", "LANG": "fr_FR.UTF-8",
            "SHELL": "/bin/zsh", "TMPDIR": "/var/folders/x/T/",
        ]
        // SPEC 6.2's renaming and removal happen in the helper, against what it gets here.
        #expect(LaunchPlan.environment(base: base, runtime: runtime, locale: "en_US") == base)
    }

    @Test func namesThatAnotherTerminalSetsAndPlisOwnSettingsStayOut() {
        let base = [
            "HOME": "/Users/me", "LC_TERMINAL": "iTerm2", "LC_TERMINAL_VERSION": "3", "TERM_SESSION_ID": "abc",
            "PLI_SUPPORT_DIRECTORY": "/tmp/support", "PLI_SMOKE": "/tmp/smoke", "LANG": "C", "TMPDIR": "/var/folders/x/T/",
        ]
        #expect(LaunchPlan.environment(base: base, runtime: runtime, locale: "en_US") == [
            "HOME": "/Users/me", "LANG": "C", "TMPDIR": "/var/folders/x/T/",
        ])
    }

    @Test func pliJoinsTheEndOfEveryFramesPath() {
        let folder = "/Applications/pli.app/Contents/Resources/bin"
        func path(_ base: [String: String], _ cli: String?) -> String? {
            LaunchPlan.environment(base: base, runtime: runtime, locale: "en_US", cliFolder: cli)["PATH"]
        }
        #expect(path(["PATH": "/usr/bin:/bin"], folder) == "/usr/bin:/bin:" + folder)
        #expect(path(["PATH": "/usr/bin:" + folder + ":/bin"], folder) == "/usr/bin:" + folder + ":/bin")
        #expect(path([:], folder) == "/usr/bin:/bin:/usr/sbin:/sbin:" + folder)
        #expect(path(["PATH": "/usr/bin:/bin"], nil) == "/usr/bin:/bin")
    }

    @Test func theHelperListensWhereTheAppLooks() throws {
        for base in [["LANG": "C"], ["LANG": "C", "TMPDIR": "/tmp/elsewhere/"], ["LANG": "C", "TMPDIR": "relative"]] {
            let environment = LaunchPlan.environment(base: base, runtime: runtime, locale: "en_US")
            #expect(RuntimeDirectory.default(environment: environment) == runtime, "\(base)")
        }
        let root = try RuntimeDirectory(temporaryDirectory: "/")
        #expect(RuntimeDirectory.default(environment: LaunchPlan.environment(base: [:], runtime: root, locale: "")) == root)
    }

    @Test func aLaunchWithNoLocaleGetsAUTF8One() {
        let environment = LaunchPlan.environment(base: ["HOME": "/Users/me"], runtime: runtime, locale: "de_DE@rg=chzzzz")
        #expect(environment["LANG"] == "de_DE.UTF-8")
        #expect(LaunchPlan.environment(base: [:], runtime: runtime, locale: "")["LANG"] == "en_US.UTF-8")
        #expect(LaunchPlan.environment(base: ["LC_ALL": "C"], runtime: runtime, locale: "en_US")["LANG"] == nil)
    }

    @Test func aLeafIsNamedForItsFolder() {
        #expect(LaunchPlan.name(worktree: "/Users/me/src/pli", home: "/Users/me") == "pli")
        #expect(LaunchPlan.name(worktree: "/Users/me", home: "/Users/me") == "~")
        #expect(LaunchPlan.name(worktree: "/", home: "/Users/me") == "/")
    }
}
