import AppKit
import PliDesign
import PliState
@testable import PliUI
import Testing

/// Renaming a room (SPEC 11.13): a double-click on its segment, or Rename Room, opens an editor over the segment; Return
/// keeps the name, an empty name restores the room's own, and the switch and the usage card show it.
@MainActor @Suite struct RoomRenameTests {
    private func editor(_ stage: SidebarStage) -> NSTextField? {
        stage.view.list.subviews.compactMap { $0 as? NSTextField }.first
    }

    @Test func aDoubleClickOnASegmentOpensTheEditorWithTheRoomsName() {
        let stage = SidebarStage([])
        defer { stage.close() }
        stage.controller.click(.segment(.work), clicks: 1)
        #expect(stage.controller.renaming == nil, "one click only switches")
        stage.controller.click(.segment(.work), clicks: 2)
        #expect(stage.controller.renaming == .room(.work))
        #expect(editor(stage)?.stringValue == "Work")
    }

    @Test func returnKeepsTheNameTrimmedAndTheSwitchShowsIt() throws {
        let stage = SidebarStage([])
        defer { stage.close() }
        stage.controller.beginRename(room: .work)
        stage.controller.commitRename("  Studio  ")
        #expect(stage.fake.roomName(.work) == "Studio")
        #expect(stage.controller.drawing.roomNames[.work] == "Studio")
        #expect(stage.controller.renaming == nil && editor(stage) == nil)
    }

    @Test func anEmptyNameRestoresTheRoomsOwnAndALongOneStopsAtTwenty() {
        let stage = SidebarStage([])
        defer { stage.close() }
        stage.controller.beginRename(room: .personal)
        stage.controller.commitRename("Weekend projects and other things")
        #expect(stage.fake.roomName(.personal) == "Weekend projects and")
        stage.controller.beginRename(room: .personal)
        stage.controller.commitRename("   ")
        #expect(stage.fake.roomName(.personal) == "Personal")
    }

    @Test func escapeLeavesTheNameAlone() {
        let stage = SidebarStage([])
        defer { stage.close() }
        stage.controller.beginRename(room: .work)
        stage.controller.cancelRename()
        #expect(stage.fake.roomName(.work) == "Work" && stage.controller.renaming == nil)
    }

    @Test func renameRoomInThePaletteNamesTheRoomOnScreen() {
        let stage = SidebarStage([])
        defer { stage.close() }
        #expect(stage.registry.commands.contains { $0.id == .renameRoom && $0.title == "Rename Room" })
        stage.registry.perform(.renameRoom)
        #expect(stage.controller.renaming == .room(stage.host.room))
    }
}
