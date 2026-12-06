import AppKit
import PliProtocol
import PliState
@testable import PliUI
import Testing

@MainActor private func image() throws -> CGImage {
    SplashImage.searchFolders = [URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appending(path: "Resources")]
    return try #require(SplashImage.load())
}

/// A stand-in for the main window that records what it is asked, so no test takes the owner's screen.
@MainActor private final class StageWindow: NSWindow {
    private(set) var ordered = false
    private(set) var deminiaturized = 0
    private var key = false
    var isHeldMinimized = false

    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 1200, height: 800), styleMask: [.borderless], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
    }

    override var canBecomeKey: Bool { true }
    override var isKeyWindow: Bool { key }
    override var isMiniaturized: Bool { isHeldMinimized }

    override func makeKeyAndOrderFront(_ sender: Any?) {
        ordered = true
        key = true
    }

    override func deminiaturize(_ sender: Any?) {
        deminiaturized += 1
        isHeldMinimized = false
    }

    override func toggleFullScreen(_ sender: Any?) {}
}

/// The app wired as it runs, with the system's quit calls stood in so nothing ends the test process.
@MainActor private final class Rig {
    let stage = StageWindow()
    let test: TestRuntime
    let defaults = TestDefaults()
    var reason = QuitReason.owner
    private(set) var replies: [Bool] = []
    private(set) var answers: [NSApplication.TerminateReply] = []
    private(set) var controller: AppController!

    init(splash: Bool = false, records: [SessionRecord] = []) throws {
        test = try TestRuntime()
        if !records.isEmpty { try StateStore(directory: test.support).save(AppState(canvas: records.map(\.id), sessions: records)) }
        let environment = SessionEnvironment(
            runtime: test.runtime, stateDirectory: test.support, helpersDirectory: test.support.appendingPathComponent("helpers"),
            helperSource: nil, build: "pli test", processEnvironment: ["PATH": "/usr/bin:/bin", "HOME": "/tmp"],
            home: "/tmp", locale: "en_US", saveDelay: .milliseconds(20))
        let wakes = Wakes()
        let settings: SplashSettings? = splash ? SplashSettings(
            image: { try? image() }, screen: { nil }, reducesMotion: { false }, timer: wakes.timer, present: { _ in }) : nil
        controller = AppController(
            environment: environment, defaults: defaults.defaults, capturePath: nil, system: StubSystemAppearance(.graphite), splash: settings,
            quit: QuitEnvironment(
                reason: { [unowned self] in reason }, reply: { [unowned self] in replies.append($0) },
                terminate: { [unowned self] in answers.append(controller.applicationShouldTerminate(NSApp)) }))
        let stage = self.stage
        controller.windowFactory = { view in
            stage.contentView = view
            return stage
        }
        controller.launch()
    }

    var host: WindowHost? { stage.contentView as? WindowHost }
    var commands: CommandRegistry { controller.commands }
    var quitOverlay: QuitOverlay? { host?.subviews.compactMap { $0 as? QuitOverlay }.first }
    var settingsOverlay: SettingsOverlay? { host?.subviews.compactMap { $0 as? SettingsOverlay }.first }

    func escape() {
        guard let panel = quitOverlay?.panel else { return }
        let event = NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: stage.windowNumber, context: nil,
            characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: 53)!
        panel.keyDown(with: event)
    }

    func end() {
        controller.manager.disconnect()
        stage.close()
    }
}

/// The one-shot wakes the splash asks for, held and never fired.
@MainActor private final class Wakes {
    var timer: LiftTracker.Timer {
        { _, _ in { } }
    }
}

@MainActor @Suite struct QuitAppTests {
    @Test func cmdQAsksInsteadOfQuittingAndTheAppWaits() throws {
        let rig = try Rig()
        defer { rig.end() }
        #expect(rig.commands.perform(.quit))
        #expect(rig.answers == [.terminateLater])
        #expect(rig.quitOverlay != nil)
        #expect(rig.replies.isEmpty)
        #expect(rig.controller.quitConfirmation.isAsking)
    }

    @Test func theCardComingForwardCancelsAFrameRename() throws {
        let id = SessionID()
        let rig = try Rig(records: [
            SessionRecord(id: id, kind: .shell, worktree: "/work/atlas/fix", repository: "/work/atlas", name: "fix", created: .now())
        ])
        defer { rig.end() }
        func sidebar(_ view: NSView?) -> PliUI.SidebarView? {
            if let found = view as? PliUI.SidebarView { return found }
            return view?.subviews.lazy.compactMap { sidebar($0) }.first
        }
        let controller = try #require(sidebar(rig.host)?.controller)
        controller.beginRename(frame: id)
        #expect(controller.renaming == .frame(id))
        rig.controller.quitConfirmation.quit()
        #expect(rig.quitOverlay != nil)
        #expect(controller.renaming == nil, "a quit that does not come by a command still puts the edit away")
    }

    @Test func theAppAnswersTheSystemAfterTheOwnerChooses() throws {
        let rig = try Rig()
        defer { rig.end() }
        rig.commands.perform(.quit)
        rig.escape()
        #expect(rig.replies == [false])
        #expect(rig.quitOverlay == nil)
        rig.commands.perform(.quit)
        rig.commands.perform(.quit)
        #expect(rig.replies == [false, true], "a second Cmd-Q quits")
    }

    private func cmdQ(repeating: Bool) throws -> NSEvent {
        try #require(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [.command], timestamp: 0, windowNumber: 0, context: nil,
                characters: "q", charactersIgnoringModifiers: "q", isARepeat: repeating, keyCode: 12))
    }

    @Test func aHeldCmdQOpensTheCardAndItsRepeatsDoNotAnswerIt() throws {
        let rig = try Rig()
        defer { rig.end() }
        let menu = MainMenu.make(commands: rig.commands)
        #expect(menu.performKeyEquivalent(with: try cmdQ(repeating: false)))
        #expect(rig.controller.quitConfirmation.isAsking)
        for _ in 0..<3 { _ = menu.performKeyEquivalent(with: try cmdQ(repeating: true)) }
        #expect(rig.replies.isEmpty, "a repeat of the press that opened the card is not the second press")
        #expect(rig.controller.quitConfirmation.isAsking)
        #expect(rig.quitOverlay != nil)
        #expect(menu.performKeyEquivalent(with: try cmdQ(repeating: false)))
        #expect(rig.replies == [true], "a fresh press quits")
    }

    @Test func aRepeatedCmdQDoesNotOpenTheCardAgainAfterCancel() throws {
        let rig = try Rig()
        defer { rig.end() }
        let menu = MainMenu.make(commands: rig.commands)
        _ = menu.performKeyEquivalent(with: try cmdQ(repeating: false))
        rig.escape()
        #expect(rig.quitOverlay == nil)
        _ = menu.performKeyEquivalent(with: try cmdQ(repeating: true))
        #expect(rig.quitOverlay == nil)
        #expect(rig.answers == [.terminateLater])
    }

    @Test(arguments: [QuitReason.logOut, .restart, .shutDown])
    func aLogOutRestartOrShutDownQuitsAtOnce(_ reason: QuitReason) throws {
        let rig = try Rig()
        defer { rig.end() }
        rig.reason = reason
        rig.commands.perform(.quit)
        #expect(rig.answers == [.terminateNow])
        #expect(rig.quitOverlay == nil)
    }

    @Test func aQuitDuringTheSplashHasNoWindowToAskInAndQuitsAtOnce() throws {
        let rig = try Rig(splash: true)
        defer { rig.end() }
        #expect(rig.controller.splash?.isShowing == true)
        rig.commands.perform(.quit)
        #expect(rig.answers == [.terminateNow])
        #expect(rig.quitOverlay == nil)
    }

    @Test func settingsClosesFirstAndTheCardShows() throws {
        let rig = try Rig()
        defer { rig.end() }
        rig.commands.perform(.settings)
        #expect(rig.settingsOverlay != nil)
        rig.commands.perform(.quit)
        #expect(rig.settingsOverlay == nil, "settings is put away")
        #expect(rig.quitOverlay != nil)
        #expect(rig.stage.firstResponder === rig.quitOverlay?.panel)
        rig.escape()
        #expect(rig.settingsOverlay == nil, "and does not come back with Cancel")
    }

    @Test func thePaletteClosesFirstAndTheCardShows() throws {
        let rig = try Rig()
        defer { rig.end() }
        rig.commands.perform(.commandPalette)
        let palette = rig.host?.subviews.compactMap { $0 as? PaletteOverlay }.first
        #expect(palette?.isHidden == false)
        rig.commands.perform(.quit)
        #expect(palette?.isHidden == true)
        #expect(rig.quitOverlay != nil)
    }

    @Test func noCommandReachesTheCanvasWhileTheCardShows() throws {
        let rig = try Rig()
        defer { rig.end() }
        rig.commands.perform(.quit)
        let before = rig.controller.manager.canvas.leaves.count
        for id in [CommandID.newFrame, .newClaudeFrame, .closeFrame, .settings, .commandPalette, .toggleSidebar, .quitAndEndSessions] {
            #expect(!rig.commands.perform(id), "\(id)")
        }
        #expect(rig.controller.manager.canvas.leaves.count == before)
        #expect(rig.host?.subviews.contains { $0 is SettingsOverlay } == false)
    }

    @Test func quitAndEndEverySessionAsksOnItsOwnAndNotAgain() throws {
        let rig = try Rig()
        defer { rig.end() }
        #expect(rig.controller.manager.canvas.leaves.isEmpty)
        rig.commands.perform(.quitAndEndSessions)
        #expect(rig.answers == [.terminateNow], "with nothing to end it is an ordinary quit the owner chose by name")
        #expect(rig.quitOverlay == nil)
    }

    @Test func aMinimizedWindowAndAHiddenAppComeForwardBeforeTheCardShows() throws {
        let rig = try Rig()
        defer { rig.end() }
        rig.stage.isHeldMinimized = true
        rig.commands.perform(.quit)
        #expect(rig.stage.deminiaturized == 1)
        #expect(rig.stage.isKeyWindow)
        #expect(rig.quitOverlay != nil)
    }

    @Test func theMenusQuitItemIsTheCommandAndKeepsCmdQ() throws {
        let rig = try Rig()
        defer { rig.end() }
        let quit = try #require(rig.commands.command(.quit))
        #expect(quit.shortcut == KeyEquivalent("q") && quit.title == "Quit pli")
        #expect(quit.isEnabled())
    }

    @Test func afterCancelEveryCommandRunsAgain() throws {
        let rig = try Rig()
        defer { rig.end() }
        rig.commands.perform(.quit)
        rig.escape()
        let before = rig.controller.manager.canvas.leaves.count
        #expect(rig.commands.perform(.settings))
        #expect(rig.settingsOverlay != nil)
        #expect(rig.controller.manager.canvas.leaves.count == before)
    }
}
