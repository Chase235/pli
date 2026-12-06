import Foundation
@testable import PliState
import Testing

/// Rooms carry no one's names (SPEC 11.13): Work and Personal until the owner renames them, a login folder for Work
/// that a setting chooses, and room values an earlier build saved under other names read through an alias map the
/// owner keeps in his own settings, never in the code.
@Suite struct RoomNamesTests {
    private func decode(_ json: String, aliases: [String: String]? = nil) throws -> AppState {
        let decoder = JSONDecoder()
        if let aliases { decoder.userInfo[.roomAliases] = aliases }
        return try decoder.decode(AppState.self, from: Data(json.utf8))
    }

    @Test func aRoomSavedUnderAnotherNameReadsThroughTheAliases() throws {
        let json = #"{"version":1,"room":"old-work","sessions":[]}"#
        #expect(try decode(json, aliases: ["old-work": "work"]).room == .work)
        #expect(try decode(json).room == .personal, "without an alias an unknown room opens Personal, as before")
        #expect(try decode(json, aliases: ["old-work": "nowhere"]).room == .personal)
    }

    @Test func roomNamesRoundTripAndAFileWithoutThemHasNone() throws {
        let state = AppState(roomNames: [.work: "Studio"])
        let back = try JSONDecoder().decode(AppState.self, from: JSONEncoder().encode(state))
        #expect(back.roomNames == [.work: "Studio"])
        #expect(try decode(#"{"version":1}"#).roomNames.isEmpty)
        #expect(Room.work.name == "Work" && Room.personal.name == "Personal")
    }

    @Test func workLogsInThroughTheFolderTheSettingNames() throws {
        let suite = "pli.rooms.test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(Room.personal.loginFolder(defaults) == nil, "Personal is Claude Code's own ~/.claude")
        #expect(Room.work.loginFolder(defaults) == ".claude-work")
        defaults.set(".claude-studio", forKey: Room.workLoginFolderKey)
        #expect(Room.work.loginFolder(defaults) == ".claude-studio")
        defaults.set("  ", forKey: Room.workLoginFolderKey)
        #expect(Room.work.loginFolder(defaults) == ".claude-work", "a blank setting keeps the default")
    }

    @Test func theStoreReadsTheAliasesItIsGiven() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "pli-rooms-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try Data(#"{"version":1,"room":"old-work"}"#.utf8).write(to: folder.appending(path: "state.json"))
        guard case .loaded(let state) = try StateStore(directory: folder, roomAliases: ["old-work": "work"]).load() else {
            Issue.record("the file did not load")
            return
        }
        #expect(state.room == .work)
    }
}
