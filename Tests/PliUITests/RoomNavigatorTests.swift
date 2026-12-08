import AppKit
import PliDesign
import PliProtocol
import PliState
@testable import PliUI
import Testing

/// The sidebar asks a room navigator how rooms are shown (SPEC 11.13): the header above the frames, what a click
/// there chooses, and what the plate does. The default is the switch, and the plate opens Settings.
@MainActor @Suite struct RoomNavigatorTests {
    final class TestNavigator: RoomNavigator {
        var plates = 0
        var dismissed = 0
        var detached = 0
        weak var sidebar: PliUI.SidebarView?
        func headerHeight(width: CGFloat) -> CGFloat { 40 }
        func layoutHeader(in frame: CGRect, drawing: SidebarDrawing, into layer: CALayer) {}
        func room(at point: CGPoint, in frame: CGRect) -> Room? { nil }
        func renameFrame(for room: Room, in frame: CGRect) -> CGRect? { nil }
        func plateActivated() { plates += 1 }
        func dismiss() { dismissed += 1 }
        func attach(to sidebar: PliUI.SidebarView) { self.sidebar = sidebar }
        func detach() { detached += 1 }
    }

    @Test func aNavigatorThatDoesNotRenameTurnsRenameRoomOff() {
        let stage = SidebarStage([])
        defer { stage.close() }
        #expect(stage.controller.canRenameRoom, "the switch renames on its segment")
        stage.view.navigator = TestNavigator()
        #expect(!stage.controller.canRenameRoom)
        stage.controller.renameRoom()
        #expect(stage.controller.renaming == nil, "nothing opens where the navigator draws no name")
    }

    @Test func replacingTheNavigatorTakesTheOldHeaderAway() {
        let stage = SidebarStage([])
        defer { stage.close() }
        let switcher = stage.view.navigator as! SwitchNavigator
        #expect(switcher.currentSegment.superlayer != nil)
        let first = TestNavigator()
        stage.view.navigator = first
        #expect(switcher.currentSegment.superlayer == nil, "the switch's layers leave with it")
        stage.view.navigator = TestNavigator()
        #expect(first.detached == 1)
    }

    @Test func whatTakesTheSidebarAwayDismissesTheNavigator() {
        let stage = SidebarStage([])
        defer { stage.close() }
        for id in [CommandID.toggleSidebar, .settings, .commandPalette] {
            stage.registry.register(Command(id, title: id.rawValue, group: .sidebar) {})
        }
        let navigator = TestNavigator()
        stage.view.navigator = navigator
        for id in [CommandID.toggleSidebar, .settings, .commandPalette] { stage.registry.perform(id) }
        #expect(navigator.dismissed == 3)
    }

    @Test func theDefaultNavigatorIsTheSwitch() {
        let stage = SidebarStage([])
        defer { stage.close() }
        var opened = 0
        stage.registry.register(Command(.settings, title: "Settings…", group: .settings) { opened += 1 })
        #expect(stage.view.navigator is SwitchNavigator)
        #expect(stage.view.navigator.headerHeight(width: 260) == Metrics.ViewSwitch.height)
        stage.view.wordmarkButton.onActivate?()
        #expect(opened == 1, "the switch leaves the plate to Settings")
    }

    @Test func aNavigatorsHeaderHeightMovesTheList() throws {
        let stage = SidebarStage(frames())
        defer { stage.close() }
        let before = try #require(stage.controller.layout.frames[stage.controller.layout.order.last!]).minY
        stage.view.navigator = TestNavigator()
        let after = try #require(stage.controller.layout.frames[stage.controller.layout.order.last!]).minY
        #expect(after - before == 40 - Metrics.ViewSwitch.height)
        #expect(stage.controller.layout.headerFrame.height == 40)
    }

    @Test func thePlateAsksTheNavigator() {
        let stage = SidebarStage([])
        defer { stage.close() }
        let navigator = TestNavigator()
        stage.view.navigator = navigator
        stage.view.wordmarkButton.onActivate?()
        #expect(navigator.plates == 1 && navigator.sidebar === stage.view)
    }

    @Test func aClickInAHeaderWithNoRoomChoosesNothing() {
        let stage = SidebarStage([])
        defer { stage.close() }
        stage.view.navigator = TestNavigator()
        let frame = stage.controller.layout.headerFrame
        let point = CGPoint(x: frame.midX, y: frame.midY + stage.controller.clip.minY - stage.controller.scroll)
        #expect(stage.controller.target(at: point) == nil)
    }

    private func frames() -> [SessionSummary] {
        (1...3).map { n in
            SessionSummary(
                id: SessionID(), number: n, repository: "atlas", worktree: "w\(n)", isOnCanvas: true, isActive: n == 1, mark: .smallDimDot,
                folder: nil, creationOrder: n)
        }
    }
}
