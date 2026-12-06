import Foundation
import Testing
import PliProtocol
import PliState

private func session(_ digit: UInt8) -> SessionID {
    SessionID(UUID(uuid: (digit, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)))
}

private func folderID(_ digit: UInt8) -> FolderID {
    FolderID(UUID(uuid: (0xF0, digit, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)))
}

private let a = session(1), b = session(2), c = session(3), d = session(4)
private let work = folderID(1), docs = folderID(2), spare = folderID(3)

private func folder(_ id: FolderID, _ name: String, _ members: [SessionID], open: Bool = true) -> Folder {
    Folder(id: id, name: name, members: members, isOpen: open)
}

private func create(_ id: FolderID, _ name: String, _ members: [SessionID] = []) -> FolderInput {
    .create(id, name: name, holding: members)
}

private func folders(after steps: [FolderInput]) -> [Folder] {
    var folders = Folders()
    for step in steps {
        folders.apply(step)
    }
    return Array(folders)
}

struct FolderRow: Sendable, CustomTestStringConvertible {
    let name: String
    let steps: [FolderInput]
    let expected: [Folder]
    var testDescription: String { name }
}

private let createRows: [FolderRow] = [
    FolderRow(name: "no folders at first", steps: [], expected: []),
    FolderRow(name: "a new folder holds its sessions in the order given", steps: [create(work, "work", [b, a])], expected: [folder(work, "work", [b, a])]),
    FolderRow(name: "a new folder may be empty", steps: [create(work, "work")], expected: [folder(work, "work", [])]),
    FolderRow(name: "a session listed twice joins once", steps: [create(work, "work", [a, b, a])], expected: [folder(work, "work", [a, b])]),
    FolderRow(
        name: "folders keep the order made", steps: [create(spare, "spare"), create(work, "work"), create(docs, "docs")],
        expected: [folder(spare, "spare", []), folder(work, "work", []), folder(docs, "docs", [])]),
    FolderRow(name: "an id in use makes no second folder", steps: [create(work, "work", [a]), create(work, "again", [b])], expected: [folder(work, "work", [a])]),
    FolderRow(
        name: "a new folder takes its sessions out of any other", steps: [create(work, "work", [a, b]), create(docs, "docs", [b, c])],
        expected: [folder(work, "work", [a]), folder(docs, "docs", [b, c])]),
    FolderRow(
        name: "a folder a new one empties stays", steps: [create(work, "work", [a]), create(docs, "docs", [a])],
        expected: [folder(work, "work", []), folder(docs, "docs", [a])]),
    FolderRow(name: "two folders may share a name", steps: [create(work, "same"), create(docs, "same")], expected: [folder(work, "same", []), folder(docs, "same", [])]),
]

private let moveRows: [FolderRow] = [
    FolderRow(name: "a moved session joins the end", steps: [create(work, "work", [a]), .move(b, to: work)], expected: [folder(work, "work", [a, b])]),
    FolderRow(
        name: "a move takes the session out of its other folder", steps: [create(work, "work", [a, b]), create(docs, "docs", [c]), .move(a, to: docs)],
        expected: [folder(work, "work", [b]), folder(docs, "docs", [c, a])]),
    FolderRow(name: "a move into its own folder keeps its place", steps: [create(work, "work", [a, b]), .move(a, to: work)], expected: [folder(work, "work", [a, b])]),
    FolderRow(name: "a move into a missing folder changes nothing", steps: [create(work, "work", [a]), .move(a, to: docs)], expected: [folder(work, "work", [a])]),
    FolderRow(
        name: "a folder a move empties stays", steps: [create(work, "work", [a]), create(docs, "docs"), .move(a, to: docs)],
        expected: [folder(work, "work", []), folder(docs, "docs", [a])]),
    FolderRow(
        name: "a move into a collapsed folder keeps it collapsed", steps: [create(work, "work"), .collapse(work), .move(a, to: work)],
        expected: [folder(work, "work", [a], open: false)]),
]

private let removeRows: [FolderRow] = [
    FolderRow(name: "a closed session leaves its folder", steps: [create(work, "work", [a, b]), .remove(a)], expected: [folder(work, "work", [b])]),
    FolderRow(name: "a folder its last session leaves stays", steps: [create(work, "work", [a]), .remove(a)], expected: [folder(work, "work", [])]),
    FolderRow(name: "a loose session leaves no folder", steps: [create(work, "work", [a]), .remove(b)], expected: [folder(work, "work", [a])]),
    FolderRow(name: "a session that left can join again", steps: [create(work, "work", [a, b]), .remove(a), .move(a, to: work)], expected: [folder(work, "work", [b, a])]),
]

private let renameAndOpenRows: [FolderRow] = [
    FolderRow(
        name: "a rename keeps the id, the members and the place", steps: [create(work, "work", [a]), create(docs, "docs", [b]), .rename(work, to: "atlas")],
        expected: [folder(work, "atlas", [a]), folder(docs, "docs", [b])]),
    FolderRow(name: "renaming a missing folder changes nothing", steps: [create(work, "work"), .rename(docs, to: "atlas")], expected: [folder(work, "work", [])]),
    FolderRow(name: "a collapsed folder is closed", steps: [create(work, "work", [a]), .collapse(work)], expected: [folder(work, "work", [a], open: false)]),
    FolderRow(name: "an expanded folder is open again", steps: [create(work, "work", [a]), .collapse(work), .expand(work)], expected: [folder(work, "work", [a])]),
    FolderRow(name: "collapsing a missing folder changes nothing", steps: [create(work, "work"), .collapse(docs)], expected: [folder(work, "work", [])]),
    FolderRow(
        name: "each folder keeps its own open state", steps: [create(work, "work"), create(docs, "docs"), .collapse(docs)],
        expected: [folder(work, "work", []), folder(docs, "docs", [], open: false)]),
]

private let ungroupRows: [FolderRow] = [
    FolderRow(
        name: "ungrouping removes the folder and leaves its sessions loose", steps: [create(work, "work", [a, b]), create(docs, "docs", [c]), .ungroup(work)],
        expected: [folder(docs, "docs", [c])]),
    FolderRow(name: "an empty folder goes when it is ungrouped", steps: [create(work, "work", [a]), .remove(a), .ungroup(work)], expected: []),
    FolderRow(
        name: "the rest keep their order", steps: [create(work, "work"), create(docs, "docs"), create(spare, "spare"), .ungroup(docs)],
        expected: [folder(work, "work", []), folder(spare, "spare", [])]),
    FolderRow(
        name: "a session from an ungrouped folder can join another", steps: [create(work, "work", [a]), create(docs, "docs"), .ungroup(work), .move(a, to: docs)],
        expected: [folder(docs, "docs", [a])]),
    FolderRow(name: "ungrouping a missing folder changes nothing", steps: [create(work, "work", [a]), .ungroup(docs)], expected: [folder(work, "work", [a])]),
]

@Suite struct FolderTableTests {
    @Test(arguments: createRows)
    func newFolders(row: FolderRow) {
        #expect(folders(after: row.steps) == row.expected)
    }

    @Test(arguments: moveRows)
    func moves(row: FolderRow) {
        #expect(folders(after: row.steps) == row.expected)
    }

    @Test(arguments: removeRows)
    func closedSessions(row: FolderRow) {
        #expect(folders(after: row.steps) == row.expected)
    }

    @Test(arguments: renameAndOpenRows)
    func namesAndOpenState(row: FolderRow) {
        #expect(folders(after: row.steps) == row.expected)
    }

    @Test(arguments: ungroupRows)
    func ungrouping(row: FolderRow) {
        #expect(folders(after: row.steps) == row.expected)
    }
}

@Suite struct FolderTests {
    @Test func applyReturnsWhetherAnythingChanged() {
        var folders = Folders()
        let steps: [FolderInput] = [
            create(work, "work", [a]), create(work, "again"),
            .move(a, to: work), .move(b, to: work), .move(b, to: docs),
            .rename(work, to: "work"), .rename(work, to: "atlas"),
            .collapse(work), .collapse(work), .expand(work), .expand(work),
            .remove(c), .remove(b),
            .ungroup(docs), .ungroup(work), .ungroup(work),
        ]
        let changes = steps.map { folders.apply($0) }
        #expect(changes == [
            true, false,
            false, true, false,
            false, true,
            true, false, true, false,
            false, true,
            false, true, false,
        ])
    }

    @Test func findsAFolderByItsIDOrBySession() {
        var folders = Folders()
        folders.apply(create(work, "work", [a, b]))
        folders.apply(create(docs, "docs", [c]))
        #expect(folders.count == 2)
        #expect(folders.map(\.id) == [work, docs])
        #expect(folders[id: docs]?.name == "docs")
        #expect(folders[id: spare] == nil)
        #expect(folders.folder(holding: b)?.id == work)
        #expect(folders.folder(holding: c)?.id == docs)
        #expect(folders.folder(holding: d) == nil)
    }

    @Test func randomInputsNeverBreakTheInvariants() {
        var rng = SeededGenerator(seed: 0xF01D)
        func pick<T>(_ values: [T]) -> T { values[Int.random(in: 0 ..< values.count, using: &rng)] }
        let sessions = (1 ... 6).map { session(UInt8($0)) }
        let ids = (1 ... 4).map { folderID(UInt8($0)) }
        let names = ["work", "docs", "", "atlas / main"]
        for _ in 0 ..< 200 {
            var folders = Folders()
            for _ in 0 ..< 60 {
                let input: FolderInput
                switch Int.random(in: 0 ..< 7, using: &rng) {
                case 0: input = create(pick(ids), pick(names), (0 ..< Int.random(in: 0 ... 4, using: &rng)).map { _ in pick(sessions) })
                case 1: input = .move(pick(sessions), to: pick(ids))
                case 2: input = .remove(pick(sessions))
                case 3: input = .rename(pick(ids), to: pick(names))
                case 4: input = .collapse(pick(ids))
                case 5: input = .expand(pick(ids))
                default: input = .ungroup(pick(ids))
                }
                let before = Array(folders)
                let changed = folders.apply(input)
                let after = Array(folders)
                #expect(changed == (after != before), "\(input)")

                #expect(Set(after.map(\.id)).count == after.count)
                let members = after.flatMap(\.members)
                #expect(Set(members).count == members.count, "a session in two places after \(input)")

                let kept = before.map(\.id).filter { id in after.contains { $0.id == id } }
                #expect(Array(after.map(\.id).prefix(kept.count)) == kept, "the order made moved after \(input)")
                #expect(after.count - kept.count <= 1)
                switch input {
                case .create(let id, _, let holding):
                    if !before.contains(where: { $0.id == id }) {
                        #expect(after.last?.id == id)
                        #expect(Set(after.last?.members ?? []) == Set(holding))
                    }
                    #expect(kept.count == before.count)
                case .move(let session, let id):
                    if before.contains(where: { $0.id == id }) {
                        #expect(folders.folder(holding: session)?.id == id)
                    }
                    #expect(kept.count == before.count)
                case .remove(let session):
                    #expect(folders.folder(holding: session) == nil)
                    #expect(kept.count == before.count)
                case .ungroup(let id):
                    #expect(folders[id: id] == nil)
                    let freed = before.first { $0.id == id }?.members ?? []
                    #expect(freed.allSatisfy { folders.folder(holding: $0) == nil })
                case .rename, .collapse, .expand:
                    #expect(after.map(\.members) == before.map(\.members))
                    #expect(kept.count == before.count)
                }
            }
        }
    }
}

@Suite struct FolderCodingTests {
    @Test func folderIDsReadAnyCaseAndWriteLowercase() throws {
        let upper = "F0010000-0000-0000-0000-000000000000"
        let id = try JSONDecoder().decode(FolderID.self, from: Data("\"\(upper)\"".utf8))
        #expect(id == work)
        #expect(id.description == upper.lowercased())
        #expect(String(decoding: try JSONEncoder().encode([id]), as: UTF8.self) == #"["f0010000-0000-0000-0000-000000000000"]"#)
        #expect(FolderID() != FolderID())
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(FolderID.self, from: Data(#""not-a-uuid""#.utf8)) }
    }

    @Test func aFolderWritesItsIDNameMembersAndOpenState() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let closed = folder(work, "atlas", [a, b], open: false)
        let json = String(decoding: try encoder.encode(closed), as: UTF8.self)
        #expect(json == #"{"id":"f0010000-0000-0000-0000-000000000000","members":["01000000-0000-0000-0000-000000000000","#
            + #""02000000-0000-0000-0000-000000000000"],"name":"atlas","open":false,"room":"personal"}"#)
        #expect(try JSONDecoder().decode(Folder.self, from: Data(json.utf8)) == closed)
    }

    @Test func foldersWriteAsAListInTheOrderMade() throws {
        var folders = Folders()
        folders.apply(create(docs, "docs", [c]))
        folders.apply(create(work, "work", [a]))
        folders.apply(.collapse(work))
        let data = try JSONEncoder().encode(folders)
        #expect(try JSONSerialization.jsonObject(with: data) is [Any])
        let back = try JSONDecoder().decode(Folders.self, from: data)
        #expect(back == folders)
        #expect(back.map(\.id) == [docs, work])
    }

    @Test(arguments: [
        #"[{"name":"work","members":[],"open":true}]"#,
        #"[{"id":"f0010000-0000-0000-0000-000000000000","members":[],"open":true}]"#,
        #"[{"id":"f0010000-0000-0000-0000-000000000000","name":"work","open":true}]"#,
        #"[{"id":"f0010000-0000-0000-0000-000000000000","name":"work","members":[]}]"#,
        #"[{"id":"f0010000-0000-0000-0000-000000000000","name":"work","members":["nope"],"open":true}]"#,
        #"[{"id":"work","name":"work","members":[],"open":true}]"#,
        #"[{"id":"f0010000-0000-0000-0000-000000000000","name":7,"members":[],"open":true}]"#,
        #"[{"id":"f0010000-0000-0000-0000-000000000000","name":"work","members":[],"open":"yes"}]"#,
        #"{"id":"f0010000-0000-0000-0000-000000000000","name":"work","members":[],"open":true}"#,
    ])
    func aFolderMissingOrMistypingAPieceDoesNotRead(json: String) {
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(Folders.self, from: Data(json.utf8)) }
    }
}
