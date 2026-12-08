import AppKit
import Foundation
import PliDesign
import PliProtocol
import PliState
@testable import PliUI
import Testing

/// A new frame opens a terminal session, and Claude Code is one command away (SPEC 6.2, 14).
@MainActor @Suite struct ShellFramesTests {
    private let defaults = TestDefaults()

    private func controller(home: String = "/tmp") throws -> (AppController, TestRuntime) {
        let test = try TestRuntime()
        let environment = SessionEnvironment(
            runtime: test.runtime, stateDirectory: test.support, helpersDirectory: test.support.appendingPathComponent("helpers"),
            helperSource: nil, build: "pli test", processEnvironment: ["PATH": "/usr/bin:/bin", "HOME": home], home: home,
            locale: "en_US")
        return (
            AppController(environment: environment, defaults: defaults.defaults, capturePath: nil, system: StubSystemAppearance(.graphite)),
            test)
    }

    private func isShell(_ kind: SessionKind?) -> Bool {
        if case .shell? = kind { true } else { false }
    }

    private func isClaude(_ kind: SessionKind?) -> Bool {
        if case .claude? = kind { true } else { false }
    }

    // MARK: Every route

    @Test func cmdTOpensAShell() throws {
        let (app, _) = try controller()
        app.commands.perform(.newFrame)
        let id = try #require(app.manager.canvas.active)
        #expect(isShell(app.manager.record(for: id)?.kind))
        #expect(app.manager.record(for: id)?.worktree == "/tmp")
    }

    @Test func cmdShiftTOpensClaudeCodeWithAFreshConversation() throws {
        let (app, _) = try controller()
        app.commands.perform(.newClaudeFrame)
        app.commands.perform(.newClaudeFrame)
        let ids = app.manager.canvas.leaves
        #expect(ids.count == 2)
        var conversations: Set<UUID> = []
        for id in ids {
            guard case .claude(let conversation)? = app.manager.record(for: id)?.kind else {
                Issue.record("not a Claude Code frame")
                continue
            }
            conversations.insert(conversation)
        }
        #expect(conversations.count == 2)
    }

    @Test func bothNewFrameCommandsOpenInTheActiveFramesWorktree() async throws {
        let harness = try Harness()
        let fake = try FakeHelper(runtime: harness.test.runtime, worktree: "/private/tmp")
        var base = SessionRecord(
            id: fake.session, kind: .shell, worktree: "/private/tmp/atlas-fix", repository: "/private/tmp/atlas", name: "atlas-fix",
            created: Timestamp(milliseconds: 1))
        base.agent = .idle
        try harness.store.save(AppState(canvas: [fake.session], sessions: [base]))
        harness.manager.start()
        let shell = harness.manager.openLeaf(.shell)
        let claude = harness.manager.openLeaf(.claude)
        for id in [shell, claude] {
            #expect(harness.manager.record(for: id)?.worktree == "/private/tmp/atlas-fix")
        }
        #expect(isShell(harness.manager.record(for: shell)?.kind))
        #expect(isClaude(harness.manager.record(for: claude)?.kind))
    }

    @Test func theCatalogHoldsOneShellCommandAndOneClaudeCommand() {
        let frame = CommandCatalog.spec(.newFrame)
        #expect(frame?.title == "New Frame")
        #expect(frame?.shortcut == KeyEquivalent("t"))
        let claude = CommandCatalog.spec(.newClaudeFrame)
        #expect(claude?.title == "New Claude Code Frame")
        #expect(claude?.shortcut == KeyEquivalent("T", [.command, .shift]))
        #expect(claude?.group == .newFrames)
        #expect(!CommandCatalog.all.contains { $0.shortcut == KeyEquivalent("t", [.command, .option]) })
        #expect(!CommandCatalog.all.contains { $0.title == "New Shell Frame" })
    }

    @Test func theFrameMenuListsBothAndTheKeysReachThem() throws {
        let (app, _) = try controller()
        let menu = MainMenu.make(commands: app.commands)
        func items(_ menu: NSMenu) -> [NSMenuItem] { menu.items.flatMap { [$0] + ($0.submenu.map(items) ?? []) } }
        let found = items(menu)
        let shell = try #require(found.first { $0.keyEquivalent == "t" && $0.keyEquivalentModifierMask == [.command] })
        let claude = try #require(found.first { $0.keyEquivalent == "T" && $0.keyEquivalentModifierMask == [.command, .shift] })
        #expect(shell.title == "New Frame")
        #expect(claude.title == "New Claude Code Frame")
        #expect(shell.representedObject as? String == CommandID.newFrame.rawValue)
        #expect(claude.representedObject as? String == CommandID.newClaudeFrame.rawValue)
    }

    @Test func thePaletteRunsTheSameCommands() throws {
        _ = NSApplication.shared
        let (app, _) = try controller()
        let canvas = NSView(frame: .zero)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1800, height: 1131), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let host = WindowHost(canvas: canvas)
        window.contentView = host
        let model = AppearanceModel(system: StubSystemAppearance(.graphite))
        let palette = CommandPalette(
            host: host, commands: app.commands, sessions: app.manager.sessionsModel, appearance: model,
            uses: { [:] }, remember: { _ in }, activate: { _ in }, restoreFocus: {})
        let entries = palette.entries()
        let shell = try #require(entries.first { $0.id == "command.\(CommandID.newFrame)" })
        let claude = try #require(entries.first { $0.id == "command.\(CommandID.newClaudeFrame)" })
        #expect(shell.title == "New Frame")
        #expect(claude.title == "New Claude Code Frame")
        #expect(!entries.contains { $0.title == "New Shell Frame" })
        shell.run()
        let first = try #require(app.manager.canvas.active)
        #expect(isShell(app.manager.record(for: first)?.kind))
        claude.run()
        let second = try #require(app.manager.canvas.active)
        #expect(second != first)
        #expect(isClaude(app.manager.record(for: second)?.kind))
    }

    @Test func aPickedFolderAndAnOpenRequestOpenAShellInTheShownRoom() throws {
        let harness = try Harness()
        harness.manager.start()
        harness.manager.setRoom(.work)
        let favorite = Favorite(worktree: "/src/atlas", repository: "/src/atlas")
        harness.manager.setFavorites([favorite])
        let sidebar = PliUI.SidebarView(frame: NSRect(x: 0, y: 0, width: 260, height: 900))
        sidebar.connect(host: harness.manager, lifts: nil, commands: CommandRegistry())
        let controller = try #require(sidebar.controller)

        harness.manager.requestLeaf(.shell, in: SessionPlace(worktree: favorite.worktree, repository: favorite.repository))
        let fromFavorite = try #require(harness.manager.canvas.active)
        #expect(isShell(harness.manager.record(for: fromFavorite)?.kind))
        #expect(harness.manager.record(for: fromFavorite)?.worktree == "/src/atlas")
        #expect(harness.manager.record(for: fromFavorite)?.room == .work)

        let place = SessionPlace(worktree: "/src/atlas/.claude/worktrees/fix", repository: "/src/atlas")
        controller.open(place)
        let fromRequest = try #require(harness.manager.canvas.active)
        #expect(fromRequest != fromFavorite)
        #expect(harness.manager.record(for: fromRequest)?.worktree == "/src/atlas/.claude/worktrees/fix")
        #expect(harness.manager.record(for: fromRequest)?.room == .work)
        controller.open(SessionPlace(worktree: place.worktree + "/", repository: place.repository))
        #expect(harness.manager.canvas.leaves.count == 2, "a second request for the same worktree brings its frame forward")
    }

    @Test func theSidebarsDoorIsOpenFrame() throws {
        let harness = try Harness()
        harness.manager.start()
        let host: any SidebarHost = harness.manager
        host.openFrame(at: SessionPlace(worktree: "/src/harbor/.claude/worktrees/fix", repository: "/src/harbor"), interactive: true)
        let id = try #require(harness.manager.canvas.active)
        #expect(isShell(harness.manager.record(for: id)?.kind))
    }

    @Test func aFolderHoldsFramesAndStartsNone() throws {
        let harness = try Harness()
        let a = SessionID(), b = SessionID()
        try harness.store.save(AppState(sessions: [
            SessionRecord(id: a, kind: .shell, worktree: "/tmp", repository: "/tmp", name: "a", created: Timestamp(milliseconds: 1)),
            SessionRecord(id: b, kind: .claude(session: UUID()), worktree: "/tmp", repository: "/tmp", name: "b", created: Timestamp(milliseconds: 2)),
        ]))
        harness.manager.start()
        let before = harness.manager.canvas.leaves
        harness.manager.changeFolders(.create(FolderID(), name: "Work", holding: [a, b]))
        #expect(harness.manager.canvas.leaves == before)
        #expect(harness.manager.folders.count == 1)
    }

    // MARK: The login shell

    @Test func theLiveEnvironmentCarriesTheAccountsShell() {
        #expect(SessionEnvironment.live().loginShell == Account.loginShell())
        #expect(SessionEnvironment.live().loginShell?.hasPrefix("/") == true)
    }

    @Test func aLaunchEnvironmentTakesTheAccountsShellOverWhatItInherited() {
        let runtime = try! RuntimeDirectory(temporaryDirectory: "/tmp")
        let inherited = LaunchPlan.environment(
            base: ["SHELL": "/opt/other/fish", "HOME": "/Users/x"], runtime: runtime, locale: "en_US", loginShell: "/bin/zsh")
        #expect(inherited["SHELL"] == "/bin/zsh")
        #expect(inherited["HOME"] == "/Users/x")
        let none = LaunchPlan.environment(base: ["SHELL": "/opt/other/fish"], runtime: runtime, locale: "en_US", loginShell: nil)
        #expect(none["SHELL"] == "/opt/other/fish")
    }
}

@MainActor @Suite struct ShellFrameSpawnTests {
    private func stand(in test: TestRuntime) throws -> (URL, String) {
        let specOut = test.base.appendingPathComponent("spec.json").path
        let url = test.base.appendingPathComponent("stand-in.sh")
        let body = "#!/bin/sh\ncat > '\(specOut)'\nwhile [ -e \"$0\" ]; do sleep 0.05; done\n"
        try Data(body.utf8).write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        return (url, specOut)
    }

    private func spec(at path: String) -> LaunchSpec? {
        guard let data = FileManager.default.contents(atPath: path), !data.isEmpty else { return nil }
        return try? LaunchSpec(json: Array(data))
    }

    private func record(_ id: SessionID, kind: SessionKind, worktree: String) -> SessionRecord {
        SessionRecord(
            id: id, kind: kind, worktree: worktree, repository: worktree, name: LaunchPlan.name(worktree: worktree, home: "/tmp"),
            created: Timestamp(milliseconds: 1))
    }

    @Test func aShellFrameStartsTheAccountsLoginShellInItsWorktree() async throws {
        let test = try TestRuntime()
        let (helper, specOut) = try stand(in: test)
        let shell = try #require(Account.loginShell())
        let harness = try Harness(test: test, helper: helper, extraEnvironment: ["SHELL": "/opt/other/fish"], loginShell: shell)
        harness.manager.start()
        let id = harness.manager.openLeaf(.shell, in: SessionPlace(worktree: "/private/tmp", repository: "/private/tmp"))
        #expect(await eventually { spec(at: specOut) != nil })
        let launched = try #require(spec(at: specOut))
        #expect(launched.session == id)
        #expect(launched.kind == .shell)
        #expect(launched.claudeSession == nil)
        #expect(!launched.resume)
        #expect(launched.worktree == "/private/tmp")
        #expect(launched.environment?["SHELL"] == shell)
    }

    @Test func aShellFrameAfterARebootComesBackAsAFreshShellInItsWorktree() async throws {
        let test = try TestRuntime()
        let (helper, specOut) = try stand(in: test)
        let harness = try Harness(test: test, helper: helper)
        let id = SessionID()
        var saved = record(id, kind: .shell, worktree: "/private/tmp")
        saved.agent = .working
        try harness.store.save(AppState(canvas: [id], sessions: [saved]))
        harness.manager.start()
        try await Task.sleep(for: .milliseconds(100))
        #expect(spec(at: specOut) == nil, "nothing starts until the frame is opened")
        #expect(harness.manager.status(for: id) == .dormant)
        harness.manager.activate(id)
        #expect(harness.manager.canvas.active == id)
        #expect(await eventually { spec(at: specOut) != nil })
        let launched = try #require(spec(at: specOut))
        #expect(launched.session == id)
        #expect(launched.kind == .shell)
        #expect(launched.worktree == "/private/tmp")
        #expect(launched.claudeSession == nil)
        #expect(!launched.resume)
        #expect(harness.manager.record(for: id)?.kind == .shell)
    }

    // MARK: Records

    private func claudeRecord(_ id: SessionID) -> SessionRecord {
        var claude = record(id, kind: .claude(session: UUID(uuidString: "0F8FAD5B-D9CB-469F-A165-70867728950E")!), worktree: "/src/atlas/.claude/worktrees/fix")
        claude.repository = "/src/atlas"
        claude.agent = .done(seen: false)
        return claude
    }

    @Test func existingClaudeRecordsSurviveALoadAndSaveUnchanged() throws {
        let harness = try Harness()
        let claude = SessionID(), shell = SessionID()
        try harness.store.save(AppState(
            canvas: [claude], sessions: [claudeRecord(claude), record(shell, kind: .shell, worktree: "/src/harbor")], parked: [shell]))
        let file = harness.test.support.appendingPathComponent("state.json")
        let before = try Data(contentsOf: file)
        harness.manager.start()
        harness.manager.flushSave()
        let after = try Data(contentsOf: file)
        // Which frames show is the canvas's own business and a dormant one parks, but every record is as it was written.
        func records(_ data: Data) throws -> NSArray {
            let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            return try #require(object?["sessions"] as? NSArray)
        }
        #expect(try records(after) == records(before))
        let reread = try harness.store.load().state
        #expect(reread.sessions.first { $0.id == claude } == claudeRecord(claude))
    }

    @Test func aNewShellFrameLeavesTheClaudeRecordsAsTheyWere() throws {
        let harness = try Harness()
        let claude = SessionID()
        try harness.store.save(AppState(canvas: [claude], sessions: [claudeRecord(claude)]))
        harness.manager.start()
        let shell = harness.manager.openLeaf(.shell)
        harness.manager.flushSave()
        let saved = try harness.store.load().state
        #expect(saved.sessions.first { $0.id == claude } == claudeRecord(claude))
        #expect(saved.sessions.first { $0.id == shell }?.kind == .shell)
    }

    // MARK: Marks and names

    @Test func aShellFrameWithNothingRunningShowsTheIdleMark() async throws {
        let harness = try Harness()
        let fake = try FakeHelper(runtime: harness.test.runtime, kind: .shell, worktree: "/src/atlas/.claude/worktrees/fix")
        var saved = record(fake.session, kind: .shell, worktree: "/src/atlas/.claude/worktrees/fix")
        saved.repository = "/src/atlas"
        try harness.store.save(AppState(canvas: [fake.session], sessions: [saved]))
        harness.manager.start()
        #expect(await eventually { harness.manager.status(for: fake.session) == .live })
        #expect(harness.manager.mark(for: fake.session) == .smallDimDot)
        let summary = try #require(harness.manager.sessionsModel[fake.session])
        #expect(summary.repository == "atlas")
        #expect(summary.worktree == "fix")
        #expect(summary.mark == .smallDimDot)
    }
}
