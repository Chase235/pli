import AppKit
import IOSurface
import PliDesign
import PliLayout
import PliProtocol
import PliRender
import PliState
@testable import PliUI
import Testing

private func sizes(_ fake: FakeHelper) -> [TerminalSize] {
    fake.log.compactMap { if case .resize(_, let size) = $0 { size } else { nil } }
}

private func subtree(_ layer: CALayer) -> [CALayer] {
    [layer] + (layer.sublayers ?? []).flatMap(subtree)
}

private func animationKeys(in layer: CALayer?) -> [String] {
    guard let layer else { return [] }
    return subtree(layer).flatMap { $0.animationKeys() ?? [] }
}

/// A canvas on the 14-inch at 13 pt: the first two frames show their text and the rest are miniatures (SPEC 5).
@MainActor
private struct MiniatureStage {
    let stage: CanvasStage
    let ids: [SessionID]

    init(frames: Int = 5, hidden: Bool = false, reducesMotion: Bool = true, clock: ManualClock? = nil) throws {
        stage = try CanvasStage(leaves: frames, reducesMotion: reducesMotion, clock: clock, sidebarHidden: hidden)
        ids = stage.fakes.map(\.session)
    }

    var canvas: CanvasView { stage.canvas }
    var manager: SessionManager { stage.manager }
    var driver: FrameDriver { stage.canvas.driver! }

    func placements() throws -> [LeafPlacement] {
        try stage.expected(manager.canvas.onCanvas, showsSidebar: !manager.sidebarHidden).placements
    }

    func miniatures() throws -> [SessionID] { try placements().filter(\.isMiniature).map(\.session) }
    func texts() throws -> [SessionID] { try placements().filter { !$0.isMiniature }.map(\.session) }

    /// Shows the frame's text once and lets it settle, so it has an image to hold.
    func drawn(_ id: SessionID) async throws {
        #expect(await eventually { manager.terminal(for: id) != nil })
        for _ in 0..<4 { driver.refresh() }
    }
}

@MainActor @Suite struct MiniatureViewTests {
    @Test func everyFrameKeepsItsSlotAndNoFrameIsAHoleInTheCascade() async throws {
        let mini = try MiniatureStage()
        defer { mini.stage.close() }
        #expect(try mini.miniatures().count >= 1, "this display cannot show five frames with text")
        #expect(mini.manager.canvas.onCanvas == mini.ids, "every frame stays on canvas")
        #expect(mini.canvas.leafViews.count == 5)
        for placement in try mini.placements() {
            let view = try #require(mini.canvas.leafViews[placement.session])
            #expect(view.frame == placement.layout.frame)
            #expect(view.strip.number == placement.slot + 1)
            #expect(mini.driver.hasRenderer(placement.session) == !placement.isMiniature)
            #expect(placement.isMiniature == (placement.slot >= 2), "slots fall where the spiral cuts them")
        }
    }

    @Test func aMiniatureThatNeverShowedTextShowsTheCardsGroundAndNoPicture() async throws {
        let mini = try MiniatureStage()
        defer { mini.stage.close() }
        for id in try mini.miniatures() {
            let view = try #require(mini.canvas.leafViews[id])
            #expect(!mini.driver.hasPicture(id))
            #expect(view.surface.sublayers?.isEmpty ?? true)
            #expect(!view.isActiveLeaf)
        }
    }

    @Test func aStripMiniatureShowsMarkNameAndNumberInTheStripsPlace() async throws {
        let mini = try MiniatureStage()
        defer { mini.stage.close() }
        let id = try #require(try mini.miniatures().first)
        let view = try #require(mini.canvas.leafViews[id])
        let placement = try #require(try mini.placements().first { $0.session == id })
        #expect(placement.layout.label == .strip && view.strip.form == .strip)
        #expect(view.strip.nameLayer.superlayer === view.card.card.content)
        #expect(view.strip.markLayer.superlayer === view.card.card.steadyContent, "the mark keeps full strength")
        #expect(view.strip.markLayer.frame.midY == 24, "24 pt below the card's top, as in every frame")
        #expect(view.strip.markLayer.frame.minX == 20)
        #expect(!view.strip.nameLayer.isHidden && !view.strip.numberLayer.isHidden && !view.strip.markLayer.isHidden)
        #expect(view.grid.minY == 48, "the image sits under the strip")
    }

    @Test func aNarrowStripDropsTheNameAndThenTheNumberButKeepsTheMark() async throws {
        let mini = try MiniatureStage(frames: 10, hidden: true)
        defer { mini.stage.close() }
        let strips = try mini.placements().filter { $0.layout.label == .strip && $0.isMiniature }
        #expect(strips.count == 4)
        let narrow = try #require(strips.last)
        let view = try #require(mini.canvas.leafViews[narrow.session])
        #expect(narrow.layout.frame.width < 60)
        #expect(!view.strip.markLayer.isHidden, "the mark is what a person scans for")
        #expect(view.strip.numberLayer.isHidden && view.strip.nameLayer.isHidden, "the number goes before the mark does")
        let middle = try #require(strips.first { $0.layout.frame.width > 80 && $0.layout.frame.width < 130 })
        let kept = try #require(mini.canvas.leafViews[middle.session])
        #expect(!kept.strip.numberLayer.isHidden)
        #expect(kept.strip.nameLayer.isHidden || kept.strip.nameLayer.frame.width >= Metrics.Miniature.nameLeast)
        let wide = try #require(strips.first)
        #expect(mini.canvas.leafViews[wide.session]?.strip.nameLayer.isHidden == false)
    }

    @Test func aMiniatureTooSmallForTheStripCarriesNoText() async throws {
        let mini = try MiniatureStage(frames: 10, hidden: true)
        defer { mini.stage.close() }
        let bare = try mini.placements().filter { $0.layout.label == .none }
        #expect(bare.count == 3)
        for placement in bare {
            let view = try #require(mini.canvas.leafViews[placement.session])
            #expect(view.strip.form == .none)
            #expect(view.strip.markLayer.isHidden && view.strip.nameLayer.isHidden && view.strip.numberLayer.isHidden)
        }
    }

    @Test func aMiniatureAsTallAsTheStripButNarrowKeepsTheMarkAlone() async throws {
        let stage = try CanvasStage(leaves: 10, size: CGSize(width: 2560, height: 1440), sidebarHidden: true)
        defer { stage.close() }
        let marked = try stage.expected(stage.manager.canvas.onCanvas, showsSidebar: false).placements.filter { $0.layout.label == .mark }
        let placement = try #require(marked.first)
        let view = try #require(stage.canvas.leafViews[placement.session])
        #expect(view.strip.form == .mark)
        #expect(!view.strip.markLayer.isHidden && view.strip.nameLayer.isHidden && view.strip.numberLayer.isHidden)
        #expect(view.strip.markLayer.frame.midY == 24, "where the strip's mark sits, past the card's own midline")
    }

    @Test func aMiniatureThatHasNeverSeenTheMouseOrAKeyStillTakesTheCardsDepth() async throws {
        let mini = try MiniatureStage(frames: 10, hidden: true)
        defer { mini.stage.close() }
        for placement in try mini.placements() where placement.isMiniature {
            let view = try #require(mini.canvas.leafViews[placement.session])
            let card = view.card.card
            card.layoutIfNeeded()
            let expected = Metrics.cardRadius(width: placement.layout.frame.width, height: placement.layout.frame.height)
            #expect(card.cornerRadiusInUse == expected)
            #expect(card.fill.cornerRadius == expected && card.hairline.cornerRadius == expected)
            #expect(card.level == .rest)
        }
    }

    @Test func aFramesSessionKeepsItsLastTextSizeWhileItIsAMiniature() async throws {
        let mini = try MiniatureStage()
        defer { mini.stage.close() }
        let was = try #require(mini.manager.canvas.active)
        let fake = try #require(mini.stage.fakes.first { $0.session == was })
        #expect(await eventually { !sizes(fake).isEmpty })
        let last = try #require(sizes(fake).last)
        #expect(last.columns >= 45 && last.rows >= 8)
        let target = try #require(try mini.miniatures().first)
        #expect(mini.manager.activate(number: try #require(mini.manager.canvas.number(of: target))))
        #expect(try mini.miniatures().contains(was))
        try await Task.sleep(for: .milliseconds(80))
        #expect(sizes(fake) == [last], "the program inside never reflows to a sliver")
        #expect(mini.manager.terminal(for: was) != nil, "its mirror keeps running at that size")
    }

    @Test func noHelperIsEverSizedBelowTheFloorWhateverTheOrderFramesTakeTheActiveSlot() async throws {
        let mini = try MiniatureStage(frames: 10, hidden: true)
        defer { mini.stage.close() }
        for number in [5, 4, 9, 2, 1, 4, 8, 3] { mini.manager.activate(number: number) }
        try await Task.sleep(for: .milliseconds(80))
        for fake in mini.stage.fakes {
            for size in sizes(fake) {
                #expect(size.columns >= 45 && size.rows >= 8, "a helper was sized \(size.columns) x \(size.rows)")
            }
        }
    }

    @Test func aFrameThatIsOnlyEverAMiniatureIsNeverSized() async throws {
        let mini = try MiniatureStage()
        defer { mini.stage.close() }
        let rows = try mini.miniatures()
        try await Task.sleep(for: .milliseconds(80))
        for id in rows {
            let fake = try #require(mini.stage.fakes.first { $0.session == id })
            #expect(sizes(fake).isEmpty)
        }
    }

    @Test func aNumberKeyTradesAMiniatureWithSlotZero() async throws {
        let mini = try MiniatureStage()
        defer { mini.stage.close() }
        let target = try #require(try mini.miniatures().first)
        let was = try #require(mini.manager.canvas.active)
        #expect(mini.manager.activate(number: try #require(mini.manager.canvas.number(of: target))))
        #expect(mini.manager.canvas.active == target)
        #expect(try mini.miniatures().contains(was), "the frame it displaced falls past the text slots")
        #expect(try mini.placements().first { $0.session == target }?.isMiniature == false)
        #expect(mini.driver.hasRenderer(target), "the miniature grows into a terminal")
        #expect(!mini.driver.hasRenderer(was))
        #expect(mini.canvas.leafViews[target]?.isActiveLeaf == true)
        #expect(mini.stage.window.firstResponder === mini.canvas.leafViews[target])
        #expect(Set(mini.manager.canvas.onCanvas) == Set(mini.ids), "nothing leaves the canvas")
    }

    @Test func aSidebarRowTradesAMiniatureWithSlotZero() async throws {
        let mini = try MiniatureStage(frames: 10, hidden: true)
        defer { mini.stage.close() }
        let target = try #require(try mini.miniatures().last)
        mini.manager.activate(target)
        #expect(mini.manager.canvas.active == target)
        #expect(mini.canvas.leafViews[target]?.isActiveLeaf == true)
    }

    @Test func aClickOnAMiniatureActivatesIt() async throws {
        let mini = try MiniatureStage()
        defer { mini.stage.close() }
        let target = try #require(try mini.miniatures().first)
        let view = try #require(mini.canvas.leafViews[target])
        let event = try #require(NSEvent.mouseEvent(
            with: .leftMouseDown, location: view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil),
            modifierFlags: [], timestamp: 0, windowNumber: mini.stage.window.windowNumber, context: nil, eventNumber: 0,
            clickCount: 1, pressure: 1))
        mini.canvas.leafView(view, mouse: event, phase: .down)
        #expect(mini.manager.canvas.active == target)
    }

    @Test func aMiniatureIsAButtonThatReadsLikeItsSidebarRow() async throws {
        let mini = try MiniatureStage(frames: 10, hidden: true)
        defer { mini.stage.close() }
        let all = try mini.miniatures()
        #expect(all.count == 7, "bare miniatures speak as well")
        for id in all {
            let view = try #require(mini.canvas.leafViews[id])
            let summary = try #require(mini.manager.sessionsModel[id])
            #expect(view.isAccessibilityElement())
            #expect(view.accessibilityRole() == .button)
            #expect(
                view.accessibilityLabel()
                    == "Frame \(summary.number), \(summary.worktree), \(summary.repository), \(summary.mark.stateWord)")
            #expect(view.accessibilityChildren()?.isEmpty ?? true)
        }
    }

    @Test func aTextFrameKeepsTheTerminalAsItsContentAndSpeaksNoLabel() async throws {
        let mini = try MiniatureStage()
        defer { mini.stage.close() }
        for id in try mini.texts() {
            let view = try #require(mini.canvas.leafViews[id])
            #expect(!view.isAccessibilityElement())
            #expect(view.accessibilityRole() != .button)
            #expect(view.accessibilityLabel() == nil)
        }
    }

    @Test func pressingAMiniatureActivatesItAndTheFrameItDisplacedBecomesOne() async throws {
        let mini = try MiniatureStage()
        defer { mini.stage.close() }
        let target = try #require(try mini.miniatures().first)
        let was = try #require(mini.manager.canvas.active)
        let view = try #require(mini.canvas.leafViews[target])
        #expect(view.accessibilityPerformPress())
        #expect(mini.manager.canvas.active == target)
        #expect(!view.isAccessibilityElement(), "the frame that grew into text is no longer a button")
        let displaced = try #require(mini.canvas.leafViews[was])
        #expect(displaced.isAccessibilityElement() && displaced.accessibilityRole() == .button)
    }

    @Test func aMiniatureAnswersNoMouseReportsAndNoScrolls() async throws {
        let mini = try MiniatureStage()
        defer { mini.stage.close() }
        let target = try #require(try mini.miniatures().first)
        let view = try #require(mini.canvas.leafViews[target])
        let event = try #require(NSEvent.mouseEvent(
            with: .leftMouseDragged, location: view.convert(NSPoint(x: 40, y: view.bounds.midY), to: nil),
            modifierFlags: [], timestamp: 0, windowNumber: mini.stage.window.windowNumber, context: nil, eventNumber: 0,
            clickCount: 1, pressure: 1))
        let before = mini.stage.fakes.map(\.log.count)
        mini.canvas.leafView(view, mouse: event, phase: .dragged)
        mini.canvas.leafView(view, mouse: event, phase: .moved)
        #expect(mini.stage.fakes.map(\.log.count) == before)
    }

    @Test func aFolderLiftReachesAMiniatureLikeAnyFrame() async throws {
        let mini = try MiniatureStage()
        defer { mini.stage.close() }
        let all = try mini.miniatures()
        let first = try #require(all.first)
        let view = try #require(mini.canvas.leafViews[first])
        let rest = view.frame
        mini.canvas.lift(Set(all), from: .keyboard)
        #expect(view.isLifted)
        #expect(view.frame == rest, "a lift never changes the layout")
        #expect(view.card.card.level == .lifted)
        mini.canvas.settle()
        #expect(!view.isLifted)
    }

    @Test func aMiniaturesProgramWritingNeverWakesTheDisplayLink() async throws {
        let mini = try MiniatureStage()
        defer { mini.stage.close() }
        let target = try #require(try mini.miniatures().first)
        let fake = try #require(mini.stage.fakes.first { $0.session == target })
        #expect(await eventually { mini.ids.allSatisfy { mini.manager.terminal(for: $0) != nil } })
        fake.emit("more output\r\n")
        #expect(await eventually { (try? mini.manager.terminal(for: target)?.screenText())?.contains("more output") == true })
        #expect(await eventually { while mini.driver.wantsRefresh { mini.driver.refresh() }; return true })
        while mini.driver.wantsRefresh { mini.driver.refresh() }
        mini.canvas.mirrorDidUpdate(target)
        mini.canvas.mirrorDidChange(target)
        #expect(!mini.driver.wantsRefresh, "nothing about a miniature draws")
        #expect(!mini.driver.isRunning)
    }

    @Test func aLaunchKeepsEveryFrameTheLastOneLeftOnCanvas() async throws {
        let mini = try MiniatureStage(frames: 8)
        defer { mini.stage.close() }
        #expect(mini.manager.canvas.onCanvas == mini.ids)
        #expect(mini.manager.canvas.offCanvas.isEmpty)
        #expect(mini.manager.cap == 10)
    }

    @Test func theCanvasHoldsNoMoreThanTenAndTheEleventhGoesOffCanvas() async throws {
        let mini = try MiniatureStage(frames: 11)
        defer { mini.stage.close() }
        #expect(mini.manager.canvas.onCanvas.count == 10)
        #expect(mini.manager.canvas.offCanvas.count == 1)
        #expect(mini.canvas.leafViews.count == 10)
    }
}

/// A frame crossing the floor keeps its image and scales with its card on the relayout spring (SPEC 12.2).
@MainActor @Suite struct MiniatureMotionTests {
    private let settle = Motion.relayout.settlingDuration

    @Test func aFrameShrinkingIntoAMiniatureKeepsItsImageAndScalesItWithTheCard() async throws {
        let clock = ManualClock()
        let mini = try MiniatureStage(reducesMotion: false, clock: clock)
        defer { mini.stage.close() }
        let target = try #require(try mini.miniatures().first)
        let was = try #require(mini.manager.canvas.active)
        try await mini.drawn(was)
        let number = try #require(mini.manager.canvas.number(of: target))
        #expect(mini.manager.activate(number: number))
        let shrinking = try #require(mini.canvas.leafViews[was])
        #expect(mini.canvas.isMoving)
        #expect(!mini.driver.hasRenderer(was), "its renderer lets go at once, the image stays")
        #expect(mini.driver.hasPicture(was))
        let picture = try #require(mini.driver.pictureLayer(was))
        #expect(picture.superlayer === shrinking.surface)
        #expect(picture.contentsGravity == .resize, "the compositor scales it")
        #expect(picture.frame.width <= shrinking.surface.bounds.width && picture.frame.height <= shrinking.surface.bounds.height)
        #expect(picture.frame.minX == 0, "from the top left")
        #expect(abs(picture.frame.maxY - shrinking.surface.bounds.height) < 0.001, "the host runs bottom up")
        #expect(animationKeys(in: picture).contains { $0.hasPrefix("pli.bounds.size") || $0.hasPrefix("pli.position") })
        clock.advance(by: settle + 0.01)
        #expect(!mini.canvas.isMoving)
        #expect(clock.pending == 0, "nothing waits once the move ends")
        #expect(mini.driver.hasPicture(was))
    }

    @Test func aPictureNeverGrowsPastItsOwnSizeAndKeepsItsAspect() async throws {
        let mini = try MiniatureStage()
        defer { mini.stage.close() }
        let target = try #require(try mini.miniatures().first)
        let was = try #require(mini.manager.canvas.active)
        try await mini.drawn(was)
        #expect(mini.manager.activate(number: try #require(mini.manager.canvas.number(of: target))))
        let picture = try #require(mini.driver.pictureLayer(was))
        let scale = mini.stage.window.backingScaleFactor
        let surface = try #require(picture.contents)
        let pixels = CGSize(width: IOSurfaceGetWidth(surface as! IOSurfaceRef), height: IOSurfaceGetHeight(surface as! IOSurfaceRef))
        #expect(picture.frame.width <= pixels.width / scale + 0.001)
        #expect(abs(picture.frame.width / picture.frame.height - pixels.width / pixels.height) < 0.01)
    }

    @Test func aMiniatureGrowingBackShowsItsPictureUntilItsFirstDrawAtTheNewSize() async throws {
        let clock = ManualClock()
        let mini = try MiniatureStage(reducesMotion: false, clock: clock)
        defer { mini.stage.close() }
        let was = try #require(mini.manager.canvas.active)
        let other = try #require(try mini.miniatures().first)
        try await mini.drawn(was)
        #expect(mini.manager.activate(number: try #require(mini.manager.canvas.number(of: other))))
        clock.advance(by: settle + 0.01)
        #expect(mini.driver.hasPicture(was))
        // The frame returns to slot 0.
        #expect(mini.manager.activate(number: try #require(mini.manager.canvas.number(of: was))))
        #expect(mini.driver.hasRenderer(was))
        #expect(mini.driver.hasPicture(was), "the picture covers the card until the first draw at the new size")
        mini.driver.refresh()
        #expect(mini.driver.hasPicture(was), "no draw lands before the grid has reached the helper")
        clock.advance(by: settle + 0.01)
        let fake = try #require(mini.stage.fakes.first { $0.session == was })
        #expect(await eventually { !sizes(fake).isEmpty })
        #expect(await eventually { mini.driver.refresh(); return !mini.driver.hasPicture(was) })
    }

    @Test func reduceMotionCutsBothWaysAndLeavesNothingAnimating() async throws {
        let mini = try MiniatureStage(reducesMotion: true)
        defer { mini.stage.close() }
        let target = try #require(try mini.miniatures().first)
        let was = try #require(mini.manager.canvas.active)
        try await mini.drawn(was)
        #expect(mini.manager.activate(number: try #require(mini.manager.canvas.number(of: target))))
        #expect(!mini.canvas.isMoving)
        #expect(!mini.driver.hasRenderer(was))
        #expect(animationKeys(in: mini.canvas.layer).isEmpty)
        #expect(mini.manager.activate(number: try #require(mini.manager.canvas.number(of: was))))
        #expect(animationKeys(in: mini.canvas.layer).isEmpty)
    }

    @Test func aMiniaturePastThePictureLimitShowsTheCardsGround() async throws {
        let mini = try MiniatureStage(frames: 5)
        defer { mini.stage.close() }
        mini.driver.pictureLimit = 1
        let first = try #require(mini.manager.canvas.active)
        try await mini.drawn(first)
        let next = try #require(try mini.miniatures().first)
        #expect(mini.manager.activate(number: try #require(mini.manager.canvas.number(of: next))))
        #expect(mini.driver.pictureSessions == [first])
        try await mini.drawn(next)
        let target = try #require(try mini.miniatures().first { $0 != first })
        #expect(mini.manager.activate(number: try #require(mini.manager.canvas.number(of: target))))
        let nearer = try #require(try mini.placements().filter { [first, next].contains($0.session) }.min { $0.slot < $1.slot }).session
        #expect(mini.driver.pictureSessions == [nearer], "the image in the lowest slot stays and the other goes")
        let other = nearer == first ? next : first
        let view = try #require(mini.canvas.leafViews[other])
        #expect(view.surface.sublayers?.isEmpty ?? true, "its card shows its ground")
    }

    @Test func aFrameThatLeavesTheCanvasDropsItsPicture() async throws {
        let mini = try MiniatureStage(frames: 5)
        defer { mini.stage.close() }
        let was = try #require(mini.manager.canvas.active)
        let target = try #require(try mini.miniatures().first)
        try await mini.drawn(was)
        #expect(mini.manager.activate(number: try #require(mini.manager.canvas.number(of: target))))
        #expect(mini.driver.hasPicture(was))
        mini.manager.close(was)
        #expect(!mini.driver.hasPicture(was))
    }
}

/// SPEC 6.3: the images a canvas keeps belong to the miniatures nearest slot 0, which are the largest, and a frame
/// that moves re-ranks the set by slot.
@MainActor @Suite struct MiniaturePictureRankTests {
    private func slot(_ id: SessionID, _ mini: MiniatureStage) throws -> Int {
        try #require(try mini.placements().first { $0.session == id }).slot
    }

    private func frame(inSlot slot: Int, _ mini: MiniatureStage) throws -> SessionID {
        try #require(try mini.placements().first { $0.slot == slot }).session
    }

    /// Draws the frame in slot 0, then brings the frame in `target` to slot 0.
    private func step(_ mini: MiniatureStage, to target: SessionID) async throws {
        try await mini.drawn(try frame(inSlot: 0, mini))
        #expect(mini.manager.activate(number: try #require(mini.manager.canvas.number(of: target))))
    }

    private func heldSlots(_ mini: MiniatureStage) throws -> [Int] {
        try mini.placements().filter { mini.driver.hasPicture($0.session) }.map(\.slot).sorted()
    }

    @Test func theImagesKeptAreThoseOfTheLowestSlotsWhateverOrderTheyArrivedIn() async throws {
        let mini = try MiniatureStage(frames: 10, hidden: true)
        defer { mini.stage.close() }
        for target in [3, 9, 8, 7, 6] { try await step(mini, to: try frame(inSlot: target, mini)) }
        let held = try heldSlots(mini)
        #expect(held == [3, 6, 7, 8], "five images were made and the smallest miniature's went")
        #expect(!mini.driver.hasPicture(try frame(inSlot: 9, mini)), "the smallest miniature keeps only its ground")
    }

    @Test func aFrameLandingPastEveryKeptImageKeepsOnlyItsGround() async throws {
        let mini = try MiniatureStage(frames: 10, hidden: true)
        defer { mini.stage.close() }
        mini.driver.pictureLimit = 2
        let near = try frame(inSlot: 3, mini)
        let far = try frame(inSlot: 9, mini)
        let mid = try frame(inSlot: 5, mini)
        try await step(mini, to: near)
        let wasZero = try frame(inSlot: 3, mini)
        #expect(mini.driver.hasPicture(wasZero))
        try await step(mini, to: mid)
        #expect(try heldSlots(mini) == [3, 5])
        try await step(mini, to: far)
        #expect(try heldSlots(mini) == [3, 5], "the frame that landed in slot 9 has no image")
        #expect(!mini.driver.hasPicture(try frame(inSlot: 9, mini)))
        let view = try #require(mini.canvas.leafViews[try frame(inSlot: 9, mini)])
        #expect(view.surface.sublayers?.isEmpty ?? true)
    }

    @Test func aNearerFrameLandingPushesTheFarthestImageOutAndReleasesIt() async throws {
        let mini = try MiniatureStage(frames: 10, hidden: true)
        defer { mini.stage.close() }
        mini.driver.pictureLimit = 2
        try await step(mini, to: try frame(inSlot: 9, mini))
        try await step(mini, to: try frame(inSlot: 8, mini))
        #expect(try heldSlots(mini) == [8, 9])
        let farthest = try frame(inSlot: 9, mini)
        let layer = try #require(mini.driver.pictureLayer(farthest))
        try await step(mini, to: try frame(inSlot: 4, mini))
        #expect(try heldSlots(mini) == [4, 8], "slot 9 gave way to slot 4")
        #expect(layer.contents == nil, "the released image returns its surface")
        #expect(layer.superlayer == nil)
    }

    @Test func aMiniatureThatRisesIntoTheKeptSetWithNoImageShowsItsGroundAndNothingDraws() async throws {
        let mini = try MiniatureStage(frames: 10, hidden: true)
        defer { mini.stage.close() }
        mini.driver.pictureLimit = 1
        let keeper = try frame(inSlot: 0, mini)
        try await step(mini, to: try frame(inSlot: 4, mini))
        try await step(mini, to: try frame(inSlot: 6, mini))
        let bare = try frame(inSlot: 6, mini)
        #expect(mini.driver.hasPicture(keeper) && !mini.driver.hasPicture(bare), "one image, in the nearer slot")
        mini.manager.close(keeper)
        let placed = try #require(try mini.placements().first { $0.session == bare })
        #expect(placed.isMiniature)
        #expect(!mini.driver.hasPicture(bare), "no redraw is made to give it one")
        #expect(!mini.driver.hasRenderer(bare))
        for _ in 0..<3 { #expect(!mini.driver.refresh().contains(bare)) }
        let view = try #require(mini.canvas.leafViews[bare])
        #expect(view.surface.sublayers?.isEmpty ?? true)
    }
}

@MainActor @Suite struct MiniatureCardRadiusTests {
    private func laidOut(_ width: CGFloat, _ height: CGFloat) -> CardLayer {
        let card = CardLayer()
        card.frame = CGRect(x: 0, y: 0, width: width, height: height)
        card.layoutIfNeeded()
        return card
    }

    @Test(arguments: [(400.0, 300.0, 12.0), (24.0, 90.0, 12.0), (23.0, 90.0, 11.5), (90.0, 17.0, 8.5), (13.5, 17.5, 6.75), (8.5, 17.5, 4.25)])
    func aCardRoundsAtTwelveOrHalfItsShorterSideWhenThatIsLess(width: Double, height: Double, radius: Double) {
        let card = laidOut(CGFloat(width), CGFloat(height))
        #expect(card.cornerRadiusInUse == CGFloat(radius))
        for layer in [card.fill, card.liftedFill, card.hairline, card.activeHairline] {
            #expect(layer.cornerRadius == CGFloat(radius))
        }
        #expect(card.scrim.cornerRadius == max(CGFloat(radius) - Metrics.hairline, 0))
    }

    @Test func aCardThatGrowsBackTakesTheFullRadiusAgain() {
        let card = laidOut(10, 20)
        #expect(card.cornerRadiusInUse == 5)
        card.frame = CGRect(x: 0, y: 0, width: 300, height: 200)
        card.layoutIfNeeded()
        #expect(card.cornerRadiusInUse == 12 && card.fill.cornerRadius == 12)
    }
}
