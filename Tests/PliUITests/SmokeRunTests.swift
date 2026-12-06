import Foundation
import PliProtocol
import PliRender
@testable import PliUI
import Testing

@MainActor @Suite struct SmokeRunTests {
    @Test func theCaptureFolderFollowsTheFlag() throws {
        #expect(try SmokeRun.folder(in: ["pli"]) == nil)
        #expect(try SmokeRun.folder(in: ["pli", "--smoke", "/tmp/captures"]) == "/tmp/captures")
        #expect(throws: SmokeError.self) { try SmokeRun.folder(in: ["pli", "--smoke"]) }
        #expect(throws: SmokeError.self) { try SmokeRun.folder(in: ["pli", "--smoke", "captures"]) }
    }

    @Test func theRunIsOneSessionAtRestFiveSecondsUnlessAsked() throws {
        let plain = try SmokeRun.plan(in: ["pli", "--smoke", "/tmp/c"])
        #expect(plain.sessions == 1)
        #expect(plain.rest == .seconds(5))
        let asked = try SmokeRun.plan(in: ["pli", "--smoke", "/tmp/c", "--sessions", "3", "--rest", "60"])
        #expect(asked.sessions == 3)
        #expect(asked.rest == .seconds(60))
        #expect(try SmokeRun.plan(in: ["pli", "--smoke", "/tmp/c", "--sessions", "10"]).sessions == 10)
        for bad in [["--sessions"], ["--sessions", "0"], ["--sessions", "11"], ["--sessions", "x"], ["--rest", "0"], ["--rest", "601"], ["--rest"]] {
            #expect(throws: SmokeError.self) { try SmokeRun.plan(in: ["pli", "--smoke", "/tmp/c"] + bad) }
        }
    }

    @Test func theSettingsFlagOpensTheCardBeforeTheRest() throws {
        #expect(try SmokeRun.plan(in: ["pli", "--smoke", "/tmp/c"]).settings == false)
        #expect(try SmokeRun.plan(in: ["pli", "--smoke", "/tmp/c", "--settings"]).settings)
    }

    @Test func theQuitConfirmFlagsAskThroughTheRealLaunchAndChooseHowToEnd() throws {
        func plan(_ flags: String...) throws -> SmokeRun.Plan { try SmokeRun.plan(in: ["pli", "--smoke", "/tmp/c"] + flags) }
        #expect(try plan("--launch").quitConfirm == false)
        let asked = try plan("--launch", "--quit-confirm")
        #expect(asked.quitConfirm && asked.quitEnding == .secondCmdQ)
        #expect(try plan("--launch", "--quit-confirm", "--quit-with-return").quitEnding == .returnKey)
        #expect(try plan("--launch", "--quit-confirm", "--quit-as-logout").quitEnding == .logOut)
        #expect(throws: SmokeError.self, "the card needs the app's own window") { try plan("--quit-confirm") }
        #expect(throws: SmokeError.self) { try plan("--launch", "--quit-with-return") }
        #expect(throws: SmokeError.self) { try plan("--launch", "--quit-as-logout") }
        #expect(throws: SmokeError.self, "a run ends one way") {
            try plan("--launch", "--quit-confirm", "--quit-with-return", "--quit-as-logout")
        }
    }

    @Test func aRunThatEndsWithAQuitExpectsTheAppToAnswerIt() throws {
        let test = try TestRuntime()
        let run = try SmokeRun(folder: test.base.appending(path: "q").path, plan: SmokeRun.Plan(launch: true, quitConfirm: true))
        defer { try? FileManager.default.removeItem(at: run.scratch) }
        #expect(!run.quitExpected)
        run.quitExpected = true
        #expect(run.quitExpected)
    }

    @Test func theSqueezeFlagNarrowsTheWindowAndWidensItBeforeTheRest() throws {
        #expect(try SmokeRun.plan(in: ["pli", "--smoke", "/tmp/c"]).squeeze == false)
        let plan = try SmokeRun.plan(in: ["pli", "--smoke", "/tmp/c", "--squeeze", "--sessions", "5"])
        #expect(plan.squeeze && plan.sessions == 5)
        #expect(SmokeRun.narrowWindow.width < SmokeRun.window.width)
    }

    @Test func theNarrowWindowHoldsOneFrameAndTheFullWindowHoldsTen() throws {
        let metrics = try CellMetrics(pointSize: 13, scale: 2)
        let cell = CellPixels(width: metrics.width, height: metrics.height, scale: 2)
        #expect(CanvasGeometry(window: SmokeRun.narrowWindow, cell: cell, sessions: []).cap == 1)
        #expect(CanvasGeometry(window: SmokeRun.window, cell: cell, sessions: []).cap == 10)
    }

    @Test func theLaunchFlagRunsTheRealLaunchOnTheRunsOwnSessions() throws {
        #expect(try SmokeRun.plan(in: ["pli", "--smoke", "/tmp/c"]).launch == false)
        let plan = try SmokeRun.plan(in: ["pli", "--smoke", "/tmp/c", "--launch", "--sessions", "3"])
        #expect(plan.launch && plan.sessions == 3 && plan.rest == .seconds(5))
    }

    @Test func aLaunchRunIsTheAppAndAPlainSmokeRunIsNot() throws {
        let test = try TestRuntime()
        let plain = try SmokeRun(folder: test.base.appending(path: "a").path)
        defer { try? FileManager.default.removeItem(at: plain.scratch) }
        let launch = try SmokeRun(folder: test.base.appending(path: "b").path, plan: SmokeRun.Plan(launch: true))
        defer { try? FileManager.default.removeItem(at: launch.scratch) }
        let defaults = TestDefaults()
        #expect(AppController(environment: plain.environment, defaults: defaults.defaults, capturePath: nil, smoke: plain).isSmokeRun)
        #expect(!AppController(environment: launch.environment, defaults: defaults.defaults, capturePath: nil, smoke: launch).isSmokeRun)
    }

    @Test func onlyTheOwnersAppIsLiveSoNoRunOrCaptureCounts() throws {
        let test = try TestRuntime()
        let launch = try SmokeRun(folder: test.base.appending(path: "c").path, plan: SmokeRun.Plan(launch: true))
        defer { try? FileManager.default.removeItem(at: launch.scratch) }
        let defaults = TestDefaults()
        #expect(!AppController(environment: launch.environment, defaults: defaults.defaults, capturePath: nil, smoke: launch).isLive)
        let environment = SessionEnvironment(
            runtime: test.runtime, stateDirectory: test.support, helpersDirectory: test.support.appendingPathComponent("helpers"),
            helperSource: nil, build: "pli test", processEnvironment: ["PATH": "/usr/bin:/bin", "HOME": "/tmp"],
            home: "/tmp", locale: "en_US")
        #expect(!AppController(environment: environment, defaults: defaults.defaults, capturePath: "/tmp/pli-capture", system: StubSystemAppearance(.graphite)).isLive)
        #expect(AppController(environment: environment, defaults: defaults.defaults, capturePath: nil, system: StubSystemAppearance(.graphite)).isLive)
    }

    @Test func aLaunchPassesOnlyWhenTheMainWindowBecameKeyAndEnteredFullScreen() {
        let whole: Set<LaunchRun.Event> = [.splashShown, .handoff, .key, .fullScreen, .splashGone]
        #expect(LaunchRun.problem(afterSplash: whole) == nil)
        #expect(LaunchRun.problem(atEnd: whole) == nil)
        let notKey: Set<LaunchRun.Event> = [.splashShown, .handoff, .splashGone]
        #expect(LaunchRun.problem(afterSplash: notKey) == "the main window was not key when the splash ended")
        #expect(LaunchRun.problem(atEnd: notKey) == "the main window was not key when the splash ended")
        let notFull: Set<LaunchRun.Event> = [.splashShown, .handoff, .key, .splashGone]
        #expect(LaunchRun.problem(afterSplash: notFull) == nil, "full screen takes a moment more after the key")
        #expect(LaunchRun.problem(atEnd: notFull) == "the main window never entered full screen")
    }

    @Test func aQuitRunThatTheSystemKeepsOutOfFullScreenStillCountsAsLaunched() {
        let windowed: Set<LaunchRun.Event> = [.handoff, .key, .windowed]
        #expect(LaunchRun.problem(atEnd: windowed) == nil)
        #expect(LaunchRun.problem(atEnd: [.handoff, .windowed]) == "the main window was not key when the splash ended")
        #expect(LaunchRun.problem(atEnd: [.handoff, .key]) == "the main window never entered full screen")
    }

    @Test func aSmokeRunKeepsToFoldersOfItsOwn() throws {
        let test = try TestRuntime()
        let run = try SmokeRun(folder: test.base.appending(path: "captures").path)
        defer { try? FileManager.default.removeItem(at: run.scratch) }
        let environment = run.environment
        #expect(FileManager.default.fileExists(atPath: run.folder.path))
        #expect(try environment.runtime == RuntimeDirectory(temporaryDirectory: run.scratch.path))
        #expect(try environment.runtime.socketPath(for: SessionID()).utf8.count <= RuntimeDirectory.maxSocketPathBytes)
        #expect(environment.stateDirectory.path.hasPrefix(run.scratch.path))
        #expect(environment.helpersDirectory.path.hasPrefix(run.scratch.path))
        #expect(environment.home.hasPrefix(run.scratch.path))
        #expect(environment.processEnvironment["HOME"] == environment.home)
        #expect(environment.processEnvironment["SHELL"] == "/bin/sh")
        let profile = try String(contentsOfFile: environment.home + "/.profile", encoding: .utf8)
        #expect(profile.contains("PS1='$ '"))
        let session = LaunchPlan.environment(base: environment.processEnvironment, runtime: environment.runtime, locale: "en_US")
        #expect(RuntimeDirectory.default(environment: session) == environment.runtime)
    }

    @Test func theRoomsFlagWalksTheRoomsAndTheDisplayFlagPicksTheWindow() throws {
        func plan(_ flags: String...) throws -> SmokeRun.Plan { try SmokeRun.plan(in: ["pli", "--smoke", "/tmp/c"] + flags) }
        let plain = try plan()
        #expect(!plain.rooms && plain.display == .fourteen)
        let asked = try plan("--rooms", "--display", "odyssey")
        #expect(asked.rooms && asked.display == .odyssey)
        for bad in [["--display", "tv"], ["--display"]] {
            #expect(throws: SmokeError.self) { try plan(bad[0], bad.count > 1 ? bad[1] : "") }
        }
    }

    @Test func theWindowFollowsTheDisplayTheRunStandsFor() {
        #expect(SmokeRun.Display.fourteen.window == SmokeRun.window)
        #expect(SmokeRun.Display.odyssey.window == CGSize(width: 2560, height: 1440))
    }
}
