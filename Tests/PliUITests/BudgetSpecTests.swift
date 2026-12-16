import Foundation
import PliState
@testable import PliUI
import Testing

/// SPEC 16.3's footprint row and 6.3's rule for a mirror, held to what the app does, so the page cannot drift from it.
@MainActor @Suite struct BudgetSpecTests {
    private func spec() throws -> String {
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appending(path: "docs/SPEC.md"), encoding: .utf8)
    }

    private func footprintRow() throws -> String {
        let row = try spec().split(separator: "\n").first { $0.hasPrefix("| Under 150 MB") }
        return String(try #require(row, "16.3 has no footprint row"))
    }

    @Test func theFootprintRowIsMeasuredAtFourSessionsAndAtTen() throws {
        let row = try footprintRow()
        #expect(row.hasPrefix("| Under 150 MB with four and with ten sessions |"), "\(row.prefix(80))")
        #expect(row.contains("`--sessions 10`"))
    }

    @Test func theFootprintRowDoesNotSayTheMirrorsHistoryStaysUncompressed() throws {
        #expect(try !footprintRow().contains("which nothing compresses"))
    }

    @Test func theMirrorRuleNamesTheDelayTheAppUses() throws {
        let text = try spec()
        let rule = try #require(text.split(separator: "\n").first { $0.hasPrefix("- **A mirror compresses its own history") })
        #expect(rule.contains("delay of \(Int(HistoryCompactor.delay)) s"))
    }

    @Test func theBothRoomsRowNamesTheRunTheSwitchAndBothDisplays() throws {
        let rows = try spec().split(separator: "\n").filter { $0.hasPrefix("| Both rooms in use |") }
        let row = String(try #require(rows.first, "16.3 has no row for both rooms"))
        #expect(rows.count == 1)
        for part in ["--rooms --sessions 10", "Odyssey", "8.33 ms", "`switchAway`", "`switchBack`", "`firstDrawAfterReturn`"] {
            #expect(row.contains(part), "the row should name \(part)")
        }
        #expect(!row.contains("scraps"))
    }

    @Test func theRoomsSectionNamesTheWorkLoginTheAppUses() throws {
        let text = try spec()
        let start = try #require(text.range(of: "### 11.13 Rooms"))
        let end = try #require(text.range(of: "## 12. Motion", range: start.upperBound..<text.endIndex))
        let section = String(text[start.lowerBound..<end.lowerBound])
        #expect(section.contains("`~/\(Room.workLoginFolder(UserDefaults(suiteName: "pli.spec.default")!))`"))
        #expect(section.contains("`pli open [--claude] [--room <number>] <folder>`") && section.contains("`Cmd-Shift-L`"))
    }
}
