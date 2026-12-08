import Foundation
import PliProtocol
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
        #expect(try decode(json).room == .personal, "a file from before kept rooms reads an unknown room as Personal")
        #expect(try decode(json, aliases: ["old-work": "nowhere"]).room == .personal)
        let stamped = #"{"version":1,"format":2,"room":"old-work","sessions":[]}"#
        #expect(try decode(stamped).room == Room("old-work"), "a file this build wrote keeps the room as it was written")
        #expect(try decode(stamped, aliases: ["old-work": "nowhere"]).room == Room("nowhere"))
    }

    /// The file without its format stamp, as every build through 0.5.1 wrote it.
    private func unstamped(_ state: AppState) throws -> Data {
        var object = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(state)) as? [String: Any])
        object["format"] = nil
        return try JSONSerialization.data(withJSONObject: object)
    }

    @Test func aFileFromBeforeKeptRoomsReadsEveryUnknownRoomAsPersonal() throws {
        let old = Room("old-work")
        let frame = SessionRecord(
            id: SessionID(), kind: .shell, worktree: "/src/atlas", repository: "/src/atlas", name: "atlas", created: .now(),
            room: old)
        var folders = Folders()
        let folder = FolderID()
        folders.apply(.create(folder, name: "Pricing", holding: [frame.id]))
        folders.place(folder, in: old)
        let state = AppState(room: old, sessions: [frame], folders: folders, roomNames: [old: "Old", .work: "Studio"])
        let read = try JSONDecoder().decode(AppState.self, from: unstamped(state))
        #expect(read.room == .personal)
        #expect(read.sessions.map(\.room) == [.personal])
        #expect(read.folders[id: folder]?.room == .personal)
        #expect(read.roomNames == [.work: "Studio"])
    }

    @Test func aSavedFileIsStampedSoItKeepsRoomsThisBuildDoesNotOffer() throws {
        let elsewhere = Room("elsewhere")
        let frame = SessionRecord(
            id: SessionID(), kind: .shell, worktree: "/src/atlas", repository: "/src/atlas", name: "atlas", created: .now(),
            room: elsewhere)
        let data = try JSONEncoder().encode(AppState(room: elsewhere, sessions: [frame], roomNames: [elsewhere: "There"]))
        #expect(String(decoding: data, as: UTF8.self).contains(#""format":2"#))
        let read = try JSONDecoder().decode(AppState.self, from: data)
        #expect(read.room == elsewhere && read.sessions.map(\.room) == [elsewhere] && read.roomNames == [elsewhere: "There"])
    }

    @Test func roomNamesRoundTripAndAFileWithoutThemHasNone() throws {
        let state = AppState(roomNames: [.work: "Studio"])
        let back = try JSONDecoder().decode(AppState.self, from: JSONEncoder().encode(state))
        #expect(back.roomNames == [.work: "Studio"])
        #expect(try decode(#"{"version":1}"#).roomNames.isEmpty)
        #expect(Room.work.id == "work" && Room.personal.id == "personal")
    }

    @Test func workLogsInThroughTheFolderTheSettingNames() throws {
        let suite = "pli.rooms.test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(Room.workLoginFolder(defaults) == ".claude-work")
        defaults.set(".claude-studio", forKey: Room.workLoginFolderKey)
        #expect(Room.workLoginFolder(defaults) == ".claude-studio")
        defaults.set("  ", forKey: Room.workLoginFolderKey)
        #expect(Room.workLoginFolder(defaults) == ".claude-work", "a blank setting keeps the default")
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

    @Test func anUnknownRoomIdDecodesAsItself() throws {
        let state = try decode(#"{"version":1,"format":2,"room":"elsewhere"}"#)
        #expect(state.room == Room("elsewhere"))
        #expect(try decode(#"{"version":1,"room":"old-work"}"#, aliases: ["old-work": "work"]).room == .work)
    }

    @Test func aRoomCodesAsItsId() throws {
        let data = try JSONEncoder().encode([Room("elsewhere")])
        #expect(String(decoding: data, as: UTF8.self) == #"["elsewhere"]"#)
    }
}
