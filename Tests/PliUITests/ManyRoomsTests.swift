import AppKit
import PliDesign
import PliProtocol
import PliState
@testable import PliUI
import Testing

/// Any number of rooms (SPEC 11.13): each keeps its own canvas while hidden, Cmd-Shift-L walks them in the catalog's
/// order, and each hidden room's most urgent mark sits on its own segment.
@MainActor @Suite(.serialized) struct ManyRoomsTests {
    static let third = Room("third")

    static func install() {
        RoomCatalog.install(RoomCatalog.publicRooms + [RoomSpec(room: third, name: "Third", appearance: .graphite)])
    }

    @Test func threeRoomsKeepTheirOwnCanvases() throws {
        Self.install()
        defer { RoomCatalog.install(RoomCatalog.publicRooms) }
        let harness = try Harness()
        harness.manager.start()
        harness.manager.setRoom(.work)
        let w = harness.manager.openLeaf(.shell)
        harness.manager.setRoom(Self.third)
        let t = harness.manager.openLeaf(.shell)
        harness.manager.setRoom(.personal)
        let p = harness.manager.openLeaf(.shell)
        #expect(harness.manager.canvas.leaves == [p])
        harness.manager.setRoom(Self.third)
        #expect(harness.manager.canvas.leaves == [t])
        harness.manager.setRoom(.work)
        #expect(harness.manager.canvas.leaves == [w])
        #expect(harness.manager.record(for: t)?.room == Self.third)
    }

    @Test func cmdShiftLCyclesAllRooms() {
        Self.install()
        defer { RoomCatalog.install(RoomCatalog.publicRooms) }
        let stage = SidebarStage([])
        defer { stage.close() }
        var seen: [Room] = []
        for _ in 0..<3 {
            stage.controller.toggleChoice()
            seen.append(stage.host.room)
        }
        #expect(seen == [Self.third, .work, .personal])
    }

    @Test func theSwitchDrawsOneSegmentPerRoom() {
        let frame = CGRect(x: 16, y: 100, width: 228, height: 30)
        let segments = SwitchNavigator.segments(in: frame, count: 3)
        #expect(segments.count == 3)
        #expect(Set(segments.map(\.width)).count == 1, "equal widths")
        #expect(segments[0].minX == frame.minX + 3 && abs(segments[2].maxX - (frame.maxX - 3)) < 0.001)
    }

    @Test func eachHiddenRoomMarksItsOwnSegment() {
        Self.install()
        defer { RoomCatalog.install(RoomCatalog.publicRooms) }
        let stage = SidebarStage([])
        defer { stage.close() }
        stage.fake.waiting = [.work: .ring, Self.third: .filledDot]
        stage.controller.reload()
        let layer = stage.view.navigator as! SwitchNavigator
        let segments = SwitchNavigator.segments(in: stage.controller.layout.switchFrame, count: 3)
        let work = try? #require(layer.roomMarks[.work])
        let third = try? #require(layer.roomMarks[Self.third])
        #expect(work.map { !$0.isHidden && segments[0].contains($0.position) } == true)
        #expect(third.map { !$0.isHidden && segments[2].contains($0.position) } == true)
        #expect(layer.roomMarks[.personal]?.isHidden ?? true, "the room on screen carries no mark")
    }
}
