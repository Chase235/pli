import AppKit
import PliDesign
import PliProtocol
import PliState
@testable import PliUI
import Testing

@MainActor final class FakeDrawer: SidebarDrawerContent {
    let layer = CALayer()
    var height: CGFloat
    var rowsAtTop = true
    var changed: () -> Void = {}
    private(set) var scrolled: [CGFloat] = []
    private(set) var clicks: [CGPoint] = []
    private(set) var opens = 0
    /// The layer's height each time the drawer was laid out.
    private(set) var laidOutAt: [CGFloat] = []
    let element = NSAccessibilityElement()

    init(height: CGFloat = 280) { self.height = height }

    func openHeight(width: CGFloat) -> CGFloat { height }
    func layout(width: CGFloat, palette: Appearance, scale: CGFloat) { laidOutAt.append(layer.bounds.height) }
    func scrollRows(by delta: CGFloat) { scrolled.append(delta) }
    func hover(at point: CGPoint?) {}
    func click(at point: CGPoint) { clicks.append(point) }
    func willOpen() { opens += 1 }
    func accessibilityElements(parent: Any, frame: CGRect) -> [NSAccessibilityElement] { [element] }
}

@MainActor @Suite struct SidebarDrawerViewTests {
    private static let size = CGSize(width: 260, height: 760)

    private func sidebar(_ drawer: FakeDrawer? = FakeDrawer()) -> SidebarView {
        let view = SidebarView(frame: NSRect(origin: .zero, size: Self.size))
        view.scaleOverride = 2
        view.palette = .graphite
        view.reducesMotion = { false }
        if let drawer { view.install(drawer: drawer) }
        view.layoutSubtreeIfNeeded()
        return view
    }

    private func stage(_ drawer: FakeDrawer, frames count: Int = 4) -> SidebarStage {
        let frames = (1...count).map { summary($0, worktree: "w\($0)") }
        let stage = SidebarStage(frames, size: Self.size)
        stage.view.reducesMotion = { false }
        stage.view.install(drawer: drawer)
        stage.view.layoutSubtreeIfNeeded()
        return stage
    }

    private func open(_ view: SidebarView) {
        _ = view.drawerPull.fromList(200, phase: .began, listAtEnd: true)
        _ = view.drawerPull.fromList(0, phase: .ended, listAtEnd: true)
    }

    /// Everything the accessibility tree holds under `root`, its own children and theirs.
    private func accessibilityTree(_ root: Any) -> [AnyObject] {
        let children: [Any]
        if let view = root as? NSView {
            children = view.accessibilityChildren() ?? []
        } else if let element = root as? NSAccessibilityElement {
            children = element.accessibilityChildren() ?? []
        } else {
            children = []
        }
        return children.map { $0 as AnyObject } + children.flatMap(accessibilityTree)
    }

    @Test func withoutContentThereIsNoLip() {
        let view = sidebar(nil)
        #expect(view.drawerLip == nil)
        #expect(view.drawerPanel.isHidden)
    }

    @Test func theLipSitsOnThePlateAtTheCentre() {
        let view = sidebar()
        let lip = view.drawerLip!
        #expect(lip.frame == CGRect(x: 116, y: view.plateRect.minY - 2, width: 28, height: 2))
        #expect(lip.backgroundColor == Appearance.graphite.tokens[.surfaceRaised])
    }

    @Test func thePanelRisesFromBehindThePlate() throws {
        let view = sidebar()
        _ = view.drawerPull.fromList(50, phase: .began, listAtEnd: true)
        #expect(view.drawerPanel.frame == CGRect(x: 8, y: view.plateRect.minY - 50, width: 244, height: 60))
        #expect(!view.drawerPanel.isHidden)
        let content = view.cardView.card.content
        let layers = try #require(content.sublayers)
        let drawer = try #require(layers.firstIndex { $0 === view.drawerPanel || view.drawerPanel.superlayer === $0 })
        #expect(drawer > layers.firstIndex { $0 === view.listLayer }!)
        #expect(drawer > layers.firstIndex { $0 === view.gauges }!)
        let card = try #require(content.superlayer?.sublayers)
        #expect(card.firstIndex { $0 === view.cardView.card.steadyContent }! > card.firstIndex { $0 === content }!)
    }

    @Test func theOpenDrawerStopsEightPointsBelowTheCardsTop() {
        let view = sidebar(FakeDrawer(height: 1000))
        #expect(view.plateRect.minY == 610)
        #expect(view.drawerPull.height == 602)
        open(view)
        #expect(view.drawerPanel.frame.minY == 8, "the panel's top sits as far in as its sides")
    }

    @Test func aDrawerShortOfTheCardsTopOpensToItsOwnHeight() {
        #expect(sidebar(FakeDrawer(height: 500)).drawerPull.height == 500)
    }

    @Test func theListScrollsToItsEndBeforeTheDrawerRises() {
        let stage = stage(FakeDrawer(), frames: 20)
        defer { stage.close() }
        let controller = stage.controller
        #expect(controller.maxScroll > 40)
        controller.scrollTo(controller.maxScroll - 40)
        stage.view.list.scroll(delta: 30, phase: .began)
        #expect(controller.scroll == controller.maxScroll - 10 && stage.view.drawerPull.rise == 0)
        stage.view.list.scroll(delta: 30, phase: .changed)
        #expect(controller.scroll == controller.maxScroll && stage.view.drawerPull.rise == 0)
        stage.view.list.scroll(delta: 30, phase: .changed)
        #expect(stage.view.drawerPull.rise == 30)
    }

    @Test func aFlingThatReachesTheEndLeavesItShut() {
        let stage = stage(FakeDrawer(), frames: 20)
        defer { stage.close() }
        stage.controller.scrollTo(stage.controller.maxScroll)
        stage.view.list.scroll(delta: 200, phase: .momentum)
        #expect(stage.view.drawerPull.rise == 0)
    }

    @Test func openItTakesScrollAndClicksOverThePanel() {
        let drawer = FakeDrawer()
        drawer.rowsAtTop = false
        let view = sidebar(drawer)
        open(view)
        view.drawerView.scroll(delta: 20, phase: .changed)
        #expect(drawer.scrolled == [20])
        let point = CGPoint(x: 100, y: view.drawerPanel.frame.minY + 40)
        view.drawerView.click(at: point)
        #expect(drawer.clicks == [CGPoint(x: 92, y: 40)])
    }

    @Test func itClosesOnAFrameRowClickARoomSwitchAndHiding() {
        let stage = stage(FakeDrawer())
        defer { stage.close() }
        let view = stage.view
        open(view)
        stage.click(.frame(stage.fake.summaries[1].id))
        #expect(!view.drawerPull.isOpen)
        open(view)
        _ = stage.registry.perform(.selectRoom(2))
        #expect(!view.drawerPull.isOpen)
        open(view)
        view.dismiss()
        #expect(!view.drawerPull.isOpen)
    }

    @Test func escapeClosesItOnlyWhileTheSidebarHasTheKeys() {
        let stage = stage(FakeDrawer())
        defer { stage.close() }
        open(stage.view)
        stage.view.focusList()
        stage.press(.escape)
        #expect(!stage.view.drawerPull.isOpen)
        #expect(stage.window.firstResponder === stage.view.list, "the first Escape only closes the drawer")
    }

    @Test func reduceMotionCutsIt() {
        let view = sidebar()
        view.reducesMotion = { true }
        open(view)
        #expect(view.drawerPanel.animationKeys() ?? [] == [])
    }

    @Test func voiceOverReadsItOnlyWhenOpen() {
        let drawer = FakeDrawer()
        let view = sidebar(drawer)
        #expect(!accessibilityTree(view).contains { $0 === drawer.element })
        open(view)
        #expect(accessibilityTree(view).contains { $0 === drawer.element })
    }

    @Test func voiceOverReadsTheDrawerBeforeThePlateAndSkipsWhatItCovers() throws {
        let drawer = FakeDrawer()
        let stage = stage(drawer, frames: 8)
        defer { stage.close() }
        stage.view.showUsage(.waiting)
        stage.view.layoutSubtreeIfNeeded()
        for button in [stage.view.wordmarkButton, stage.view.usageButton] as [NSView] { button.setAccessibilityElement(true) }
        let rows = (stage.view.list.accessibilityChildren() ?? []).compactMap { $0 as? SidebarRowView }
        #expect(rows.count == 8)
        open(stage.view)
        let children = (stage.view.accessibilityChildren() ?? []).map { $0 as AnyObject }
        let drawerAt = try #require(children.firstIndex { $0 === drawer.element })
        let plateAt = try #require(children.firstIndex { $0 === stage.view.wordmarkButton })
        #expect(drawerAt < plateAt)
        #expect(!children.contains { $0 === stage.view.usageButton }, "the drawer covers the usage dials")
        let read = children.compactMap { $0 as? SidebarRowView }
        #expect(read.map(\.id) == rows.prefix(6).map(\.id), "the two rows under the drawer leave")
        stage.view.drawerPull.close()
        let closed = (stage.view.accessibilityChildren() ?? []).map { $0 as AnyObject }
        #expect(closed.contains { $0 === stage.view.usageButton } && closed.compactMap { $0 as? SidebarRowView }.count == 8)
    }

    @Test func theDrawerFollowsThePointerOnlyInTheKeyWindowAsRowsDo() {
        let view = sidebar()
        view.drawerView.updateTrackingAreas()
        let options = view.drawerView.trackingAreas.map(\.options)
        #expect(options.count == 1 && options.allSatisfy { $0.contains(.activeInKeyWindow) && !$0.contains(.activeAlways) })
    }

    @Test func theGlideAfterAPullThatOpensItLeavesTheRowsAlone() {
        let drawer = FakeDrawer()
        let view = sidebar(drawer)
        open(view)
        view.drawerView.scroll(delta: 40, phase: .momentum)
        #expect(drawer.scrolled.isEmpty)
    }

    @Test func theGlideAfterAPullThatSinksItLeavesTheListAlone() {
        let stage = stage(FakeDrawer(), frames: 20)
        defer { stage.close() }
        let controller = stage.controller
        controller.scrollTo(controller.maxScroll)
        stage.view.list.scroll(delta: 50, phase: .began)
        stage.view.list.scroll(delta: 0, phase: .ended)
        #expect(!stage.view.drawerPull.isOpen)
        stage.view.list.scroll(delta: -40, phase: .momentum)
        #expect(controller.scroll == controller.maxScroll)
        stage.view.list.scroll(delta: -40, phase: .began)
        #expect(controller.scroll == controller.maxScroll - 40, "a new gesture scrolls the list again")
    }

    private func entering(_ stage: SidebarStage, at point: CGPoint) -> NSEvent {
        NSEvent.enterExitEvent(
            with: .mouseEntered, location: point, modifierFlags: [], timestamp: 0, windowNumber: stage.window.windowNumber,
            context: nil, eventNumber: 0, trackingNumber: 0, userData: nil)!
    }

    @Test func theDrawerKeepsThePointerOffTheRowsItCovers() throws {
        let stage = stage(FakeDrawer())
        defer { stage.close() }
        let folder = FolderID()
        stage.fake.changeFolders(.create(folder, name: "Pricing", holding: [stage.fake.summaries[1].id, stage.fake.summaries[2].id]))
        stage.view.layoutSubtreeIfNeeded()
        let row = try #require(stage.view.list.rowView(.folder(folder)))
        let uncovered = row.convert(CGPoint(x: row.bounds.midX, y: row.bounds.midY), to: nil)
        row.mouseEntered(with: entering(stage, at: uncovered))
        #expect(stage.controller.hoveredRow == .folder(folder), "the row hovers while nothing covers it")
        _ = stage.view.drawerPull.fromList(30, phase: .began, listAtEnd: true)
        #expect(stage.controller.hoveredRow == nil && stage.controller.hovered == nil, "the rising drawer clears it")
        _ = stage.view.drawerPull.fromList(0, phase: .ended, listAtEnd: true)
        open(stage.view)
        let drawer = stage.view.drawerView
        let covered = drawer.convert(CGPoint(x: drawer.bounds.midX, y: drawer.bounds.midY), to: nil)
        let calls = stage.lifts.calls
        row.mouseEntered(with: entering(stage, at: covered))
        #expect(stage.controller.hoveredRow == nil && stage.controller.hovered == nil)
        #expect(stage.lifts.calls == calls, "and nothing lifts")
    }

    @Test func anOpeningThatEndsDuringTheCloseLeavesThePanelUp() {
        let view = sidebar()
        _ = view.drawerPull.fromList(200, phase: .began, listAtEnd: true)
        let opening = view.drawerMoves
        view.drawerPull.close()
        view.drawerMoveEnded(opening)
        #expect(!view.drawerPanel.isHidden, "the close still has the panel to lower")
        view.drawerMoveEnded(view.drawerMoves)
        #expect(view.drawerPanel.isHidden)
    }

    @Test func anOpenDrawerFollowsItsContentsNewHeight() {
        let drawer = FakeDrawer(height: 200)
        let view = sidebar(drawer)
        open(view)
        drawer.height = 140
        drawer.changed()
        #expect(view.drawerPull.rise == 140)
        #expect(view.drawerPanel.frame.minY == view.plateRect.minY - 140)
    }

    @Test func theContentIsLaidOutAtItsNewHeight() {
        let drawer = FakeDrawer(height: 200)
        let view = sidebar(drawer)
        #expect(drawer.laidOutAt.last == 200)
        drawer.height = 140
        drawer.changed()
        #expect(drawer.laidOutAt.last == 140, "its rows clamp their scroll to the height they will show at")
    }
}
