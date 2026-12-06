import Darwin
import Foundation
import Testing
import PliProtocol
import PliState

private func record(
    _ id: SessionID = SessionID(), kind: SessionKind = .claude(session: UUID()), worktree: String = "/Users/me/repo/.claude/worktrees/a",
    agent: AgentState = .idle
) -> SessionRecord {
    SessionRecord(
        id: id, kind: kind, worktree: worktree, repository: "/Users/me/repo", name: "fix the parser",
        created: Timestamp(milliseconds: 1_795_233_391_319), agent: agent)
}

private func sample() -> AppState {
    let first = record(agent: .done(seen: false))
    let second = record(kind: .shell, agent: .exited(.signal(1)))
    let third = record(agent: .blocked(.question))
    return AppState(
        favorites: [Favorite(worktree: "/Users/me/repo", repository: "/Users/me/repo")],
        room: .work,
        canvas: [third.id, first.id],
        sessions: [first, second, third])
}

/// A fresh folder under the temporary directory, removed when the test ends.
private struct Scratch: ~Copyable {
    let url: URL

    init() throws {
        url = FileManager.default.temporaryDirectory.appending(path: "pli-state-tests-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: url)
    }

    var store: StateStore { StateStore(directory: url) }

    func write(_ text: String) throws {
        try Data(text.utf8).write(to: store.file)
    }

    func names() throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: url.path).sorted()
    }
}

private let corruptionTime = Date(timeIntervalSince1970: 1_795_233_391.319)
private let corruptName = "state-corrupt-20261121T035631.319Z.json"

/// The store wrote these bytes before the state had folders.
private let fileBeforeFolders = """
    {
      "canvas" : [
        "5c0ffee0-1a2b-4c3d-8e4f-a1b2c3d4e5f6"
      ],
      "favorites" : [
        {
          "repository" : "/Users/me/atlas",
          "worktree" : "/Users/me/atlas"
        }
      ],
      "sessions" : [
        {
          "agent" : {
            "seen" : false,
            "state" : "done"
          },
          "created" : 1795233391319,
          "id" : "5c0ffee0-1a2b-4c3d-8e4f-a1b2c3d4e5f6",
          "kind" : {
            "session" : "9a8b7c6d-5e4f-4a3b-8c2d-1e0f9a8b7c6d",
            "type" : "claude"
          },
          "name" : "atlas / parser",
          "repository" : "/Users/me/atlas",
          "version" : 1,
          "worktree" : "/Users/me/atlas/.claude/worktrees/parser"
        },
        {
          "agent" : {
            "state" : "idle"
          },
          "created" : 1795233400000,
          "id" : "0b5e55ed-2b3c-4d4e-9f50-b2c3d4e5f6a7",
          "kind" : {
            "type" : "shell"
          },
          "name" : "atlas / main",
          "repository" : "/Users/me/atlas",
          "version" : 1,
          "worktree" : "/Users/me/atlas"
        }
      ],
      "sidebarView" : "leaves",
      "version" : 1
    }
    """

private let firstFolder = "f0010000-0000-0000-0000-000000000000"
private let secondFolder = "f0020000-0000-0000-0000-000000000000"

/// Folders as a file could hold them, including the ones no input could make.
private func decodeFolders(_ entries: [(id: String, members: [SessionID])]) throws -> Folders {
    let list = entries.map { entry in
        let members = entry.members.map { #""\#($0)""# }.joined(separator: ",")
        return #"{"id":"\#(entry.id)","name":"f","members":[\#(members)],"open":true}"#
    }
    return try JSONDecoder().decode(Folders.self, from: Data(("[" + list.joined(separator: ",") + "]").utf8))
}

@Suite struct SessionRecordTests {
    @Test func roundTripsWithItsVersion() throws {
        let original = record(agent: .error(seen: true))
        let data = try JSONEncoder().encode(original)
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(object["version"] as? Int == SessionRecord.version)
        #expect(SessionRecord.version == 1)
        #expect(try JSONDecoder().decode(SessionRecord.self, from: data) == original)
        let shell = record(kind: .shell)
        #expect(try JSONDecoder().decode(SessionRecord.self, from: JSONEncoder().encode(shell)) == shell)
    }

    @Test func refusesAnotherVersion() throws {
        let data = try JSONEncoder().encode(record())
        var object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        object["version"] = 2
        let changed = try JSONSerialization.data(withJSONObject: object)
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(SessionRecord.self, from: changed) }
        object["version"] = nil
        let missing = try JSONSerialization.data(withJSONObject: object)
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(SessionRecord.self, from: missing) }
    }

    @Test func keepsItsRoomAndReadsAnOlderRecordAsPersonal() throws {
        var work = record()
        work.room = .work
        #expect(try JSONDecoder().decode(SessionRecord.self, from: JSONEncoder().encode(work)).room == .work)
        #expect(record().room == .personal)
        for room in [nil, #""scraps""#, "7"] as [String?] {
            var object = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(work)) as? [String: Any])
            object["room"] = try room.map { try JSONSerialization.jsonObject(with: Data($0.utf8), options: .fragmentsAllowed) }
            let decoded = try JSONDecoder().decode(SessionRecord.self, from: JSONSerialization.data(withJSONObject: object))
            #expect(decoded.room == .personal, "\(room ?? "no room")")
            #expect(decoded.worktree == work.worktree)
        }
    }

    @Test func pathsMustBeAbsolute() {
        #expect(throws: StateError.relativePath("repo/a")) { try record(worktree: "repo/a").validate() }
        #expect(throws: StateError.relativePath("")) { try record(worktree: "").validate() }
        #expect(throws: Never.self) { try record().validate() }
    }

    @Test(arguments: [
        ("a state from a newer build", #"{"state":"compacting"}"# as String?),
        ("an exit without its status", #"{"state":"exited"}"#),
        ("no state", #"{"seen":true}"#),
        ("a string", #""working""#),
        ("a number", "5"),
        ("no agent at all", nil),
    ])
    func anAgentStateThisBuildCannotReadComesBackIdle(name: String, agent: String?) throws {
        let original = record(agent: .blocked(.question))
        var object = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(original)) as? [String: Any])
        object["agent"] = try agent.map { try JSONSerialization.jsonObject(with: Data($0.utf8), options: .fragmentsAllowed) }
        let decoded = try JSONDecoder().decode(SessionRecord.self, from: JSONSerialization.data(withJSONObject: object))
        var expected = original
        expected.agent = .idle
        #expect(decoded == expected, "\(name)")
    }
}

@Suite struct AppStateTests {
    @Test func defaultsAreEmpty() {
        let state = AppState()
        #expect(state.favorites.isEmpty)
        #expect(state.canvas.isEmpty)
        #expect(state.sessions.isEmpty)
        #expect(state.folders.isEmpty)
        #expect(state.room == .personal)
        #expect(AppState.version == 1)
    }

    @Test func readsMissingKeysAsDefaults() throws {
        let state = try JSONDecoder().decode(AppState.self, from: Data(#"{"version":1}"#.utf8))
        #expect(state == AppState())
    }

    @Test func keepsEachPaletteEntrysRecentUse() throws {
        #expect(AppState().palette.isEmpty)
        let base = sample()
        let state = AppState(
            favorites: base.favorites, room: base.room, canvas: base.canvas, sessions: base.sessions,
            palette: [
                "New Frame": PaletteUse(weight: 2.5, lastUse: Timestamp(milliseconds: 1_795_233_391_319)),
                "/Users/me/repo": PaletteUse(weight: 0.125, lastUse: Timestamp(milliseconds: 1_792_641_391_319)),
            ])
        #expect(state.palette.count == 2)
        #expect(try JSONDecoder().decode(AppState.self, from: JSONEncoder().encode(state)) == state)
    }

    @Test(arguments: [#""none""#, "[1, 2]", #"{"New Frame":{"weight":"lots"}}"#, #"{"New Frame":{"weight":1}}"#])
    func aPaletteThisBuildCannotReadComesBackEmpty(palette: String) throws {
        let text = #"{"version":1,"sidebarView":"leaves","favorites":[{"worktree":"/r","repository":"/r"}],"palette":"# + palette + "}"
        let state = try JSONDecoder().decode(AppState.self, from: Data(text.utf8))
        #expect(state.palette.isEmpty)
        #expect(state.favorites == [Favorite(worktree: "/r", repository: "/r")])
        #expect(state.room == .personal)
    }

    @Test func keepsWhichFramesTheOwnerParked() throws {
        #expect(AppState().parked.isEmpty)
        let base = sample()
        let held = base.sessions.map(\.id)
        let state = AppState(
            favorites: base.favorites, room: base.room, canvas: [], sessions: base.sessions, parked: held)
        #expect(try JSONDecoder().decode(AppState.self, from: JSONEncoder().encode(state)).parked == held)
    }

    @Test(arguments: [#""none""#, "[1, 2]", #"["not a session"]"#, "{}"])
    func aParkedListThisBuildCannotReadComesBackEmpty(parked: String) throws {
        let text = #"{"version":1,"sidebarView":"leaves","favorites":[{"worktree":"/r","repository":"/r"}],"parked":"# + parked + "}"
        let state = try JSONDecoder().decode(AppState.self, from: Data(text.utf8))
        #expect(state.parked.isEmpty)
        #expect(state.favorites == [Favorite(worktree: "/r", repository: "/r")])
    }

    @Test func keepsWhetherTheSidebarIsHidden() throws {
        #expect(!AppState().sidebarHidden)
        let state = AppState(sidebarHidden: true)
        let text = String(decoding: try JSONEncoder().encode(state), as: UTF8.self)
        #expect(text.contains(#""sidebarHidden":true"#))
        #expect(try JSONDecoder().decode(AppState.self, from: JSONEncoder().encode(state)) == state)
        #expect(try JSONDecoder().decode(AppState.self, from: JSONEncoder().encode(AppState())).sidebarHidden == false)
    }

    @Test func aFileWithoutTheSidebarFlagShowsTheSidebar() throws {
        let text = #"{"version":1,"sidebarView":"leaves","favorites":[{"worktree":"/r","repository":"/r"}]}"#
        let state = try JSONDecoder().decode(AppState.self, from: Data(text.utf8))
        #expect(!state.sidebarHidden)
        #expect(state.room == .personal)
    }

    @Test(arguments: [#""yes""#, "1", "[true]", "null", "{}"])
    func aSidebarFlagThisBuildCannotReadShowsTheSidebarAndCostsNothingElse(flag: String) throws {
        let text = #"{"version":1,"sidebarView":"leaves","favorites":[{"worktree":"/r","repository":"/r"}],"sidebarHidden":"# + flag + "}"
        let state = try JSONDecoder().decode(AppState.self, from: Data(text.utf8))
        #expect(!state.sidebarHidden)
        #expect(state.favorites == [Favorite(worktree: "/r", repository: "/r")])
        #expect(state.room == .personal)
    }

    @Test func keepsTheRoomOnScreen() throws {
        let state = AppState(room: .work)
        let text = String(decoding: try JSONEncoder().encode(state), as: UTF8.self)
        #expect(text.contains(#""room":"work""#))
        #expect(try JSONDecoder().decode(AppState.self, from: JSONEncoder().encode(state)) == state)
    }

    @Test func aFileFromBeforeRoomsOpensPersonalAndDropsWhatRoomsRemoved() throws {
        let text = #"{"version":1,"sidebarView":"scraps","repositories":["/src/atlas"],"searchFolder":"/src","favorites":[{"worktree":"/r","repository":"/r"}]}"#
        let state = try JSONDecoder().decode(AppState.self, from: Data(text.utf8))
        #expect(state.room == .personal)
        #expect(state.favorites == [Favorite(worktree: "/r", repository: "/r")])
        let written = String(decoding: try JSONEncoder().encode(state), as: UTF8.self)
        #expect(!written.contains("sidebarView") && !written.contains("repositories") && !written.contains("searchFolder"))
    }

    @Test(arguments: [#""scraps""#, "7", "[]", "{}", "null"])
    func aRoomThisBuildCannotReadOpensPersonalAndCostsNothingElse(room: String) throws {
        let text = #"{"version":1,"favorites":[{"worktree":"/r","repository":"/r"}],"room":"# + room + "}"
        let state = try JSONDecoder().decode(AppState.self, from: Data(text.utf8))
        #expect(state.room == .personal)
        #expect(state.favorites == [Favorite(worktree: "/r", repository: "/r")])
    }

    @Test func validatesItsInvariants() {
        let one = record()
        #expect(throws: Never.self) { try sample().validate() }
        #expect(throws: StateError.duplicateSession(one.id)) { try AppState(sessions: [one, one]).validate() }
        #expect(throws: StateError.unknownCanvasSession(one.id)) { try AppState(canvas: [one.id]).validate() }
        #expect(throws: StateError.duplicateCanvasSession(one.id)) { try AppState(canvas: [one.id, one.id], sessions: [one]).validate() }
        let favorite = Favorite(worktree: "/r", repository: "/r")
        #expect(throws: StateError.duplicateFavorite("/r")) { try AppState(favorites: [favorite, favorite]).validate() }
        #expect(throws: StateError.relativePath("r")) { try AppState(favorites: [Favorite(worktree: "/r", repository: "r")]).validate() }
        #expect(throws: StateError.relativePath("x")) { try AppState(sessions: [record(worktree: "x")]).validate() }
    }
}

@Suite struct StateStoreTests {
    @Test func theStateFileIsReadableByItsOwnerAlone() throws {
        let scratch = try Scratch()
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scratch.url.path)
        try scratch.store.save(sample())
        let file = scratch.url.appending(path: "state.json").path
        let mode = try FileManager.default.attributesOfItem(atPath: file)[.posixPermissions] as? Int
        #expect(mode == 0o600, "worktree paths and session ids stay private even in a folder others can list")
        try scratch.store.save(sample())
        #expect(try FileManager.default.attributesOfItem(atPath: file)[.posixPermissions] as? Int == 0o600, "and stay so after a rewrite")
    }

    @Test func savesAndLoadsEverything() throws {
        let scratch = try Scratch()
        let state = sample()
        try scratch.store.save(state)
        #expect(try scratch.store.load() == .loaded(state))
        #expect(try scratch.names() == ["state.json"])
    }

    @Test func savingAgainReplacesTheFile() throws {
        let scratch = try Scratch()
        try scratch.store.save(sample())
        var changed = sample()
        changed.room = .personal
        changed.favorites = []
        try scratch.store.save(changed)
        #expect(try scratch.store.load() == .loaded(changed))
        #expect(try scratch.names() == ["state.json"])
    }

    @Test func anAgentStateFromANewerBuildKeepsTheRestOfTheRestore() throws {
        let scratch = try Scratch()
        let state = sample()
        try scratch.store.save(state)
        let text = try String(contentsOf: scratch.store.file, encoding: .utf8)
        try #require(text.components(separatedBy: #""state" : "done""#).count == 2)
        try scratch.write(text.replacingOccurrences(of: #""state" : "done""#, with: #""state" : "compacting""#))
        var expected = state
        expected.sessions[0].agent = .idle
        #expect(try scratch.store.load(now: corruptionTime) == .loaded(expected))
        #expect(try scratch.names() == ["state.json"])
    }

    @Test func paletteUseSurvivesALoadAndASave() throws {
        let scratch = try Scratch()
        try scratch.write(#"{"version":1,"palette":{"New Frame":{"weight":2.5,"lastUse":1795233391319}}}"#)
        try scratch.store.save(try scratch.store.load(now: corruptionTime).state, now: corruptionTime)
        let object = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: scratch.store.file)) as? [String: Any])
        let palette = try #require(object["palette"] as? [String: [String: Any]])
        #expect(palette.keys.sorted() == ["New Frame"])
        #expect(palette["New Frame"]?["weight"] as? Double == 2.5)
        #expect(palette["New Frame"]?["lastUse"] as? Int64 == 1_795_233_391_319)
    }

    @Test func noFileIsAFreshStart() throws {
        let scratch = try Scratch()
        let result = try scratch.store.load()
        #expect(result == .fresh)
        #expect(result.state == AppState())
        let missingFolder = StateStore(directory: scratch.url.appending(path: "not-yet"))
        #expect(try missingFolder.load() == .fresh)
    }

    @Test func saveCreatesTheFolderPrivateToTheUser() throws {
        let scratch = try Scratch()
        let nested = StateStore(directory: scratch.url.appending(path: "a/b/pli"))
        let state = sample()
        try nested.save(state)
        #expect(try nested.load() == .loaded(state))
        let attributes = try FileManager.default.attributesOfItem(atPath: nested.directory.path)
        #expect((attributes[.posixPermissions] as? NSNumber)?.intValue == 0o700)
    }

    @Test func refusesToSaveAnInvalidState() throws {
        let scratch = try Scratch()
        let one = record()
        #expect(throws: StoreError.invalidState(.duplicateSession(one.id))) {
            try scratch.store.save(AppState(sessions: [one, one]))
        }
        #expect(try scratch.names().isEmpty)
    }

    @Test(arguments: [
        ("garbage", "not json at all"),
        ("empty", ""),
        ("wrong shape", "[1, 2, 3]"),
        ("wrong types", #"{"version":1,"favorites":"none"}"#),
        ("no version", #"{"favorites":[]}"#),
        ("bad session", #"{"version":1,"sessions":[{"version":1}]}"#),
        ("bad folder", #"{"version":1,"folders":[{"id":"f0010000-0000-0000-0000-000000000000"}]}"#),
        ("folders not a list", #"{"version":1,"folders":{}}"#),
    ])
    func corruptFilesAreMovedAsideAndReported(name: String, contents: String) throws {
        let scratch = try Scratch()
        try scratch.write(contents)
        let result = try scratch.store.load(now: corruptionTime)
        guard case .recovered(let movedTo, let problem) = result else {
            Issue.record("\(name) loaded as \(result)")
            return
        }
        guard case .undecodable(let detail) = problem else {
            Issue.record("\(name) reported \(problem)")
            return
        }
        #expect(!detail.isEmpty)
        #expect(movedTo.lastPathComponent == corruptName)
        #expect(try scratch.names() == [corruptName])
        #expect(try String(contentsOf: movedTo, encoding: .utf8) == contents)
        #expect(result.state == AppState())
    }

    @Test func aTruncatedFileIsMovedAside() throws {
        let scratch = try Scratch()
        try scratch.store.save(sample())
        let full = try Data(contentsOf: scratch.store.file)
        for cut in stride(from: 0, to: full.count - 1, by: max(1, full.count / 40)) {
            try full.prefix(cut).write(to: scratch.store.file)
            let result = try scratch.store.load(now: Date(timeIntervalSince1970: Double(cut)))
            guard case .recovered(let movedTo, _) = result else {
                Issue.record("a file cut at \(cut) of \(full.count) bytes loaded")
                continue
            }
            #expect(try Data(contentsOf: movedTo) == full.prefix(cut))
            #expect(!FileManager.default.fileExists(atPath: scratch.store.file.path))
        }
    }

    @Test func anotherVersionIsMovedAside() throws {
        let scratch = try Scratch()
        try scratch.write(#"{"version":2,"favorites":[]}"#)
        let result = try scratch.store.load(now: corruptionTime)
        #expect(result == .recovered(movedTo: scratch.url.appending(path: corruptName), problem: .unsupportedVersion(2)))
    }

    @Test func aBrokenInvariantIsMovedAside() throws {
        let scratch = try Scratch()
        let one = record()
        let broken = AppState(canvas: [one.id])
        let data = try JSONEncoder().encode(broken)
        try data.write(to: scratch.store.file)
        let result = try scratch.store.load(now: corruptionTime)
        #expect(result == .recovered(movedTo: scratch.url.appending(path: corruptName), problem: .invalid(.unknownCanvasSession(one.id))))
    }

    @Test func anOversizedFileIsMovedAsideUnread() throws {
        let scratch = try Scratch()
        #expect(FileManager.default.createFile(atPath: scratch.store.file.path, contents: nil))
        let handle = try FileHandle(forWritingTo: scratch.store.file)
        try handle.truncate(atOffset: UInt64(StateStore.maxFileBytes + 1))
        try handle.close()
        let result = try scratch.store.load(now: corruptionTime)
        #expect(result == .recovered(movedTo: scratch.url.appending(path: corruptName), problem: .tooLarge(bytes: StateStore.maxFileBytes + 1)))
    }

    @Test func aFolderInPlaceOfTheFileIsMovedAside() throws {
        let scratch = try Scratch()
        try FileManager.default.createDirectory(at: scratch.store.file, withIntermediateDirectories: false)
        let result = try scratch.store.load(now: corruptionTime)
        #expect(result == .recovered(movedTo: scratch.url.appending(path: corruptName), problem: .notAFile))
    }

    @Test func aPipeInPlaceOfTheFileDoesNotBlock() throws {
        let scratch = try Scratch()
        #expect(mkfifo(scratch.store.file.path, 0o600) == 0)
        let result = try scratch.store.load(now: corruptionTime)
        #expect(result == .recovered(movedTo: scratch.url.appending(path: corruptName), problem: .notAFile))
    }

    @Test func twoCorruptionsInTheSameMillisecondKeepBothFiles() throws {
        let scratch = try Scratch()
        try scratch.write("first")
        _ = try scratch.store.load(now: corruptionTime)
        try scratch.write("second")
        let result = try scratch.store.load(now: corruptionTime)
        let second = "state-corrupt-20261121T035631.319Z-2.json"
        guard case .recovered(let movedTo, _) = result else {
            Issue.record("loaded \(result)")
            return
        }
        #expect(movedTo.lastPathComponent == second)
        #expect(try scratch.names() == [corruptName, second].sorted())
        #expect(try String(contentsOf: scratch.url.appending(path: corruptName), encoding: .utf8) == "first")
        #expect(try String(contentsOf: movedTo, encoding: .utf8) == "second")
    }

    @Test func anUnreadableFileIsReportedAndLeftInPlace() throws {
        let scratch = try Scratch()
        try scratch.write("{}")
        #expect(chmod(scratch.store.file.path, 0) == 0)
        defer { chmod(scratch.store.file.path, 0o600) }
        #expect(throws: StoreError.read(path: scratch.store.file.path, errno: EACCES)) { try scratch.store.load() }
        #expect(try scratch.names() == ["state.json"])
    }

    @Test func theFileIsReadableJSON() throws {
        let scratch = try Scratch()
        try scratch.store.save(sample())
        let text = try String(contentsOf: scratch.store.file, encoding: .utf8)
        #expect(text.contains("\"version\" : 1"))
        #expect(text.contains("\"/Users/me/repo\""))
    }
}

@Suite struct FolderPersistenceTests {
    @Test func foldersSaveAndLoadWithTheRest() throws {
        let scratch = try Scratch()
        var state = sample()
        state.folders.apply(.create(FolderID(), name: "parser", holding: [state.sessions[2].id, state.sessions[0].id]))
        let later = FolderID()
        state.folders.apply(.create(later, name: "later", holding: []))
        state.folders.apply(.collapse(later))
        try scratch.store.save(state)
        #expect(try scratch.store.load() == .loaded(state))
        let text = try String(contentsOf: scratch.store.file, encoding: .utf8)
        #expect(text.contains(#""name" : "later""#))
        #expect(text.contains(#""open" : false"#))
    }

    @Test func aFolderKeepsItsRoomAndAFolderFromBeforeRoomsIsPersonals() throws {
        let work = Folder(id: FolderID(), name: "Close", room: .work)
        #expect(try JSONDecoder().decode(Folder.self, from: JSONEncoder().encode(work)) == work)
        let old = #"{"id":"f0010000-0000-0000-0000-000000000000","name":"f","members":[],"open":true}"#
        #expect(try JSONDecoder().decode(Folder.self, from: Data(old.utf8)).room == .personal)
    }

    @Test func aFileWrittenBeforeFoldersStillLoads() throws {
        let claude = try #require(SessionID("5c0ffee0-1a2b-4c3d-8e4f-a1b2c3d4e5f6"))
        let shell = try #require(SessionID("0b5e55ed-2b3c-4d4e-9f50-b2c3d4e5f6a7"))
        let conversation = try #require(UUID(uuidString: "9a8b7c6d-5e4f-4a3b-8c2d-1e0f9a8b7c6d"))
        let expected = AppState(
            favorites: [Favorite(worktree: "/Users/me/atlas", repository: "/Users/me/atlas")],
            canvas: [claude],
            sessions: [
                SessionRecord(
                    id: claude, kind: .claude(session: conversation), worktree: "/Users/me/atlas/.claude/worktrees/parser",
                    repository: "/Users/me/atlas", name: "atlas / parser", created: Timestamp(milliseconds: 1_795_233_391_319),
                    agent: .done(seen: false)),
                SessionRecord(
                    id: shell, kind: .shell, worktree: "/Users/me/atlas", repository: "/Users/me/atlas", name: "atlas / main",
                    created: Timestamp(milliseconds: 1_795_233_400_000)),
            ])
        let scratch = try Scratch()
        try scratch.write(fileBeforeFolders)
        let result = try scratch.store.load(now: corruptionTime)
        #expect(result == .loaded(expected))
        #expect(result.state.folders.isEmpty)
        #expect(try scratch.names() == ["state.json"])

        try scratch.store.save(result.state)
        #expect(try String(contentsOf: scratch.store.file, encoding: .utf8).contains(#""folders" : ["#))
        #expect(try scratch.store.load() == .loaded(expected))
    }

    @Test func validatesFolders() throws {
        let one = record(), two = record()
        var held = Folders()
        held.apply(.create(FolderID(), name: "f", holding: [one.id]))
        #expect(throws: Never.self) { try AppState(sessions: [one, two], folders: held).validate() }
        #expect(throws: StateError.unknownFolderSession(one.id)) { try AppState(sessions: [two], folders: held).validate() }

        let sameID = try decodeFolders([(firstFolder, [one.id]), (firstFolder, [two.id])])
        #expect(throws: StateError.duplicateFolder(sameID[0].id)) { try AppState(sessions: [one, two], folders: sameID).validate() }
        let inTwo = try decodeFolders([(firstFolder, [one.id]), (secondFolder, [two.id, one.id])])
        #expect(throws: StateError.duplicateFolderSession(one.id)) { try AppState(sessions: [one, two], folders: inTwo).validate() }
        let twice = try decodeFolders([(firstFolder, [two.id, two.id])])
        #expect(throws: StateError.duplicateFolderSession(two.id)) { try AppState(sessions: [one, two], folders: twice).validate() }
    }

    @Test func aFolderNamingAnUnknownSessionIsMovedAside() throws {
        let scratch = try Scratch()
        let gone = SessionID()
        var state = sample()
        state.folders = try decodeFolders([(firstFolder, [gone])])
        try JSONEncoder().encode(state).write(to: scratch.store.file)
        let result = try scratch.store.load(now: corruptionTime)
        #expect(result == .recovered(movedTo: scratch.url.appending(path: corruptName), problem: .invalid(.unknownFolderSession(gone))))
    }

    @Test func aClosedSessionMustLeaveItsFolderBeforeASave() throws {
        let scratch = try Scratch()
        var state = sample()
        let closed = state.sessions.removeLast()
        state.canvas.removeAll { $0 == closed.id }
        state.folders.apply(.create(FolderID(), name: "f", holding: [closed.id, state.sessions[0].id]))
        #expect(throws: StoreError.invalidState(.unknownFolderSession(closed.id))) { try scratch.store.save(state) }
        state.folders.apply(.remove(closed.id))
        try scratch.store.save(state)
        #expect(try scratch.store.load() == .loaded(state))
    }
}

private let day: Int64 = 86_400_000

private func used(_ weight: Double, daysBefore days: Double) -> PaletteUse {
    PaletteUse(weight: weight, lastUse: Timestamp(milliseconds: Timestamp(corruptionTime).milliseconds - Int64(days * Double(day))))
}

@Suite struct PaletteBoundTests {
    @Test func aSaveDropsEveryEntryWhoseWeightHasFallenUnderTheFloor() throws {
        let scratch = try Scratch()
        var state = sample()
        state.palette = [
            "today": used(1, daysBefore: 0),
            "one use, 99 days ago": used(1, daysBefore: 99),
            "one use, 100 days ago": used(1, daysBefore: 100),
            "one use, a moment past 100 days": PaletteUse(
                weight: 1, lastUse: Timestamp(milliseconds: Timestamp(corruptionTime).milliseconds - 100 * day - 1)),
            "eight uses, 129 days ago": used(8, daysBefore: 129),
            "eight uses, 131 days ago": used(8, daysBefore: 131),
            "a use ahead of the clock": used(1, daysBefore: -3),
            "the oldest time there is": PaletteUse(weight: 1e300, lastUse: Timestamp(milliseconds: .min)),
        ]
        try scratch.store.save(state, now: corruptionTime)
        let saved = try scratch.store.load().state
        #expect(saved.palette.keys.sorted() == [
            "a use ahead of the clock", "eight uses, 129 days ago", "one use, 100 days ago", "one use, 99 days ago", "today",
        ])
        #expect(saved.palette.allSatisfy { state.palette[$0.key] == $0.value })
        #expect(saved.favorites == state.favorites && saved.sessions == state.sessions)
    }

    @Test func anEntryNoRecencyCouldRestoreNeverCostsTheSave() throws {
        let scratch = try Scratch()
        var state = sample()
        state.palette = [
            "kept": used(1, daysBefore: 0),
            "never weighed": used(0, daysBefore: 0),
            "negative": used(-1, daysBefore: 0),
            "not a number": used(.nan, daysBefore: 0),
            "infinite": used(.infinity, daysBefore: 0),
        ]
        try scratch.store.save(state, now: corruptionTime)
        #expect(try scratch.store.load().state.palette == ["kept": used(1, daysBefore: 0)])
    }

    @Test func aSaveKeepsOnlyTheHeaviestEntries() throws {
        let scratch = try Scratch()
        var state = sample()
        let recent = PaletteUse.limit + 88
        for minutes in 0 ..< recent {
            state.palette["used \(minutes) minutes ago"] = used(1, daysBefore: Double(minutes) / 1440)
        }
        state.palette["heavy, 60 days ago"] = used(100, daysBefore: 60)
        state.palette["light, 50 days ago"] = used(1, daysBefore: 50)
        try scratch.store.save(state, now: corruptionTime)
        let kept = try scratch.store.load().state.palette
        #expect(kept.count == PaletteUse.limit)
        #expect(Set(kept.keys) == Set(["heavy, 60 days ago"] + (0 ..< PaletteUse.limit - 1).map { "used \($0) minutes ago" }))
    }

    @Test func yearsOfDistinctTargetsNeverStopTheSave() throws {
        let scratch = try Scratch()
        var state = sample()
        for n in 0 ..< 40_000 {
            state.palette["/Users/me/src/pli/.claude/worktrees/effort-\(n)"] = used(1, daysBefore: Double(n % 1826 + 1))
        }
        try scratch.store.save(state, now: corruptionTime)
        let saved = try scratch.store.load().state
        #expect(saved.favorites == state.favorites && saved.sessions == state.sessions)
        #expect(saved.palette.count == PaletteUse.limit)
        #expect(saved.palette.values.allSatisfy { $0.weight(at: Timestamp(corruptionTime)) >= PaletteUse.floor })
    }

    @Test func aPaletteTooLargeForTheFileIsLeftOutOfTheSave() throws {
        let scratch = try Scratch()
        var state = sample()
        let wide = String(repeating: "a", count: 1 << 20)
        for n in 0 ..< 5 {
            state.palette["\(n) " + wide] = used(1, daysBefore: 0)
        }
        try scratch.store.save(state, now: corruptionTime)
        var expected = state
        expected.palette = [:]
        #expect(try scratch.store.load() == .loaded(expected))

        state.sessions[0].name = String(repeating: "b", count: StateStore.maxFileBytes)
        let error = #expect(throws: StoreError.self) { try scratch.store.save(state, now: corruptionTime) }
        guard case .tooLarge(let bytes)? = error else {
            Issue.record("saved, or failed with \(String(describing: error))")
            return
        }
        #expect(bytes > StateStore.maxFileBytes && bytes < StateStore.maxFileBytes + (1 << 20), "the state without its palette")
    }
}
