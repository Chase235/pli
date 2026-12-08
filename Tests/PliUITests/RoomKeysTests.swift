import AppKit
import PliState
@testable import PliUI
import Testing

@MainActor @Suite struct RoomKeysTests {
    private let option: NSEvent.ModifierFlags = [.command, .option]

    @Test func eachRoomTakesCmdOptionAndItsNumberInTheSwitchesOrder() {
        let rooms = CommandCatalog.all.filter { $0.group == .rooms }
        #expect(rooms.map(\.id) == [.selectRoom(1), .selectRoom(2)])
        #expect(rooms.map(\.title) == ["Work", "Personal"])
        #expect(rooms.map(\.shortcut) == [KeyEquivalent("1", option), KeyEquivalent("2", option)])
    }

    @Test func theRoomKeysSitInTheViewMenuAfterTheSidebarsCommands() {
        #expect(MenuGroup.rooms.menu == .view)
        #expect(MenuGroup.sidebar.section < MenuGroup.rooms.section && MenuGroup.rooms.section < MenuGroup.fontSize.section)
    }

    @Test func aRoomsKeyShowsItsRoom() {
        let stage = SidebarStage([])
        defer { stage.close() }
        #expect(stage.registry.command(.selectRoom(1))?.shortcut == KeyEquivalent("1", option))
        #expect(stage.registry.perform(.selectRoom(1)))
        #expect(stage.fake.room == .work)
        #expect(stage.registry.perform(.selectRoom(2)))
        #expect(stage.fake.room == .personal)
    }

    @Test func aRoomsKeyWorksWithTheSidebarHidden() {
        let stage = SidebarStage([])
        defer { stage.close() }
        stage.fake.sidebarHidden = true
        #expect(stage.registry.isEnabled(.selectRoom(1)), "the canvas is the room, so the key stays")
        #expect(stage.registry.perform(.selectRoom(1)))
        #expect(stage.fake.room == .work)
    }

    @Test func aRenamedRoomsCommandTakesItsNewName() {
        let stage = SidebarStage([])
        defer { stage.close() }
        #expect(stage.registry.command(.selectRoom(1))?.title == "Work")
        stage.controller.beginRename(room: .work)
        stage.controller.commitRename("Studio")
        #expect(stage.registry.command(.selectRoom(1))?.title == "Studio")
        #expect(stage.registry.command(.selectRoom(2))?.title == "Personal")
        #expect(stage.registry.commands.map(\.id).filter { $0 == .selectRoom(1) }.count == 1, "the new title takes the old one's place")
    }
}
