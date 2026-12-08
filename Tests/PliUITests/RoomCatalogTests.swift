import Foundation
import PliDesign
import PliProtocol
import PliState
@testable import PliUI
import Testing

/// The room catalog (SPEC 11.13): which rooms a build offers, in order, with each one's name, palette and launch
/// environment. The public catalog is Work, then Personal.
@MainActor @Suite(.serialized) struct RoomCatalogTests {
    static func spec(_ id: String, environment: [String: String?] = [:]) -> RoomSpec {
        RoomSpec(room: Room(id), name: id.uppercased(), appearance: .graphite, environment: { _ in environment })
    }

    @Test func thePublicCatalogIsWorkThenPersonal() {
        let rooms = RoomCatalog.rooms
        #expect(rooms.map(\.room) == [.work, .personal])
        #expect(rooms.map(\.name) == ["Work", "Personal"])
        #expect(rooms.map(\.appearance) == [.day, .graphite])
        #expect(RoomCatalog.first == .work)
    }

    @Test func nextCyclesInCatalogOrder() {
        RoomCatalog.install([Self.spec("a"), Self.spec("b"), Self.spec("c")])
        defer { RoomCatalog.install(RoomCatalog.publicRooms) }
        #expect(RoomCatalog.next(after: Room("a")) == Room("b"))
        #expect(RoomCatalog.next(after: Room("c")) == Room("a"))
        #expect(RoomCatalog.next(after: Room("elsewhere")) == Room("a"), "a room outside the catalog moves to its first")
    }

    @Test func aRoomTheCatalogDoesNotHoldHasNoSpec() {
        #expect(RoomCatalog.spec(Room("elsewhere")) == nil)
        #expect(RoomCatalog.name(of: Room("elsewhere")) == "elsewhere")
        #expect(RoomCatalog.name(of: .work) == "Work")
    }

    @Test func theLaunchEnvironmentComesFromTheRoomsSpec() {
        RoomCatalog.install([Self.spec("a", environment: ["X": "1", "CLAUDE_CONFIG_DIR": nil])])
        defer { RoomCatalog.install(RoomCatalog.publicRooms) }
        let environment = LaunchPlan.environment(
            base: ["CLAUDE_CONFIG_DIR": "/elsewhere", "PATH": "/bin"], runtime: (try! RuntimeDirectory(temporaryDirectory: "/tmp")),
            locale: "en_US", room: Room("a"), home: "/Users/me")
        #expect(environment["X"] == "1")
        #expect(environment["CLAUDE_CONFIG_DIR"] == nil)
        #expect(environment["PATH"] == "/bin")
    }

    @Test func workAndPersonalLaunchAsBefore() {
        let work = LaunchPlan.environment(
            base: [:], runtime: (try! RuntimeDirectory(temporaryDirectory: "/tmp")), locale: "en_US", room: .work, home: "/Users/me")
        let personal = LaunchPlan.environment(
            base: ["CLAUDE_CONFIG_DIR": "/x"], runtime: (try! RuntimeDirectory(temporaryDirectory: "/tmp")), locale: "en_US", room: .personal,
            home: "/Users/me")
        #expect(work["CLAUDE_CONFIG_DIR"]?.hasPrefix("/Users/me/.claude") == true)
        #expect(personal["CLAUDE_CONFIG_DIR"] == nil)
    }
}
