import Foundation
import Testing
import PliState

/// Reads SPEC.md sections 13 and 17, so the page and what a save keeps of the palette cannot drift apart.
@Suite struct PersistenceSpecTests {
    private static func section(_ number: Int) throws -> String {
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let text = try String(contentsOf: root.appending(path: "docs/SPEC.md"), encoding: .utf8)
        let start = try #require(text.components(separatedBy: "\n## \(number). ").dropFirst().first)
        return start.components(separatedBy: "\n## \(number + 1). ")[0]
    }

    private static func number(after marker: String, in text: String) throws -> Double {
        let rest = try #require(text.components(separatedBy: marker).dropFirst().first, "\(marker)")
        return try #require(Double(String(rest.prefix { $0.isNumber || $0 == "," }.filter(\.isNumber))), "\(marker)")
    }

    @Test func paletteUseHalvesAsSectionThirteenRanks() throws {
        let days = try Self.number(after: "the sum halves every ", in: Self.section(13))
        #expect(days * 86_400 == PaletteUse.halfLife)
    }

    @Test func aSaveKeepsThePaletteToSectionSeventeensBound() throws {
        let section = try Self.section(17)
        #expect(try 1 / Self.number(after: "has fallen under 1/", in: section) == PaletteUse.floor)
        let days = try Self.number(after: "as a single use does after ", in: section)
        #expect(days * 86_400 == -log2(PaletteUse.floor) * PaletteUse.halfLife)
        #expect(try Self.number(after: "keeps at most the ", in: section) == Double(PaletteUse.limit))
        #expect(try Self.number(after: "past its ", in: section) * 1_048_576 == Double(StateStore.maxFileBytes))
    }
}
