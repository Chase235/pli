import AppKit
import PliDesign
import PliProtocol
import PliState
@testable import PliUI
import Testing

private func subtree(_ layer: CALayer) -> [CALayer] {
    [layer] + (layer.sublayers ?? []).flatMap(subtree)
}

private func animationKeys(in layer: CALayer?) -> [String] {
    guard let layer else { return [] }
    return subtree(layer).flatMap { $0.animationKeys() ?? [] }
}

/// SPEC 5, 11 and 14: Cmd-S hides the sidebar and the canvas takes its width.
@MainActor @Suite struct SidebarHiddenTests {
    private let settle = Motion.relayout.settlingDuration
    private let full = CGSize(width: 1800, height: 1131)

    // MARK: The manager

    @Test func theManagerLoadsTheSavedChoiceAndSavesEachChange() throws {
        let harness = try Harness()
        try harness.store.save(AppState(sidebarHidden: true))
        harness.manager.start()
        #expect(harness.manager.sidebarHidden)
        harness.manager.setSidebarHidden(false)
        harness.manager.flushSave()
        #expect(try harness.store.load().state.sidebarHidden == false)
        harness.manager.setSidebarHidden(true)
        harness.manager.flushSave()
        #expect(try harness.store.load().state.sidebarHidden)
    }

    @Test func theSidebarShowsOnAFreshInstall() throws {
        let harness = try Harness()
        harness.manager.start()
        #expect(!harness.manager.sidebarHidden)
    }

    @Test func aChoiceThatChangesNothingSavesNothingAndTellsNoOne() async throws {
        let harness = try Harness()
        harness.manager.start()
        try? FileManager.default.removeItem(at: harness.test.support.appending(path: "state.json"))
        let before = harness.observer.canvasChanges
        harness.manager.setSidebarHidden(false)
        try await Task.sleep(for: .milliseconds(80))
        harness.manager.waitForSaves()
        #expect(harness.observer.canvasChanges == before)
        #expect(!FileManager.default.fileExists(atPath: harness.test.support.appending(path: "state.json").path))
    }

    @Test func aChangeTellsTheCanvasOnceSoItLaysOutAgain() throws {
        let harness = try Harness()
        harness.manager.start()
        let before = harness.observer.canvasChanges
        harness.manager.setSidebarHidden(true)
        #expect(harness.observer.canvasChanges == before + 1)
        harness.manager.setSidebarHidden(false)
        #expect(harness.observer.canvasChanges == before + 2)
    }

    @Test func theChoiceSurvivesARelaunch() throws {
        let first = try Harness()
        first.manager.start()
        first.manager.setSidebarHidden(true)
        first.manager.flushSave()
        first.manager.disconnect()
        let second = try Harness(test: first.test)
        second.manager.start()
        #expect(second.manager.sidebarHidden)
    }

    // MARK: The canvas

    @Test func hidingLaysTheFramesAcrossTheWholeContentRect() throws {
        let stage = try CanvasStage(leaves: 3)
        defer { stage.close() }
        let ids = stage.fakes.map(\.session)
        stage.manager.setSidebarHidden(true)
        let hidden = try stage.expected(ids, showsSidebar: false)
        #expect(stage.canvas.geometry == hidden)
        #expect(hidden.canvas == CGRect(x: 10, y: 10, width: 1780, height: 1111))
        for placement in hidden.placements {
            #expect(stage.frame(placement.session) == placement.layout.frame)
        }
        #expect(stage.frame(ids[0])?.minX == 10, "the first frame starts at the window's inset")
        #expect(stage.frame(ids[1])?.maxX == 1790)
    }

    @Test func showingAgainRestoresTheLayoutItHad() throws {
        let stage = try CanvasStage(leaves: 4)
        defer { stage.close() }
        let ids = stage.manager.canvas.onCanvas
        let before = ids.map { stage.frame($0) }
        let sidebar = stage.canvas.sidebar.frame
        stage.manager.setSidebarHidden(true)
        stage.manager.setSidebarHidden(false)
        #expect(ids.map { stage.frame($0) } == before)
        #expect(stage.canvas.sidebar.frame == sidebar)
        #expect(!stage.canvas.sidebar.isHidden)
    }

    @Test func aHiddenSidebarLeavesTheWindowAndItsViewDropsOut() throws {
        let stage = try CanvasStage(leaves: 2)
        defer { stage.close() }
        stage.manager.setSidebarHidden(true)
        let sidebar = stage.canvas.sidebar
        #expect(sidebar.isHidden, "a hidden view takes no pointer, no key and no accessibility")
        #expect(sidebar.frame.maxX < 0)
        #expect(sidebar.frame.width == (try stage.expected(stage.manager.canvas.onCanvas)).sidebar.width)
    }

    @Test func theCapFollowsTheWidthAndBumpedFramesComeBack() throws {
        let stage = try CanvasStage(leaves: 5, size: CanvasStage.onlyOne)
        defer { stage.close() }
        let ids = stage.fakes.map(\.session)
        #expect(stage.manager.canvas.onCanvas.count == 1, "the sidebar leaves room for one frame")
        stage.manager.setSidebarHidden(true)
        #expect(stage.manager.cap == 10)
        #expect(stage.manager.canvas.onCanvas.count == 5)
        #expect(Set(stage.canvas.leafViews.keys) == Set(ids))
        stage.manager.setSidebarHidden(false)
        #expect(stage.manager.cap == 1)
        #expect(stage.manager.canvas.onCanvas.count == 1)
        stage.manager.setSidebarHidden(true)
        #expect(stage.manager.canvas.onCanvas.count == 5, "the frames the sidebar bumped come back in order")
        #expect(stage.manager.canvas.onCanvas.first == ids[0])
    }

    @Test func theSavedCanvasKeepsEveryFrameThroughAHideAndAShow() throws {
        let stage = try CanvasStage(leaves: 5, size: CanvasStage.onlyOne)
        defer { stage.close() }
        let ids = stage.fakes.map(\.session)
        stage.manager.setSidebarHidden(true)
        stage.manager.setSidebarHidden(false)
        stage.manager.flushSave()
        let saved = try stage.harness.store.load().state
        #expect(saved.canvas == ids)
        #expect(saved.parked.isEmpty)
        #expect(!saved.sidebarHidden)
    }

    @Test func settingsTextLineCountsTheFramesThatShowTheirTextWithoutTheSidebar() throws {
        let stage = try CanvasStage(leaves: 1, size: CGSize(width: 900, height: 900))
        defer { stage.close() }
        let shown = stage.canvas.framesShowingText
        stage.manager.setSidebarHidden(true)
        #expect(stage.canvas.framesShowingText >= shown)
    }

    // MARK: The slide

    @Test func theCardSlidesOutOnTheRelayoutSpringAndHidesOnceItSettles() throws {
        let clock = ManualClock()
        let stage = try CanvasStage(leaves: 3, reducesMotion: false, clock: clock)
        defer { stage.close() }
        let sidebar = stage.canvas.sidebar
        let rest = sidebar.frame
        stage.manager.setSidebarHidden(true)
        #expect(stage.canvas.isMoving)
        #expect(clock.pending == 1, "one one-shot wake ends the slide and the frames' move together")
        #expect(!sidebar.isHidden, "the card is on screen while it leaves")
        #expect(sidebar.frame.minX == rest.minX - rest.maxX - Metrics.Sidebar.slideClearance, "the model is final at once")
        #expect(animationKeys(in: sidebar.layer).contains { $0.hasPrefix("pli.position.x.") }, "the card rides an additive spring")
        clock.advance(by: settle - 0.001)
        #expect(stage.canvas.isMoving && !sidebar.isHidden)
        clock.advance(by: 0.002)
        #expect(!stage.canvas.isMoving)
        #expect(sidebar.isHidden, "once settled the card leaves the tree of views that draw")
        #expect(clock.pending == 0, "nothing waits once the slide ends")
    }

    @Test func theFramesMoveOnTheSameSpringAsTheCard() throws {
        let clock = ManualClock()
        let stage = try CanvasStage(leaves: 3, reducesMotion: false, clock: clock)
        defer { stage.close() }
        let ids = stage.fakes.map(\.session)
        stage.manager.setSidebarHidden(true)
        for id in ids {
            let keys = animationKeys(in: stage.canvas.leafViews[id]?.layer)
            #expect(keys.contains { $0.hasPrefix("pli.position.") }, "each frame rides the relayout spring")
        }
        clock.advance(by: settle + 0.001)
        #expect(!stage.canvas.isMoving)
        let expected = try stage.expected(ids, showsSidebar: false)
        for placement in expected.placements {
            #expect(stage.frame(placement.session) == placement.layout.frame)
        }
    }

    @Test func showingSlidesTheCardBackInFromTheLeft() throws {
        let clock = ManualClock()
        let stage = try CanvasStage(leaves: 3, reducesMotion: false, clock: clock)
        defer { stage.close() }
        let sidebar = stage.canvas.sidebar
        let rest = sidebar.frame
        stage.manager.setSidebarHidden(true)
        clock.advance(by: settle + 0.001)
        #expect(sidebar.isHidden)
        stage.manager.setSidebarHidden(false)
        #expect(!sidebar.isHidden, "the card is on screen from the first moment of its return")
        #expect(sidebar.frame == rest)
        #expect(stage.canvas.isMoving)
        #expect(animationKeys(in: sidebar.layer).contains { $0.hasPrefix("pli.position.x.") })
        clock.advance(by: settle + 0.001)
        #expect(!stage.canvas.isMoving && !sidebar.isHidden)
        #expect(clock.pending == 0)
    }

    @Test func nothingAnimatesOrWaitsOnceTheSlideHasSettled() throws {
        let clock = ManualClock()
        let stage = try CanvasStage(leaves: 3, reducesMotion: false, clock: clock)
        defer { stage.close() }
        stage.manager.setSidebarHidden(true)
        clock.advance(by: settle + 0.001)
        CATransaction.flush()
        #expect(!stage.canvas.isMoving)
        #expect(clock.pending == 0, "no timer is left to wake the app")
        #expect(stage.canvas.sidebar.isHidden)
        stage.canvas.relayout()
        #expect(clock.pending == 0 && !stage.canvas.isMoving, "a layout that changes nothing starts nothing")
    }

    @Test func reduceMotionCutsTheSlideBothWays() throws {
        let clock = ManualClock()
        let stage = try CanvasStage(leaves: 3, reducesMotion: true, clock: clock)
        defer { stage.close() }
        let sidebar = stage.canvas.sidebar
        stage.manager.setSidebarHidden(true)
        #expect(!stage.canvas.isMoving)
        #expect(clock.pending == 0)
        #expect(sidebar.isHidden)
        #expect(animationKeys(in: stage.canvas.layer).filter { $0.hasPrefix("pli.") }.isEmpty)
        stage.manager.setSidebarHidden(false)
        #expect(!stage.canvas.isMoving)
        #expect(clock.pending == 0)
        #expect(!sidebar.isHidden)
        #expect(animationKeys(in: stage.canvas.layer).filter { $0.hasPrefix("pli.") }.isEmpty)
    }

    @Test func aLaunchWithTheSidebarHiddenLandsAtOnceWithTheCardAway() throws {
        let clock = ManualClock()
        let stage = try CanvasStage(leaves: 2, reducesMotion: false, clock: clock, sidebarHidden: true, launchHeld: true)
        defer { stage.close() }
        #expect(stage.manager.sidebarHidden)
        #expect(stage.canvas.sidebar.isHidden)
        #expect(!stage.canvas.isMoving)
        #expect(clock.pending == 0)
        #expect(stage.canvas.geometry?.showsSidebar == false)
    }

    @Test func hidingTheSidebarWhileTheListHoldsKeysGivesKeysToTheActiveFrame() throws {
        let stage = try CanvasStage(leaves: 2)
        defer { stage.close() }
        stage.canvas.sidebar.connect(host: stage.manager, lifts: stage.canvas, commands: nil)
        stage.canvas.sidebar.focusList()
        #expect(stage.window.firstResponder === stage.canvas.sidebar.list)
        stage.manager.setSidebarHidden(true)
        let active = try #require(stage.manager.canvas.active)
        #expect(stage.window.firstResponder === stage.canvas.leafViews[active])
        #expect(stage.canvas.sidebar.controller?.hasKeyboardFocus == false)
    }

    @Test func theListTakesNoKeysWhileTheSidebarIsHidden() throws {
        let stage = try CanvasStage(leaves: 2)
        defer { stage.close() }
        stage.canvas.sidebar.connect(host: stage.manager, lifts: stage.canvas, commands: nil)
        let active = try #require(stage.manager.canvas.active)
        stage.manager.setSidebarHidden(true)
        stage.canvas.sidebar.focusList()
        #expect(stage.window.firstResponder === stage.canvas.leafViews[active], "the active frame keeps the keys")
        #expect(stage.canvas.sidebar.controller?.hasKeyboardFocus == false)
        stage.manager.setSidebarHidden(false)
        stage.canvas.sidebar.focusList()
        #expect(stage.window.firstResponder === stage.canvas.sidebar.list, "shown again, the list takes keys as before")
    }

    @Test func theSidebarsCommandsStandDownWhileItIsHiddenAndReturnWhenItShows() throws {
        let stage = try CanvasStage(leaves: 2)
        defer { stage.close() }
        let registry = CommandRegistry()
        stage.canvas.sidebar.connect(host: stage.manager, lifts: stage.canvas, commands: registry)
        let owned: [CommandID] = [
            .focusSidebar, .newFolder, .moveToFolder, .renameFolder, .renameFrame, .ungroupFolder, .pinWorktree,
        ]
        let active = try #require(stage.manager.canvas.active)
        #expect(registry.isEnabled(.focusSidebar) && registry.isEnabled(.switchSidebarView))
        stage.manager.setSidebarHidden(true)
        for id in owned { #expect(!registry.isEnabled(id), "\(id.rawValue) acts on a list nobody can see") }
        #expect(registry.isEnabled(.switchSidebarView), "the room changes the canvas too, so the switch stays")
        #expect(!registry.perform(.focusSidebar))
        #expect(stage.window.firstResponder === stage.canvas.leafViews[active])
        stage.manager.setSidebarHidden(false)
        #expect(registry.isEnabled(.focusSidebar) && registry.isEnabled(.switchSidebarView) && registry.isEnabled(.newFolder))
        #expect(registry.perform(.focusSidebar))
        #expect(stage.window.firstResponder === stage.canvas.sidebar.list)
    }

    @Test func hidingTheSidebarClearsTheHoverAndLeavesNoFrameLifted() throws {
        let stage = try CanvasStage(leaves: 3)
        defer { stage.close() }
        stage.canvas.sidebar.connect(host: stage.manager, lifts: stage.canvas, commands: nil)
        let controller = try #require(stage.canvas.sidebar.controller)
        let ids = stage.fakes.map(\.session)
        let folder = FolderID()
        stage.manager.changeFolders(.create(folder, name: "Work", holding: [ids[1]]))
        controller.pointerEntered(.folder(folder))
        #expect(controller.hoveredRow == .folder(folder))
        stage.manager.setSidebarHidden(true)
        #expect(controller.hoveredRow == nil && controller.hovered == nil)
        #expect(stage.canvas.liftedSessions.isEmpty)
        controller.pointerEntered(.frame(ids[2]))
        stage.manager.setSidebarHidden(false)
        #expect(controller.hoveredRow == .frame(ids[2]), "showing again does not touch a hover that came after the hide")
    }
}
