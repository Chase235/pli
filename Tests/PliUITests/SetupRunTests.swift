import AppKit
import PliProtocol
import PliState
@testable import PliUI
import Testing

/// A stand-in for the main window, so no test takes the owner's screen.
@MainActor private final class SetupStage: NSWindow {
    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 1200, height: 800), styleMask: [.borderless], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
    }

    override var canBecomeKey: Bool { true }
    override func makeKeyAndOrderFront(_ sender: Any?) {}
    override func toggleFullScreen(_ sender: Any?) {}
}

/// The app wired as it launches, on a state folder and defaults the test owns, with `claude` stood in.
@MainActor private final class SetupRig {
    let stage = SetupStage()
    let controller: AppController

    init(test: TestRuntime, defaults: TestDefaults, setup: SetupHost?) {
        let environment = SessionEnvironment(
            runtime: test.runtime, stateDirectory: test.support, helpersDirectory: test.support.appendingPathComponent("helpers"),
            helperSource: nil, build: "pli test", processEnvironment: ["PATH": "/usr/bin:/bin", "HOME": "/tmp"],
            home: "/tmp", locale: "en_US", saveDelay: .milliseconds(20))
        controller = AppController(environment: environment, defaults: defaults.defaults, capturePath: nil, system: StubSystemAppearance(.graphite))
        controller.setup = setup
        let stage = self.stage
        controller.windowFactory = { view in
            stage.contentView = view
            return stage
        }
    }

    func launch() {
        controller.launch()
        controller.endLaunchHold()
    }

    var setupFrames: [SessionRecord] {
        controller.manager.canvas.leaves.compactMap { controller.manager.record(for: $0) }.filter { $0.name == SetupLaunch.frameName }
    }
}

@MainActor @Suite(.serialized) struct SetupRunTests {
    private static let shipped = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "../../Resources/setup.md")
        .standardizedFileURL

    private func host(claude: Bool) -> SetupHost {
        let template = try? String(contentsOf: Self.shipped, encoding: .utf8)
        return SetupHost(searchPath: { ["/fake/bin"] }, template: { template }, isExecutable: { claude && $0 == "/fake/bin/claude" })
    }

    @Test func aFreshLaunchOpensOneSetupFrameInPersonalAndTheNextLaunchNone() async throws {
        let test = try TestRuntime()
        let defaults = TestDefaults()
        let first = SetupRig(test: test, defaults: defaults, setup: host(claude: true))
        first.launch()
        #expect(await eventually { first.setupFrames.count == 1 })
        let record = try #require(first.setupFrames.first)
        #expect(record.room == .personal && record.worktree == "/tmp")
        guard case .claude = record.kind else {
            Issue.record("the Setup frame runs Claude Code")
            return
        }
        #expect(first.controller.manager.room == .personal)
        first.controller.manager.flushSave()

        let second = SetupRig(test: test, defaults: defaults, setup: host(claude: true))
        second.launch()
        try await Task.sleep(for: .milliseconds(300))
        #expect(second.setupFrames.count == 1, "the saved Setup frame comes back, and no second one opens")
    }

    @Test func withoutClaudeTheSetupFrameIsThePanel() async throws {
        let rig = SetupRig(test: try TestRuntime(), defaults: TestDefaults(), setup: host(claude: false))
        rig.launch()
        #expect(await eventually { rig.setupFrames.count == 1 })
        #expect(rig.setupFrames.first?.extras[SessionManager.setupMark] == SessionManager.panelMark)
    }

    @Test func aControllerWithNoSetupHostNeverStartsSetup() async throws {
        let defaults = TestDefaults()
        let rig = SetupRig(test: try TestRuntime(), defaults: defaults, setup: nil)
        rig.launch()
        try await Task.sleep(for: .milliseconds(300))
        #expect(rig.setupFrames.isEmpty && defaults.defaults.object(forKey: SetupTrigger.startedKey) == nil)
    }
}
