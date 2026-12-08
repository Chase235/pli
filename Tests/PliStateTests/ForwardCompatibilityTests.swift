import Foundation
import PliProtocol
@testable import PliState
import Testing

/// A record keeps what this build does not understand (SPEC 17): a room it does not offer, and fields it does not
/// define, so a build that reads a file another build wrote saves it back whole.
@Suite struct ForwardCompatibilityTests {
    func record(_ extra: [String: Any]) throws -> SessionRecord {
        let plain = SessionRecord(
            id: SessionID(), kind: .shell, worktree: "/src/atlas", repository: "/src/atlas", name: "atlas", created: .now())
        let base = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(plain)) as? [String: Any])
        let data = try JSONSerialization.data(withJSONObject: base.merging(extra) { $1 })
        return try JSONDecoder().decode(SessionRecord.self, from: data)
    }

    @Test func aRecordRoundTripsItsUnknownFields() throws {
        let decoded = try record(["room": "elsewhere", "chosen": ["id": "m", "name": "M"], "pinned": true])
        #expect(decoded.extras["chosen"] == .object(["id": .string("m"), "name": .string("M")]))
        #expect(decoded.extras["pinned"] == .bool(true))
        let again = try JSONDecoder().decode(SessionRecord.self, from: JSONEncoder().encode(decoded))
        #expect(again == decoded)
        #expect(again.room == Room("elsewhere"))
    }

    @Test func aRecordWithNoUnknownFieldsHasNoExtras() throws {
        #expect(try record([:]).extras.isEmpty)
    }

    @Test func aFolderKeepsAnUnknownRoom() throws {
        let folder = Folder(id: FolderID(), name: "Pricing", room: Room("elsewhere"))
        let again = try JSONDecoder().decode(Folder.self, from: JSONEncoder().encode(folder))
        #expect(again.room == Room("elsewhere"))
    }

    @Test(arguments: ["7", "[]", "{}", "null", "\"\""])
    func aGarbledRoomStillReadsPersonal(_ room: String) throws {
        let value = try JSONSerialization.jsonObject(with: Data(room.utf8), options: .fragmentsAllowed)
        #expect(try record(["room": value]).room == .personal)
    }

    @Test func jsonValuesRoundTrip() throws {
        let value: JSONValue = .object(["a": .array([.number(1.5), .null, .bool(false), .string("x")])])
        #expect(try JSONDecoder().decode(JSONValue.self, from: JSONEncoder().encode(value)) == value)
    }
}
