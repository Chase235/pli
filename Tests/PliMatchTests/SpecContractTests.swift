import Foundation
import Testing
import PliMatch

/// Reads SPEC.md section 13, so the page and the ranker cannot drift apart.
@Suite struct PaletteSpecTests {
    @Test func theRankingsLastKeyHalvesAsRecencyDoes() throws {
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let text = try String(contentsOf: root.appending(path: "docs/SPEC.md"), encoding: .utf8)
        let section = try #require(text.components(separatedBy: "\n## 13. ").dropFirst().first)
        let body = section.components(separatedBy: "\n## 14. ")[0]
        let ranking = try #require(body.components(separatedBy: "Ranking: ").dropFirst().first?.components(separatedBy: ". ").first)
        #expect(ranking.hasPrefix("exact prefix, then fzy's score, then recent use"))
        let days = try #require(ranking.components(separatedBy: "halves every ").dropFirst().first?.prefix { $0.isNumber })
        #expect(try #require(Double(days)) * day == Recency.halfLife)
    }
}
