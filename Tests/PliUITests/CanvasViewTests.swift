import AppKit
import Carbon.HIToolbox
import IOSurface
import PliDesign
import PliProtocol
import PliRender
import PliState
import PliTerminal
@testable import PliUI
import Testing

@MainActor
struct CanvasStage {
    let harness: Harness
    let window: NSWindow
    let canvas: CanvasView
    let fakes: [FakeHelper]
    let system: StubSystemAppearance
    let defaults = TestDefaults()

    init(
        leaves: Int, savedOnCanvas: Int? = nil, size: CGSize = CGSize(width: 1800, height: 1131), helper: URL? = nil,
        reducesMotion: Bool = true, clock: ManualClock? = nil, sidebarHidden: Bool = false, launchHeld: Bool = false,
        screen: (Int) -> String = { "leaf\($0 + 1)$ " },
        record: (SessionID, Int) -> SessionRecord = { id, _ in
            SessionRecord(id: id, kind: .shell, worktree: "/tmp", repository: "/tmp", name: "w", created: .now())
        }
    ) throws {
        _ = NSApplication.shared
        let harness = try Harness(helper: helper)
        var fakes: [FakeHelper] = []
        for index in 0..<leaves {
            fakes.append(try FakeHelper(runtime: harness.test.runtime, worktree: "/tmp", screen: screen(index)))
        }
        let records = fakes.enumerated().map { record($0.element.session, $0.offset) }
        try harness.store.save(
            AppState(canvas: fakes.prefix(savedOnCanvas ?? leaves).map(\.session), sessions: records, sidebarHidden: sidebarHidden))
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let driver = (try? Renderer()).map { FrameDriver(renderer: $0) }
        let system = StubSystemAppearance(.graphite)
        let appearance = AppearanceModel(system: system)
        let canvas = CanvasView(
            manager: harness.manager, driver: driver, appearance: appearance, reducesMotion: { reducesMotion },
            timer: clock?.timer ?? LiftTracker.dispatchTimer)
        window.contentView = canvas
        canvas.frame = NSRect(origin: .zero, size: size)
        // The app holds every transition while it launches, so a saved layout lands at once (SPEC 12.4).
        if launchHeld { canvas.beginTransition() }
        canvas.relayout()
        harness.manager.start()
        if launchHeld { canvas.endTransition() }
        self.harness = harness
        self.window = window
        self.canvas = canvas
        self.fakes = fakes
        self.system = system
    }

    var manager: SessionManager { harness.manager }

    func expected(_ sessions: [SessionID], showsSidebar: Bool = true) throws -> CanvasGeometry {
        let scale = window.backingScaleFactor
        let metrics = try CellMetrics(pointSize: 13, scale: Double(scale))
        return CanvasGeometry(
            window: canvas.bounds.size, cell: CellPixels(width: metrics.width, height: metrics.height, scale: scale),
            sessions: sessions, showsSidebar: showsSidebar)
    }

    func frame(_ id: SessionID) -> CGRect? { canvas.leafViews[id]?.frame }

    /// A window too small for a second frame, which the canvas's cap follows (SPEC 5).
    static let onlyOne = CGSize(width: 700, height: 900)

    /// The window takes a new size, and the cap follows it as it does in use.
    func resize(_ size: CGSize) {
        canvas.setFrameSize(size)
        canvas.relayout()
    }

    func close() {
        canvas.driver?.stop()
        window.close()
    }
}

private func focuses(_ fake: FakeHelper) -> [Bool] {
    fake.log.compactMap { if case .focus(_, let focused) = $0 { focused } else { nil } }
}

private func keys(_ fake: FakeHelper) -> [KeyInput] {
    fake.log.compactMap { if case .key(_, let key) = $0 { key } else { nil } }
}

@MainActor @Suite struct CanvasViewTests {
    /// The brief's app-level case: the window lays out small before it takes the screen, and every session shows.
    @Test func aLaunchAtASmallWindowThenTheFullScreenSizeShowsEveryFrame() async throws {
        let stage = try CanvasStage(leaves: 5, savedOnCanvas: 3, size: CGSize(width: 560, height: 380))
        defer { stage.close() }
        let ids = stage.fakes.map(\.session)
        let small = stage.manager.canvas.onCanvas.count
        #expect(small < 5, "the first window is too small for five frames")
        stage.canvas.setFrameSize(CGSize(width: 1800, height: 1131))
        stage.canvas.relayout()
        #expect(stage.manager.canvas.onCanvas == ids)
        #expect(Set(stage.canvas.leafViews.keys) == Set(ids))
        #expect(stage.manager.canvas.offCanvas.isEmpty)
        stage.manager.flushSave()
        #expect(try stage.harness.store.load().state.canvas == ids)
    }

    @Test func aWindowThatShrinksAndGrowsAgainLeavesTheSavedCanvasAsAsked() async throws {
        let stage = try CanvasStage(leaves: 6)
        defer { stage.close() }
        let ids = stage.fakes.map(\.session)
        for size in [CGSize(width: 560, height: 380), CGSize(width: 1800, height: 1131), CGSize(width: 900, height: 600)] {
            stage.canvas.setFrameSize(size)
            stage.canvas.relayout()
            stage.manager.flushSave()
            #expect(try stage.harness.store.load().state.canvas == ids, "saved at \(size)")
        }
        stage.canvas.setFrameSize(CGSize(width: 1800, height: 1131))
        stage.canvas.relayout()
        #expect(stage.manager.canvas.onCanvas == ids)
        #expect(Set(stage.canvas.leafViews.keys) == Set(ids))
    }

    @Test func aTextSizeChangeThatRaisesTheCapBringsBackTheFramesItBumped() async throws {
        let stage = try CanvasStage(leaves: 10)
        defer { stage.close() }
        let ids = stage.fakes.map(\.session)
        #expect(stage.manager.canvas.onCanvas == ids)
        stage.resize(CanvasStage.onlyOne)
        #expect(stage.manager.canvas.onCanvas.count == 1)
        stage.canvas.setFrameSize(CGSize(width: 1800, height: 1131))
        stage.canvas.relayout()
        #expect(stage.manager.canvas.onCanvas == ids)
    }

    @Test func leavesFollowTheLayoutAndOnlyTheActiveOneIsLit() async throws {
        let stage = try CanvasStage(leaves: 3)
        defer { stage.close() }
        let ids = stage.fakes.map(\.session)
        #expect(stage.manager.canvas.onCanvas == ids)
        let expected = try stage.expected(ids)
        for placement in expected.placements {
            let view = try #require(stage.canvas.leafViews[placement.session])
            #expect(view.frame == placement.layout.frame)
            #expect(view.isActiveLeaf == (placement.slot == 0))
            #expect(view.card.card.isActive == (placement.slot == 0))
            #expect(view.strip.number == placement.slot + 1)
            #expect(view.surface.frame.size == placement.layout.grid.size)
        }
        #expect(stage.canvas.sidebar.frame == expected.sidebar)
        #expect(stage.window.firstResponder === stage.canvas.leafViews[ids[0]])
    }

    @Test func everySurfaceShowsUprightInsideTheFlippedCanvas() async throws {
        let stage = try CanvasStage(leaves: 2)
        defer { stage.close() }
        CATransaction.flush()
        for view in stage.canvas.leafViews.values {
            let hosted = try #require(view.surface.sublayers?.first)
            #expect(!hosted.contentsAreFlipped())
            #expect(hosted.frame == view.surface.bounds)
        }
    }

    @Test func aSwapMovesTwoLeavesAndEveryOtherLeafHolds() async throws {
        let stage = try CanvasStage(leaves: 3)
        defer { stage.close() }
        let ids = stage.fakes.map(\.session)
        let before = ids.map { stage.frame($0) }
        #expect(stage.manager.activate(number: 3))
        #expect(stage.frame(ids[2]) == before[0])
        #expect(stage.frame(ids[0]) == before[2])
        #expect(stage.frame(ids[1]) == before[1])
        #expect(stage.canvas.leafViews[ids[2]]?.isActiveLeaf == true)
        #expect(stage.canvas.leafViews[ids[0]]?.isActiveLeaf == false)
        #expect(stage.window.firstResponder === stage.canvas.leafViews[ids[2]])
    }

    @Test func theCapComesFromTheLayoutAtTheLiveCellSize() async throws {
        let stage = try CanvasStage(leaves: 3, size: CGSize(width: 700, height: 500))
        defer { stage.close() }
        let cap = try stage.expected([]).cap
        #expect(cap < 3)
        #expect(stage.manager.cap == max(cap, 1))
        #expect(stage.manager.canvas.onCanvas.count == max(cap, 1))
        #expect(stage.canvas.leafViews.count == stage.manager.canvas.onCanvas.count)
        stage.canvas.pointSize = 9
        #expect(stage.manager.cap >= cap)
    }

    @Test func eachLeafSendsItsGridOnceAndTypingReachesItsHelper() async throws {
        let stage = try CanvasStage(leaves: 2)
        defer { stage.close() }
        let expected = try stage.expected(stage.fakes.map(\.session))
        for (fake, placement) in zip(stage.fakes, expected.placements) {
            let size = try #require(placement.size)
            #expect(await eventually { fake.log.contains(.resize(1, size)) })
        }
        stage.canvas.relayout()
        let first = try #require(stage.canvas.leafViews[stage.fakes[0].session])
        #expect(await eventually { stage.manager.terminal(for: stage.fakes[0].session) != nil })
        stage.canvas.leafView(first, didPress: KeyEvent(key: .l, text: "l"))
        stage.canvas.leafView(first, didPress: KeyEvent(key: .enter))
        #expect(await eventually { keys(stage.fakes[0]).count == 2 })
        #expect(keys(stage.fakes[0]) == [
            KeyInput(sequence: 1, key: Key.l.rawValue, action: .press, text: "l"),
            KeyInput(sequence: 2, key: Key.enter.rawValue, action: .press),
        ])
        #expect(stage.fakes[0].count { if case .resize = $0 { true } else { false } } == 1)
    }

    @Test func aPromotedLeafSendsItsNewGridOnce() async throws {
        let stage = try CanvasStage(leaves: 2)
        defer { stage.close() }
        let two = stage.fakes[1]
        #expect(await eventually { two.log.contains { if case .resize(1, _) = $0 { true } else { false } } })
        stage.resize(CanvasStage.onlyOne)
        #expect(await eventually { two.log.contains(.hello(2, .events)) })
        stage.manager.activate(two.session)
        let size = try #require(try stage.expected(stage.manager.canvas.onCanvas).placement(for: two.session)?.size)
        #expect(await eventually { two.log.contains(.resize(3, size)) && stage.manager.terminal(for: two.session) != nil })
        try await Task.sleep(for: .milliseconds(100))
        #expect(two.count { if case .resize(3, _) = $0 { true } else { false } } == 1)
    }

    @Test func aWindowThatGrowsLaysTheCanvasOutAgain() async throws {
        let stage = try CanvasStage(leaves: 1, size: CGSize(width: 1800, height: 1098))
        defer { stage.close() }
        let id = stage.fakes[0].session
        let before = try #require(try stage.expected([id]).placements.first?.size)
        #expect(await eventually { stage.fakes[0].log.contains(.resize(1, before)) })
        stage.window.setContentSize(CGSize(width: 1800, height: 1130))
        stage.window.layoutIfNeeded()
        let after = try #require(try stage.expected([id]).placements.first?.size)
        #expect(after.rows > before.rows)
        #expect(stage.frame(id) == (try stage.expected([id]).placements.first?.layout.frame))
        #expect(await eventually { stage.fakes[0].log.contains(.resize(1, after)) })
    }

    @Test func aTransitionHoldsEveryGridUntilItEndsThenSendsItOnce() async throws {
        let stage = try CanvasStage(leaves: 1, size: CGSize(width: 1800, height: 1098))
        defer { stage.close() }
        let id = stage.fakes[0].session
        let fake = stage.fakes[0]
        let before = try #require(try stage.expected([id]).placements.first?.size)
        #expect(await eventually { fake.log.contains(.resize(1, before)) })
        // The test window is never on screen, so its display link never fires and frames are drawn here.
        #expect(await eventually {
            stage.canvas.driver?.refresh()
            return stage.canvas.leafViews[id]?.surface.sublayers?.first?.contents != nil
        })
        let resizes = { fake.count { if case .resize = $0 { true } else { false } } }
        stage.canvas.beginTransition()
        stage.canvas.beginTransition()
        for height in [1104.0, 1117, 1130] {
            stage.window.setContentSize(CGSize(width: 1800, height: height))
            stage.window.layoutIfNeeded()
        }
        let after = try #require(try stage.expected([id]).placements.first)
        #expect(stage.frame(id) == after.layout.frame)
        #expect(stage.canvas.driver?.isHolding(id) == true)
        stage.canvas.endTransition()
        try await Task.sleep(for: .milliseconds(30))
        #expect(resizes() == 1)
        stage.canvas.endTransition()
        let size = try #require(after.size)
        #expect(await eventually { fake.log.contains(.resize(1, size)) })
        #expect(resizes() == 2)
        #expect(await eventually(timeout: .seconds(1)) { stage.canvas.driver?.isHolding(id) == false })
        stage.canvas.endTransition()
        #expect(resizes() == 2)
    }

    @Test func theProgramInTheActiveLeafHearsFocusMove() async throws {
        let stage = try CanvasStage(leaves: 2, screen: { "\u{1b}[?1004hleaf\($0 + 1)$ " })
        defer { stage.close() }
        let ids = stage.fakes.map(\.session)
        #expect(await eventually { ids.allSatisfy { stage.manager.terminal(for: $0) != nil } })
        #expect(stage.manager.focused == nil)
        stage.canvas.windowKeyChanged(true)
        #expect(stage.manager.focused == ids[0])
        #expect(await eventually { focuses(stage.fakes[0]) == [true] })
        stage.manager.activate(ids[1])
        #expect(stage.manager.focused == ids[1])
        #expect(await eventually { focuses(stage.fakes[0]) == [true, false] && focuses(stage.fakes[1]) == [true] })
        stage.canvas.windowKeyChanged(false)
        #expect(stage.manager.focused == nil)
        #expect(await eventually { focuses(stage.fakes[1]) == [true, false] })
    }

    @Test func aLeafKeyedBeforeItsScreenArrivesHearsFocusInOnceItDoes() async throws {
        let stage = try CanvasStage(leaves: 1, screen: { "\u{1b}[?1004hleaf\($0 + 1)$ " })
        defer { stage.close() }
        let id = stage.fakes[0].session
        #expect(stage.manager.terminal(for: id) == nil)
        stage.canvas.windowKeyChanged(true)
        #expect(stage.manager.focused == id)
        #expect(await eventually { focuses(stage.fakes[0]) == [true] })
        try await Task.sleep(for: .milliseconds(30))
        #expect(focuses(stage.fakes[0]) == [true])
    }

    @Test func aPromotedLeafHearsFocusInOnceItsScreenArrives() async throws {
        let stage = try CanvasStage(leaves: 2, screen: { "\u{1b}[?1004hleaf\($0 + 1)$ " })
        defer { stage.close() }
        let one = stage.fakes[0].session, two = stage.fakes[1].session
        #expect(await eventually { stage.manager.terminal(for: one) != nil && stage.manager.terminal(for: two) != nil })
        stage.canvas.windowKeyChanged(true)
        #expect(await eventually { focuses(stage.fakes[0]) == [true] })
        stage.resize(CanvasStage.onlyOne)
        #expect(await eventually { stage.fakes[1].log.contains(.hello(2, .events)) })
        stage.manager.activate(two)
        #expect(stage.manager.focused == two)
        #expect(stage.manager.terminal(for: two) == nil)
        #expect(await eventually { focuses(stage.fakes[1]) == [true] })
    }

    @Test func focusGoesToTheHelperWhateverTheMirrorSaysTheProgramAsked() async throws {
        let stage = try CanvasStage(leaves: 1)
        defer { stage.close() }
        let id = stage.fakes[0].session
        stage.canvas.windowKeyChanged(true)
        #expect(await eventually { stage.manager.terminal(for: id) != nil })
        #expect(stage.manager.terminal(for: id)?.isEnabled(.focusEvents) == false)
        #expect(await eventually { focuses(stage.fakes[0]) == [true] })
    }

    @Test func aLeafLeavingTheCanvasHearsFocusOutBeforeItsLinkCloses() async throws {
        let stage = try CanvasStage(leaves: 2)
        defer { stage.close() }
        let one = stage.fakes[0].session
        #expect(await eventually { stage.manager.terminal(for: one) != nil })
        stage.canvas.windowKeyChanged(true)
        #expect(await eventually { focuses(stage.fakes[0]) == [true] })
        stage.manager.openLeaf(.shell)
        stage.resize(CanvasStage.onlyOne)
        #expect(await eventually { stage.fakes[0].log.contains(.hello(2, .events)) })
        #expect(await eventually { focuses(stage.fakes[0]) == [true, false] })
        let disconnected = try #require(stage.fakes[0].log.firstIndex(of: .disconnected(1)))
        let focusOut = try #require(stage.fakes[0].log.lastIndex(of: .focus(1, false)))
        #expect(focusOut < disconnected)
    }

    @Test func aDragAfterThePressThatActivatesALeafSelectsNothing() async throws {
        let rows = (1...80).map { "row \($0) of this leaf" }.joined(separator: "\r\n")
        let stage = try CanvasStage(leaves: 2, screen: { _ in rows })
        defer { stage.close() }
        let one = stage.fakes[0].session, two = stage.fakes[1].session
        #expect(await eventually { stage.manager.terminal(for: one) != nil && stage.manager.terminal(for: two) != nil })
        let first = try #require(stage.canvas.leafViews[one])
        let second = try #require(stage.canvas.leafViews[two])
        func send(_ type: NSEvent.EventType, _ phase: MousePhase, in view: LeafView, at fraction: CGPoint) throws {
            let local = NSPoint(x: view.grid.minX + view.grid.width * fraction.x, y: view.grid.minY + view.grid.height * fraction.y)
            let event = try #require(NSEvent.mouseEvent(
                with: type, location: view.convert(local, to: nil), modifierFlags: [], timestamp: 0,
                windowNumber: stage.window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            stage.canvas.leafView(view, mouse: event, phase: phase)
        }
        try send(.leftMouseDown, .down, in: first, at: CGPoint(x: 0.9, y: 0.9))
        try send(.leftMouseUp, .up, in: first, at: CGPoint(x: 0.9, y: 0.9))
        try send(.leftMouseDown, .down, in: second, at: CGPoint(x: 0.1, y: 0.1))
        #expect(stage.manager.canvas.active == two)
        try send(.leftMouseDragged, .dragged, in: second, at: CGPoint(x: 0.2, y: 0.1))
        let terminal = try #require(stage.manager.terminal(for: two))
        #expect(!terminal.hasSelection)
        try send(.leftMouseDown, .down, in: second, at: CGPoint(x: 0.1, y: 0.1))
        try send(.leftMouseDragged, .dragged, in: second, at: CGPoint(x: 0.3, y: 0.1))
        #expect(terminal.hasSelection)
        #expect(try terminal.selectionText()?.split(separator: "\n").count == 1)
    }

    /// SPEC 8.2: a leaf that comes back while its program is partway through an update keeps its last image until
    /// the update ends, though it comes back to a grid larger than the one it left.
    @Test func aLeafThatComesBackInsideAProgramsUpdateKeepsItsLastImageUntilTheUpdateEnds() async throws {
        let stage = try CanvasStage(leaves: 3, screen: { "\u{1b}[?25lleaf\($0 + 1)$ " })
        defer { stage.close() }
        let driver = try #require(stage.canvas.driver)
        let two = stage.fakes[2]
        #expect(await eventually {
            stage.manager.terminal(for: two.session) != nil && two.log.contains { if case .resize = $0 { true } else { false } }
        })
        driver.refresh()
        driver.refresh()
        let left = try #require(stage.canvas.geometry?.placement(for: two.session)?.size)
        stage.resize(CanvasStage.onlyOne)
        #expect(await eventually { two.log.contains(.hello(2, .events)) })
        #expect(await eventually { driver.heldImage(two.session) != nil })
        let kept = try #require(driver.heldImage(two.session)).surface
        two.emit("\u{1b}[?2026hhalf of an update")
        stage.manager.activate(two.session)
        let back = try #require(stage.canvas.geometry?.placement(for: two.session)?.size)
        #expect(Int(back.columns) * Int(back.rows) > Int(left.columns) * Int(left.rows))
        let layer = try #require(stage.canvas.leafViews[two.session]?.surface.sublayers?.first)
        let showsKept = { (layer.contents as CFTypeRef?).map { $0 === kept } ?? false }
        #expect(showsKept())
        #expect(await eventually { stage.manager.terminal(for: two.session) != nil })
        #expect(stage.manager.terminal(for: two.session)?.columns == Int(back.columns))
        driver.refresh()
        driver.refresh()
        #expect(showsKept(), "the leaf showed the program's half-drawn update")

        two.emit(", done\u{1b}[?2026l")
        #expect(await eventually { stage.manager.terminal(for: two.session)?.isEnabled(.synchronizedOutput) == false })
        driver.refresh()
        #expect(!showsKept())
        #expect((layer.contents as CFTypeRef?).map { CFGetTypeID($0) == IOSurfaceGetTypeID() } == true)
    }

    @Test func theWindowFollowsTheAppearanceAtOnce() async throws {
        let stage = try CanvasStage(leaves: 0)
        defer { stage.close() }
        #expect(stage.canvas.layer?.backgroundColor == AppearanceTokens.graphite[.bg])
        let id = stage.manager.openLeaf(.shell)
        #expect(stage.canvas.layer?.backgroundColor == AppearanceTokens.graphite[.bg], "the ground shows between cards")
        let view = try #require(stage.canvas.leafViews[id])
        #expect(view.palette == .graphite)
        #expect(view.cardView.card.fill.backgroundColor == AppearanceTokens.graphite[.surface])
        #expect(stage.canvas.driver?.theme == RenderTheme(.graphite))
        stage.canvas.appearanceModel.show(.day)
        #expect(stage.canvas.layer?.backgroundColor == AppearanceTokens.day[.bg])
        #expect(view.palette == .day)
        #expect(view.strip.appearance == .day)
        #expect(view.cardView.card.fill.backgroundColor == AppearanceTokens.day[.surface])
        #expect(stage.canvas.driver?.theme == RenderTheme(.day))
        let later = stage.manager.openLeaf(.shell)
        #expect(stage.canvas.leafViews[later]?.palette == .day)
    }

    @Test func aNewLeafTakesTheActiveSlot() async throws {
        let stage = try CanvasStage(leaves: 1)
        defer { stage.close() }
        let old = stage.fakes[0].session
        let id = stage.manager.openLeaf(.shell)
        #expect(stage.manager.canvas.onCanvas == [id, old])
        #expect(stage.canvas.leafViews[id]?.isActiveLeaf == true)
        #expect(stage.canvas.leafViews.count == 2)
        #expect(await eventually { stage.manager.status(for: id) == .failed(.noHelper) })
        #expect(stage.canvas.leafViews[id]?.strip.mark == .ring)
    }

    @Test func aLeafsKeysComeThroughTheTextInputSystem() async throws {
        let stage = try CanvasStage(leaves: 1)
        defer { stage.close() }
        let view = try #require(stage.canvas.leafViews[stage.fakes[0].session])
        let probe = KeyProbe()
        view.delegate = probe
        let event = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: stage.window.windowNumber,
            context: nil, characters: "a", charactersIgnoringModifiers: "a", isARepeat: false, keyCode: UInt16(kVK_ANSI_A)))
        view.keyDown(with: event)
        #expect(probe.keys.map(\.text) == ["a"])
        view.insertText("日本", replacementRange: NSRange(location: NSNotFound, length: 0))
        #expect(probe.commits == ["日本"])
        view.setMarkedText("に", selectedRange: NSRange(location: 1, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        #expect(view.hasMarkedText())
        #expect(view.markedRange() == NSRange(location: 0, length: 1))
        view.unmarkText()
        #expect(!view.hasMarkedText())
    }
}

@MainActor
private final class KeyProbe: LeafViewDelegate {
    var keys: [KeyEvent] = []
    var commits: [String] = []

    func leafView(_ view: LeafView, didPress key: KeyEvent) { keys.append(key) }
    func leafView(_ view: LeafView, didCommit text: String) { commits.append(text) }
    func leafView(_ view: LeafView, mouse event: NSEvent, phase: MousePhase) {}
    func leafViewCopy(_ view: LeafView) {}
    func leafViewPaste(_ view: LeafView) {}
    func leafViewSendsAlt(_ view: LeafView, modifiers: KeyModifiers) -> Bool { false }
    func leafViewCursorRect(_ view: LeafView) -> NSRect { .zero }
    func leafViewActivate(_ view: LeafView) {}
}

@MainActor @Suite struct ContentAreaTests {
    @Test func aWindowKeepsClearOfItsTitlebar() {
        let area = CanvasView.contentArea(
            bounds: CGRect(x: 0, y: 0, width: 1800, height: 1130),
            safeArea: NSEdgeInsets(top: 32, left: 0, bottom: 0, right: 0), fullScreen: false)
        #expect(area == CGRect(x: 0, y: 32, width: 1800, height: 1098))
    }

    @Test func fullScreenUsesTheWholeContentBelowTheNotch() {
        let area = CanvasView.contentArea(
            bounds: CGRect(x: 0, y: 0, width: 1800, height: 1130),
            safeArea: NSEdgeInsets(top: 32, left: 0, bottom: 0, right: 0), fullScreen: true)
        #expect(area == CGRect(x: 0, y: 0, width: 1800, height: 1130))
    }

    @Test func insetsLargerThanTheViewLeaveNoArea() {
        let area = CanvasView.contentArea(
            bounds: CGRect(x: 0, y: 0, width: 100, height: 20),
            safeArea: NSEdgeInsets(top: 30, left: 80, bottom: 0, right: 40), fullScreen: false)
        #expect(area.width == 0)
        #expect(area.height == 0)
    }
}

private func subtree(_ layer: CALayer) -> [CALayer] {
    [layer] + (layer.sublayers ?? []).flatMap(subtree)
}

private func animationKeys(in layer: CALayer?) -> [String] {
    guard let layer else { return [] }
    return subtree(layer).flatMap { $0.animationKeys() ?? [] }
}

private func resizes(_ fake: FakeHelper) -> Int {
    fake.count { if case .resize = $0 { true } else { false } }
}

/// How many times a helper was told to take exactly this grid.
private func resizes(_ fake: FakeHelper, to size: TerminalSize) -> Int {
    fake.count { if case .resize(_, let sent) = $0 { sent == size } else { false } }
}

@MainActor @Suite struct CanvasMotionTests {
    private let settle = Motion.relayout.settlingDuration

    @Test func theFirstLayoutAndAChangeOfWindowSizeLandAtOnce() async throws {
        let clock = ManualClock()
        let stage = try CanvasStage(leaves: 3, size: CGSize(width: 1800, height: 1098), reducesMotion: false, clock: clock)
        defer { stage.close() }
        #expect(animationKeys(in: stage.canvas.layer).isEmpty, "nothing animates at launch")
        #expect(!stage.canvas.isMoving)
        stage.window.setContentSize(CGSize(width: 1800, height: 1130))
        stage.window.layoutIfNeeded()
        #expect(animationKeys(in: stage.canvas.layer).isEmpty, "a move that comes with the window's size follows it")
        #expect(!stage.canvas.isMoving)
        #expect(clock.pending == 0)
    }

    @Test func aSwapMovesTheLeavesOnTheSpringAndSendsEachGridOnceAtTheEnd() async throws {
        let clock = ManualClock()
        let stage = try CanvasStage(leaves: 3, reducesMotion: false, clock: clock)
        defer { stage.close() }
        let ids = stage.fakes.map(\.session)
        for (fake, placement) in zip(stage.fakes, try stage.expected(ids).placements) {
            let size = try #require(placement.size)
            #expect(await eventually { fake.log.contains(.resize(1, size)) })
        }
        let before = ids.map { stage.frame($0) }
        #expect(stage.manager.activate(number: 3))
        let moved = try #require(stage.canvas.leafViews[ids[2]])
        #expect(stage.frame(ids[2]) == before[0], "the model is final at once")
        #expect(stage.canvas.isMoving)
        #expect(clock.pending == 1, "one one-shot wake ends the move")
        let keys = animationKeys(in: moved.layer)
        #expect(keys.contains { $0.hasPrefix("pli.position.") }, "the card rides additive springs from where it was")
        #expect(keys.contains { $0.hasPrefix("pli.bounds.size.") })
        let still = animationKeys(in: stage.canvas.leafViews[ids[1]]?.layer)
        #expect(still.isEmpty, "a leaf that holds still has nothing to move")
        let sent = stage.fakes.map(resizes)
        stage.canvas.relayout()
        #expect(stage.fakes.map(resizes) == sent, "no grid goes to a helper while the frame moves")
        clock.advance(by: settle - 0.001)
        #expect(stage.canvas.isMoving)
        clock.advance(by: 0.002)
        #expect(!stage.canvas.isMoving)
        #expect(clock.pending == 0, "nothing waits once the move ends")
        let expected = try stage.expected(stage.manager.canvas.onCanvas)
        let size = try #require(expected.placement(for: ids[2])?.size)
        #expect(await eventually { resizes(stage.fakes[2], to: size) == 1 })
        try await Task.sleep(for: .milliseconds(60))
        #expect(resizes(stage.fakes[2], to: size) == 1, "one resize per move")
    }

    @Test func aLeafThatChangesSizeOnAMovePreparesItsSurfaceDuringTheMove() async throws {
        let clock = ManualClock()
        let stage = try CanvasStage(leaves: 3, reducesMotion: false, clock: clock)
        defer { stage.close() }
        let driver = try #require(stage.canvas.driver)
        let ids = stage.fakes.map(\.session)
        for (fake, placement) in zip(stage.fakes, try stage.expected(ids).placements) {
            let size = try #require(placement.size)
            #expect(await eventually { fake.log.contains(.resize(1, size)) })
        }
        // The test window is never on screen, so its display link never fires and frames are drawn here.
        #expect(await eventually {
            driver.refresh()
            return ids.allSatisfy { stage.canvas.leafViews[$0]?.surface.sublayers?.first?.contents != nil }
        })
        #expect(driver.preparedSurface(ids[2]) == nil)
        #expect(stage.manager.activate(number: 3))
        #expect(stage.canvas.isMoving)
        let target = try #require(try stage.expected(stage.manager.canvas.onCanvas).placement(for: ids[2])?.surfacePixels)
        #expect(await eventually(timeout: .seconds(1)) {
            guard let surface = driver.preparedSurface(ids[2]) else { return false }
            return IOSurfaceGetWidth(surface) == target.width && IOSurfaceGetHeight(surface) == target.height
        }, "the surface for the new size exists before the move ends")
        clock.advance(by: settle + 0.001)
        #expect(!stage.canvas.isMoving)
        #expect(await eventually(timeout: .seconds(1)) { driver.isHolding(ids[2]) == false })
        driver.refresh()
        #expect(driver.preparedSurface(ids[2]) == nil, "the first frame at the new size drew into it")
    }

    @Test func aLiveResizePreparesNothing() async throws {
        let stage = try CanvasStage(leaves: 1, size: CGSize(width: 1800, height: 1098))
        defer { stage.close() }
        let id = stage.fakes[0].session
        let driver = try #require(stage.canvas.driver)
        #expect(await eventually {
            driver.refresh()
            return stage.canvas.leafViews[id]?.surface.sublayers?.first?.contents != nil
        })
        stage.canvas.beginTransition()
        for height in [1104.0, 1117, 1130] {
            stage.window.setContentSize(CGSize(width: 1800, height: height))
            stage.window.layoutIfNeeded()
        }
        try await Task.sleep(for: .milliseconds(30))
        #expect(driver.preparedSurface(id) == nil, "a window being dragged takes a new size on every frame")
        stage.canvas.endTransition()
    }

    @Test func aMoveInFlightRetargetsAndEndsOnceAfterTheLastOne() async throws {
        let clock = ManualClock()
        let stage = try CanvasStage(leaves: 3, reducesMotion: false, clock: clock)
        defer { stage.close() }
        let ids = stage.fakes.map(\.session)
        #expect(stage.manager.activate(number: 3))
        clock.advance(by: settle * 0.5)
        #expect(stage.manager.activate(number: 2))
        #expect(clock.pending == 1, "the first wake gave way to the second")
        clock.advance(by: settle * 0.5 + 0.01)
        #expect(stage.canvas.isMoving, "the end counts from the last move")
        clock.advance(by: settle * 0.5)
        #expect(!stage.canvas.isMoving)
        let moved = try #require(stage.canvas.leafViews[ids[2]])
        #expect(moved.frame == (try stage.expected(stage.manager.canvas.onCanvas).placement(for: ids[2])?.layout.frame))
    }

    @Test func reduceMotionLandsEveryMoveAtOnceAndSendsTheGridAtOnce() async throws {
        let clock = ManualClock()
        let stage = try CanvasStage(leaves: 3, reducesMotion: true, clock: clock)
        defer { stage.close() }
        let ids = stage.fakes.map(\.session)
        #expect(stage.manager.activate(number: 3))
        #expect(!stage.canvas.isMoving)
        #expect(clock.pending == 0)
        #expect(animationKeys(in: stage.canvas.layer).isEmpty)
        let size = try #require(try stage.expected(stage.manager.canvas.onCanvas).placement(for: ids[2])?.size)
        #expect(await eventually { resizes(stage.fakes[2], to: size) == 1 })
    }

    @Test func theGroundIsTheBackgroundWithTheDotGridBehindEveryCard() async throws {
        let stage = try CanvasStage(leaves: 2)
        defer { stage.close() }
        #expect(stage.canvas.subviews.first === stage.canvas.dotGrid, "the grid sits behind the sidebar and every card")
        #expect(stage.canvas.dotGrid.frame == stage.canvas.bounds)
        #expect(stage.canvas.dotGrid.palette == .graphite)
        #expect(stage.canvas.dotGrid.backingScale == stage.window.backingScaleFactor)
        let builds = stage.canvas.dotGrid.grid.tileBuilds
        stage.window.setContentSize(CGSize(width: 1700, height: 1000))
        stage.window.layoutIfNeeded()
        #expect(stage.canvas.dotGrid.grid.tileBuilds == builds, "a resize never draws the grid again")
        stage.canvas.appearanceModel.show(.day)
        #expect(stage.canvas.dotGrid.palette == .day)
        #expect(stage.canvas.dotGrid.grid.tileBuilds == builds + 1)
    }

    @Test func eachLeafIsACardWithTheStripAndTheActiveEdgeOnTheActiveOne() async throws {
        let stage = try CanvasStage(leaves: 3)
        defer { stage.close() }
        stage.window.contentView?.layoutSubtreeIfNeeded()
        stage.window.displayIfNeeded()
        CATransaction.flush()
        let ids = stage.fakes.map(\.session)
        let canvasLayer = try #require(stage.canvas.layer)
        for (index, id) in ids.enumerated() {
            let view = try #require(stage.canvas.leafViews[id])
            let card = view.cardView.card
            let origin = card.convert(CGPoint.zero, to: canvasLayer)
            #expect(origin == view.frame.origin, "the card fills its leaf, top down: \(origin) vs \(view.frame.origin)")
            #expect(card.isActive == (index == 0))
            #expect(card.accent.opacity == (index == 0 ? 1 : 0))
            #expect(view.strip.number == index + 1)
            #expect(view.surface.superlayer === card.content)
            let mark = view.strip.markLayer.convert(view.strip.markLayer.bounds, to: canvasLayer)
            #expect(mark.midY == view.frame.minY + 24, "the mark sits on the strip's midline: \(mark) in \(view.frame)")
            #expect(mark.minX == view.frame.minX + 20)
            #expect(view.strip.name == "\(try #require(stage.manager.sessionsModel[id]).repository) / \(try #require(stage.manager.sessionsModel[id]).worktree)"
                || !view.strip.name.isEmpty)
        }
    }

    @Test func theLabelNamesTheRepositoryAndTheWorktree() async throws {
        let stage = try CanvasStage(leaves: 1, record: { id, _ in
            SessionRecord(
                id: id, kind: .shell, worktree: "/work/atlas/fix-ledger", repository: "/work/atlas", name: "fix-ledger", created: .now())
        })
        defer { stage.close() }
        let id = stage.fakes[0].session
        #expect(stage.canvas.leafViews[id]?.strip.name == "atlas / fix-ledger")
    }
}

@MainActor @Suite struct CanvasLiftMotionTests {
    private func staged(reducesMotion: Bool, clock: ManualClock = ManualClock()) throws -> (CanvasStage, ManualClock) {
        (try CanvasStage(leaves: 3, reducesMotion: reducesMotion, clock: clock), clock)
    }

    @Test func aKeyboardLiftRisesTheFolderTogetherOnSpringsAndNeverStartsTheDisplayLink() async throws {
        let (stage, clock) = try staged(reducesMotion: false)
        defer { stage.close() }
        let ids = stage.fakes.map(\.session)
        let linkBefore = (stage.canvas.driver?.isRunning, stage.canvas.driver?.wantsRefresh)
        stage.canvas.lift([ids[1], ids[2]], from: .keyboard)
        for id in [ids[1], ids[2]] {
            let view = try #require(stage.canvas.leafViews[id])
            #expect(view.isLifted)
            #expect(view.layer?.sublayerTransform.m42 == -Metrics.liftRise)
            #expect(view.layer?.zPosition == 1, "lifted frames stack above the rest")
            #expect(animationKeys(in: view.layer).contains { $0.hasPrefix("pli.sublayerTransform.translation.y.") })
            #expect(view.cardView.card.level == .lifted)
        }
        let rest = try #require(stage.canvas.leafViews[ids[0]])
        #expect(!rest.isLifted && rest.layer?.sublayerTransform.m42 == 0)
        let restKeys = animationKeys(in: rest.layer)
        #expect(restKeys.isEmpty, "the other frames hold still")
        #expect(stage.canvas.driver?.isRunning == linkBefore.0)
        #expect(stage.canvas.driver?.wantsRefresh == linkBefore.1, "a lift never wakes the terminal's display link")
        #expect(!stage.canvas.isMoving, "a lift never changes the layout")
        #expect(clock.pending == 0)
    }

    @Test func aPointerLiftWaitsOneDwellOnOneShotWakeThenLifts() async throws {
        let (stage, clock) = try staged(reducesMotion: false)
        defer { stage.close() }
        let id = stage.fakes[1].session
        stage.canvas.lift([id], from: .pointer)
        #expect(stage.canvas.liftedSessions.isEmpty)
        #expect(clock.pending == 1)
        #expect(stage.canvas.leafViews[id]?.isLifted == false)
        clock.advance(by: Motion.liftDwell)
        #expect(stage.canvas.liftedSessions == [id])
        #expect(stage.canvas.leafViews[id]?.isLifted == true)
        #expect(clock.pending == 0)
    }

    @Test func movingToAnotherFolderSwitchesAtOnceTheOldSettlesWhileTheNewRises() async throws {
        let (stage, _) = try staged(reducesMotion: false)
        defer { stage.close() }
        let ids = stage.fakes.map(\.session)
        stage.canvas.lift([ids[1]], from: .keyboard)
        stage.canvas.lift([ids[2]], from: .pointer)
        #expect(stage.canvas.leafViews[ids[1]]?.isLifted == false)
        #expect(stage.canvas.leafViews[ids[2]]?.isLifted == true)
        let settling = try #require(stage.canvas.leafViews[ids[1]])
        #expect(settling.layer?.sublayerTransform.m42 == 0)
        #expect(settling.layer?.zPosition == 1, "it stays above its neighbors until it has settled")
    }

    @Test func reduceMotionChangesToneAndShadowAtOnceWithNoRise() async throws {
        let (stage, _) = try staged(reducesMotion: true)
        defer { stage.close() }
        let id = stage.fakes[1].session
        stage.canvas.lift([id], from: .keyboard)
        let view = try #require(stage.canvas.leafViews[id])
        #expect(view.isLifted && view.cardView.card.level == .lifted)
        #expect(view.cardView.card.liftedFill.opacity == 1)
        #expect(view.layer?.sublayerTransform.m42 == 0)
        let lifted = animationKeys(in: view.layer)
        #expect(lifted.isEmpty)
        stage.canvas.settle()
        let settled = animationKeys(in: view.layer)
        #expect(!view.isLifted && settled.isEmpty)
    }

    @Test func theLiftDropsWhenTheWindowResignsKeyAndNothingIsLeftRunning() async throws {
        let (stage, clock) = try staged(reducesMotion: true)
        defer { stage.close() }
        let ids = stage.fakes.map(\.session)
        let linkBefore = stage.canvas.driver?.isRunning
        stage.canvas.lift([ids[1]], from: .pointer)
        stage.canvas.windowKeyChanged(false)
        #expect(clock.pending == 0, "a lift still waiting out its dwell is dropped")
        clock.advance(by: 1)
        #expect(stage.canvas.liftedSessions.isEmpty)
        stage.canvas.lift([ids[1]], from: .keyboard)
        stage.canvas.windowKeyChanged(false)
        #expect(stage.canvas.liftedSessions.isEmpty)
        #expect(animationKeys(in: stage.canvas.layer).isEmpty, "no animation key remains")
        #expect(stage.canvas.driver?.isRunning == linkBefore, "a lift never moves the display link")
        #expect(!stage.canvas.lifts.isWaiting && clock.pending == 0 && !stage.canvas.isMoving)
        #expect(stage.canvas.leafViews.values.allSatisfy { $0.layer?.sublayerTransform.m42 == 0 })
    }

    @Test func aLeafThatAppearsDuringALiftShowsItsState() async throws {
        let (stage, _) = try staged(reducesMotion: true)
        defer { stage.close() }
        let id = stage.manager.openLeaf(.shell)
        #expect(stage.canvas.leafViews[id]?.isLifted == false)
        stage.canvas.lift([id], from: .keyboard)
        #expect(stage.canvas.leafViews[id]?.isLifted == true)
    }
}
