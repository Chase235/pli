import AppKit
import PliDesign
import PliProtocol
@testable import PliUI
import Testing

@MainActor @Suite struct SidebarCaptureTests {
    /// Writes each scene for a person to look at when PLI_RENDER_PNG_DIR names a folder.
    @Test(arguments: SidebarScene.allCases, Appearance.allCases)
    func everySceneRendersInBothPalettes(scene: SidebarScene, appearance: Appearance) throws {
        let image = try SidebarCapture.render(scene, appearance: appearance)
        #expect(image.width == Int((SidebarCapture.size.width + 20) * 2))
        if let folder = ProcessInfo.processInfo.environment["PLI_RENDER_PNG_DIR"] {
            #expect(SidebarCapture.write(image, to: URL(fileURLWithPath: folder).appending(path: "\(scene.rawValue)-\(appearance).png")))
        }
    }

    /// The scene that shows the defect fixed: frame 3 is active and its row has not moved from third.
    @Test func theThirdActiveSceneKeepsItsRowsWhereTheyWereAndLightsTheThirdFrame() throws {
        let stage = SidebarCapture.stage(.thirdActive, appearance: .graphite, scale: 2, size: SidebarCapture.size)
        let controller = try #require(stage.view.controller)
        let ids = stage.host.summaries.map(\.id)
        let order = controller.listRows.compactMap { row -> SessionID? in
            if case .frame(let id) = row.id { id } else { nil }
        }
        #expect(order == [ids[1], ids[2], ids[3], ids[0]], "the open folder's members in their order, then the loose frame")
        #expect(order.first != ids[2], "the active frame is not first in the list")
        let active = try #require(stage.host.sessionsModel.active)
        #expect(active.id == ids[2] && active.number == 1)
        let first = try #require(stage.host.sessionsModel[ids[0]])
        #expect(first.number == 3, "the frame that was first now answers to Cmd-3")
        let tokens = AppearanceTokens.graphite
        for id in order {
            let layer = try #require(stage.view.listLayer.rowLayer(.frame(id)))
            let lit = (layer.sublayers ?? []).contains { $0.backgroundColor == tokens[.surfaceRaised] && !$0.isHidden }
            #expect(lit == (id == ids[2]), "only the active frame's row is lit")
        }
    }

    /// A capture draws layers, so the field is drawn as a stand-in that must sit where the live field does.
    @Test(arguments: Appearance.allCases)
    func theRenameSceneDrawsTheEditorOnLineOneOfTheThirdFramesRow(_ appearance: Appearance) throws {
        let stage = SidebarCapture.stage(.frameRenameEditing, appearance: appearance, scale: 2, size: SidebarCapture.size)
        let controller = try #require(stage.view.controller)
        let id = stage.host.summaries[2].id
        #expect(controller.renaming == .frame(id))
        let standIn = try #require(stage.view.listLayer.sublayers?.compactMap { $0 as? EditorStandIn }.first)
        let row = try #require(controller.rect(of: .frame(id)))
        let middle = stage.view.listLayer.frame.minY + standIn.frame.midY
        #expect(abs(middle - (row.minY - controller.scroll + Metrics.Sidebar.firstLine)) < 0.5, "on line one, in card coordinates")
        #expect(standIn.frame == SidebarListView.editorFrame(.frame(id), in: controller))
        #expect(standIn.backgroundColor == appearance.tokens[.surfaceRaised])
        let layer = try #require(stage.view.listLayer.rowLayer(.frame(id)))
        #expect(shownTexts(layer).contains("3") && !shownTexts(layer).contains("cache-eviction"), "the number stays and the name is the field's")
    }

    @Test func theRenamedSceneGivesTheThirdFrameItsNameAndTheFourthOneTooLongForItsRow() throws {
        let stage = SidebarCapture.stage(.frameRenamed, appearance: .graphite, scale: 2, size: SidebarCapture.size)
        let summaries = stage.host.summaries
        #expect(stage.host.sessionsModel[summaries[2].id]?.worktree == SidebarCapture.renamedFrame)
        let fourth = try #require(stage.view.listLayer.rowLayer(.frame(summaries[3].id)))
        #expect(shownTexts(fourth).contains(SidebarCapture.longFrameName))
        let width = SidebarText.width(SidebarCapture.longFrameName, font: Fonts.name)
        let room = try #require(stage.view.controller?.rect(of: .frame(summaries[3].id))).width - 2 * 24 - Metrics.Mark.diameter
        #expect(width > room, "the name is wider than its row, so it truncates")
    }

    @Test func theRowHoverSceneHoldsOneBandOnAFrameThatIsNotActive() throws {
        let stage = SidebarCapture.stage(.rowHover, appearance: .day, scale: 2, size: SidebarCapture.size)
        let controller = try #require(stage.view.controller)
        let hovered = try #require(controller.hoveredRow)
        guard case .frame(let id) = hovered else {
            Issue.record("a frame row is hovered")
            return
        }
        #expect(stage.host.sessionsModel[id]?.isActive == false)
        let tokens = AppearanceTokens.day
        let bands = stage.host.summaries.filter { item in
            (stage.view.listLayer.rowLayer(.frame(item.id))?.sublayers ?? []).contains { $0.backgroundColor == tokens[.rowHover] && !$0.isHidden }
        }
        #expect(bands.map(\.id) == [id])
    }

    @Test func theWaitingSceneRingsTheHiddenRoomsSegmentAndNotTheShownOne() throws {
        let stage = SidebarCapture.stage(.otherRoomWaiting, appearance: .graphite, scale: 2, size: SidebarCapture.size)
        let controller = try #require(stage.view.controller)
        #expect(controller.choice == .personal)
        let mark = try #require((stage.view.navigator as! SwitchNavigator).roomMarks[.work])
        #expect(!mark.isHidden && mark.mark == .ring)
        let work = SwitchNavigator.segment(.work, in: controller.layout.switchFrame)
        #expect(abs(mark.position.x - (work.maxX - Metrics.ViewSwitch.markInset - Metrics.Mark.diameter / 2)) < 0.001)
        #expect(abs(mark.position.y - work.midY) < 0.001)
        let rest = SidebarCapture.stage(.frames, appearance: .graphite, scale: 2, size: SidebarCapture.size)
        #expect((rest.view.navigator as! SwitchNavigator).roomMarks[.work]?.isHidden ?? true, "nothing waits in Work, so its segment holds only its name")
    }

    @Test(arguments: Appearance.allCases)
    func theWordmarkHoverSceneHoldsTheOppositeAccentTextOnThePlate(_ appearance: Appearance) throws {
        let stage = SidebarCapture.stage(.wordmarkHover, appearance: appearance, scale: 2, size: SidebarCapture.size)
        let opposite = appearance.opposite.tokens
        #expect(stage.view.plate.isHighlighted)
        #expect(stage.view.wordmark.fillColor == opposite[.accentText])
        #expect(stage.view.plate.foot.fillColor == opposite[.surface])
        let rest = SidebarCapture.stage(.frames, appearance: appearance, scale: 2, size: SidebarCapture.size)
        #expect(!rest.view.plate.isHighlighted && rest.view.wordmark.fillColor == opposite[.text])
    }

    @Test(arguments: Appearance.allCases)
    func aCaptureSnapsThePlateToItsOwnScaleNotTheScreens(_ appearance: Appearance) throws {
        for scale: CGFloat in [1, 2, 3] {
            let stage = SidebarCapture.stage(.frames, appearance: appearance, scale: scale, size: CGSize(width: 263, height: 811))
            let top = stage.view.plate.frame.minY * scale
            #expect(abs(top - top.rounded()) < 1e-9, "the top edge lies on a device pixel at \(scale)x")
        }
    }
}
