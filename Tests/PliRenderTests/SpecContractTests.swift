import CoreText
import Foundation
@testable import PliRender
import Testing

/// Reads SPEC.md sections 5 and 8.2, so the page and the renderer cannot drift apart.
@Suite struct RendererSpecTests {
    private func section(from start: String = "\n### 8.2 ", to end: String = "\n### 8.3 ") throws -> String {
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let text = try String(contentsOf: root.appending(path: "docs/SPEC.md"), encoding: .utf8)
        let section = try #require(text.components(separatedBy: start).dropFirst().first)
        return section.components(separatedBy: end)[0]
    }

    /// The CPU timings in 8.2 come from this leaf, so it has to be a frame the canvas really shows. The
    /// layout's own spec test holds section 5's table to the engine.
    @Test func theBudgetLeafIsTheFourteenInchsFirstFrameInSectionFive() throws {
        let lines = try section(from: "\n## 5. ", to: "\n## 6. ").split(separator: "\n")
        let lead = try #require(lines.first { $0.hasPrefix("Golden values at ") })
        let size = try #require(Double(lead.dropFirst("Golden values at ".count).prefix(while: \.isNumber)))
        let cell = try #require(lead.firstMatch(of: /(\d+(?:\.\d+)?) x (\d+(?:\.\d+)?) pt at 2x/))
        let row = try #require(lines.first { $0.hasPrefix("| 14-inch, ") && $0.contains(" | 3 | ") })
        let fields = row.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }
        let grid = try #require(fields.count == 4 ? fields[2].components(separatedBy: ", ").first : nil)
            .components(separatedBy: " x ").compactMap { Int($0) }
        try #require(grid.count == 2)
        let f = try laptopLeaf()
        #expect((f.terminal.columns, f.terminal.rows) == (grid[0], grid[1]))
        #expect(f.metrics.pointSize == size && f.metrics.scale == 2)
        let points = CGSize(width: try #require(Double(cell.1)), height: try #require(Double(cell.2)))
        #expect(f.metrics.sizeInPoints == points)
        #expect(f.leaf.padding == 0)
        #expect((f.leaf.width, f.leaf.height) == (grid[0] * f.metrics.width, grid[1] * f.metrics.height))
    }

    @Test func theFallbackListNamesEveryFaceInTheOrderItIsWalked() throws {
        let item = try #require(try section().split(separator: "\n").first { $0.contains("fall back through") })
        var rest = try #require(item.range(of: "fall back through").map { item[$0.upperBound...] })
        for name in FontSet.fallbackNames {
            let font = CTFontCreateWithName(name as CFString, 12, nil)
            #expect(CTFontCopyPostScriptName(font) as String == name)
            let family = CTFontCopyFamilyName(font) as String
            guard let range = rest.range(of: family) else {
                Issue.record("SPEC 8.2 does not name \(family) after the faces before it")
                return
            }
            rest = rest[range.upperBound...]
        }
    }

    /// VolatilityTests checks the surfaces themselves.
    @Test func theSurfaceOnScreenStaysNonVolatile() throws {
        let item = try #require(try section().split(separator: "\n").first { $0.contains("volatile") })
        #expect(item.contains("the buffer off screen is marked volatile"))
        #expect(item.contains("the presented one stays nonvolatile"))
    }
}
