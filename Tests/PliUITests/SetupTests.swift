import Foundation
import PliProtocol
import PliState
@testable import PliUI
import Testing

@MainActor @Suite(.serialized) struct SetupTests {
    @Test func setupStartsOnceOnAFreshStateOnly() throws {
        let defaults = try #require(UserDefaults(suiteName: "pli.setup.\(UUID().uuidString)"))
        #expect(!SetupTrigger.claim(fresh: false, defaults: defaults))
        #expect(defaults.object(forKey: SetupTrigger.startedKey) == nil)
        #expect(SetupTrigger.claim(fresh: true, defaults: defaults))
        #expect(!SetupTrigger.claim(fresh: true, defaults: defaults))
    }

    @Test func startedFreshReadsTheLoad() throws {
        let harness = try Harness()
        harness.manager.start()
        #expect(harness.manager.startedFresh)
        harness.manager.requestLeaf(.shell)
        harness.manager.flushSave()
        let again = try Harness(test: harness.test)
        again.manager.start()
        #expect(!again.manager.startedFresh)
    }

    @Test func theArgumentsAreTheSpecs() {
        #expect(SetupLaunch.arguments(guide: "/s/setup.md", command: "/b/pli") == [
            "-n", "Setup", "--model", "sonnet", "--append-system-prompt-file", "/s/setup.md", "--allowedTools", "Bash(/b/pli *)",
            "--", "Show me around pli.",
        ], "--allowedTools takes every word up to the next option, so -- ends its list before the opening line")
        #expect(SetupLaunch.installPage.absoluteString == "https://code.claude.com/docs/en/setup")
    }

    @Test func aResumeDropsTheFirstStartArguments() throws {
        let harness = try Harness()
        let record = SessionRecord(
            id: SessionID(), kind: .claude(session: UUID()), worktree: "/tmp", repository: "/tmp", name: "Setup", created: .now())
        let size = try #require(TerminalSize(columns: 80, rows: 24))
        let fresh = SessionManager.launchSpec(
            record, size: size, resume: false, environment: harness.manager.environment, room: .personal, claudeArguments: ["-n", "Setup"])
        let resumed = SessionManager.launchSpec(
            record, size: size, resume: true, environment: harness.manager.environment, room: .personal, claudeArguments: ["-n", "Setup"])
        #expect(fresh.claudeArguments == ["-n", "Setup"] && resumed.claudeArguments.isEmpty)
    }

    @Test func theSetupFrameOpensInPersonalAtHome() throws {
        let harness = try Harness()
        harness.manager.start()
        harness.manager.setRoom(.work)
        let id = harness.manager.openSetup(arguments: ["-n", "Setup"])
        let record = try #require(harness.manager.record(for: id))
        #expect(record.room == .personal && record.worktree == "/tmp" && record.name == "Setup")
        #expect(harness.manager.room == .work, "the manager opens it in Personal whatever room shows; the app switches")
        let panel = harness.manager.openSetup(arguments: nil)
        #expect(harness.manager.record(for: panel)?.extras["setup"] == .string("panel"))
        harness.manager.closeSetupPanels()
        #expect(harness.manager.record(for: panel) == nil && harness.manager.record(for: id) != nil)
    }

    @Test func findsClaudeOnTheLoginPathOrTheNativeInstallFolder() {
        #expect(SetupLaunch.claudeFolder(searchPath: ["/opt/homebrew/bin"], home: "/h") { $0 == "/opt/homebrew/bin/claude" } == "/opt/homebrew/bin")
        #expect(SetupLaunch.claudeFolder(searchPath: ["/usr/bin"], home: "/h") { $0 == "/h/.local/bin/claude" } == "/h/.local/bin")
        #expect(SetupLaunch.claudeFolder(searchPath: [], home: "/h") { $0 == "/h/.claude/local/claude" } == "/h/.claude/local")
        #expect(SetupLaunch.claudeFolder(searchPath: ["/usr/bin"], home: "/h") { _ in false } == nil)
    }

    /// A `claude` found only in a native install folder is not on the login PATH the frame runs under, so the Setup frame
    /// carries that folder and its PATH gains it.
    @Test func aFolderOffTheLoginPathRidesWithTheSetupFrame() throws {
        let harness = try Harness()
        harness.manager.start()
        let id = harness.manager.openSetup(arguments: ["--model", "sonnet"], pathFolder: "/h/.local/bin")
        let record = try #require(harness.manager.record(for: id))
        #expect(record.extras[LaunchPlan.pathFolderKey] == .string("/h/.local/bin"))
        let path = LaunchPlan.environment(
            base: ["PATH": "/usr/bin:/bin"], runtime: harness.test.runtime, locale: "en_US", record: record, cliFolder: "/b")["PATH"]
        #expect(path == "/usr/bin:/bin:/b:/h/.local/bin")
        let plain = harness.manager.openSetup(arguments: ["--model", "sonnet"])
        #expect(harness.manager.record(for: plain)?.extras[LaunchPlan.pathFolderKey] == nil)
    }

    @Test func setUpPliIsInThePalette() {
        #expect(CommandCatalog.spec(.setUp)?.title == "Set Up pli")
        #expect(CommandCatalog.spec(.setUp)?.group == .paletteOnly && CommandCatalog.spec(.setUp)?.shortcut == nil)
    }
}
