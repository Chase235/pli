import CoreGraphics
import Foundation
import Testing
import PliLayout

/// Written from SPEC.md section 5, the contract the canvas and the renderer call.
@Suite struct SpecContractTests {
    static let laptop = LayoutInput(
        window: CGSize(width: 1800, height: 1131),
        leafCount: 3,
        activeIndex: 0,
        cell: CGSize(width: 8, height: 15.5),
        scale: 2
    )

    @Test func aConsumerOfTheSectionReadsEveryField() throws {
        let out: LayoutOutput = layout(Self.laptop, floor: .standard)
        let sidebar: CGRect = out.sidebar
        let canvas: CGRect = out.canvas
        let leaves: [LeafLayout] = out.leaves
        let active: LeafLayout = try #require(out.activeLeaf)
        let frames: [CGRect] = leaves.map(\.frame)
        let strips: [CGRect] = leaves.map(\.labelStrip)
        let grids: [CGRect] = leaves.map(\.grid)
        let columns: [Int] = leaves.map(\.columns)
        let rows: [Int] = leaves.map(\.rows)
        let index: Int = out.activeIndex
        let cap: Int = out.cap
        let textCap: Int = out.textCap
        let kinds: [LeafKind] = leaves.map(\.kind)
        let issue: LayoutIssue? = out.issue
        #expect(sidebar == CGRect(x: 10, y: 10, width: 259.5, height: 1111))
        #expect(canvas == CGRect(x: 279.5, y: 10, width: 1510.5, height: 1111))
        #expect(active == leaves[0] && index == 0)
        #expect(frames[0] == CGRect(x: 279.5, y: 10, width: 928, height: 1111))
        #expect(strips[0] == CGRect(x: 299.5, y: 10, width: 888, height: 48))
        #expect(grids[0] == CGRect(x: 299.5, y: 58, width: 888, height: 1038.5))
        #expect(columns == [111, 66, 66] && rows == [67, 40, 22])
        #expect(cap == 10 && textCap == 3 && issue == nil)
        #expect(kinds == [.text, .text, .text] && !leaves.contains(where: \.isMiniature))
        #expect(leaves.map(\.label) == [.strip, .strip, .strip])
    }

    @Test func initializersTakeTheFieldsInTheSectionsOrder() {
        let metrics = LayoutMetrics(inset: 10, gap: 10, padding: 20, strip: 48, mark: 7)
        let input = LayoutInput(
            window: CGSize(width: 1800, height: 1131),
            leafCount: 3,
            activeIndex: 0,
            cell: CGSize(width: 8, height: 15.5),
            scale: 2,
            style: .spiral,
            rounding: .cell,
            metrics: metrics
        )
        #expect(input == Self.laptop)
        #expect((metrics.inset, metrics.gap, metrics.padding, metrics.strip) == (10, 10, 20, 48))
        #expect(metrics.mark == 7)
    }

    @Test func inputDefaultsAreTheOnesTheSectionNames() {
        let input = LayoutInput(window: CGSize(width: 1800, height: 1131), leafCount: 1, scale: 2)
        #expect(input.activeIndex == 0)
        #expect(input.cell == nil)
        #expect(input.style == .spiral)
        #expect(input.rounding == .cell)
        #expect(input.metrics == LayoutMetrics())
        #expect(LayoutMetrics() == LayoutMetrics(inset: 10, gap: 10, padding: 20, strip: 48))
        #expect(LayoutMetrics.standard == LayoutMetrics())
        #expect(LeafFloor.standard == LeafFloor(columns: 45, rows: 8))
        #expect(LayoutIssue.allCases == [
            .invalidScale, .invalidWindow, .invalidCell, .invalidLeafCount, .activeIndexOutOfRange, .canvasTooSmall,
        ])
    }

    @Test func outOfRangeIndexKeepsTheCanvasAndTheCap() {
        var input = Self.laptop
        input.activeIndex = 7
        let out = layout(input)
        #expect(out.issue == .activeIndexOutOfRange)
        #expect(out.leaves.isEmpty && out.activeLeaf == nil)
        #expect(out.canvas == CGRect(x: 279.5, y: 10, width: 1510.5, height: 1111))
        #expect(out.cap == 10 && out.textCap == 3)
    }

    @Test func inputTheEngineCannotUseGivesZeroRectsAndACapOfZero() {
        var input = Self.laptop
        input.cell = CGSize(width: 8.036, height: 15.311)
        let out = layout(input)
        #expect(out.issue == .invalidCell)
        #expect(out.sidebar == .zero && out.canvas == .zero && out.leaves.isEmpty && out.cap == 0 && out.textCap == 0)
    }

    @Test func everyStripCentersTwentyFourPointsBelowItsLeafsTopInsideTheSidePadding() {
        let out = layout(Self.laptop)
        #expect(out.leaves.count == 3)
        for leaf in out.leaves {
            #expect(leaf.labelStrip.midY == leaf.frame.minY + 24)
            #expect(leaf.labelStrip.minX == leaf.frame.minX + 20 && leaf.labelStrip.maxX == leaf.frame.maxX - 20)
            #expect(leaf.grid.minX == leaf.frame.minX + 20 && leaf.grid.minY == leaf.labelStrip.maxY)
            #expect(leaf.grid.maxY <= leaf.frame.maxY - 20)
        }
    }

    @Test func withoutACellTheCapCountsUpToThreeLeavesThatFit() {
        let wide = layout(LayoutInput(window: CGSize(width: 1800, height: 1131), leafCount: 0, scale: 2))
        let narrow = layout(LayoutInput(window: CGSize(width: 138, height: 88.5), leafCount: 0, scale: 2))
        #expect((wide.cap, wide.textCap) == (3, 3))
        #expect((narrow.cap, narrow.textCap) == (2, 2))
    }

    /// Reads the golden table out of SPEC.md section 5, so the page and the engine cannot drift apart.
    @Test func theSectionsGoldenTableIsWhatLayoutReturns() throws {
        #expect(Self.tableProblems(in: try Self.sectionFive()) == [])
    }

    @Test func theSectionsHiddenTableIsWhatLayoutReturnsWithoutTheSidebar() throws {
        #expect(Self.tableProblems(in: try Self.sectionFive(), hidden: true) == [])
    }

    @Test func aHiddenTableThatDriftsFromTheEngineFailsTheCheck() throws {
        let page = try Self.sectionFive()
        for (from, to) in [("| 3 | 132 x 67, 79 x 40, 79 x 22 |", "| 3 | 132 x 67, 79 x 40, 78 x 22 |"), ("46 x 22, 256 x 413 pt", "46 x 22, 256 x 414 pt")] {
            let drifted = page.replacingOccurrences(of: from, with: to)
            #expect(drifted != page, "the section no longer says \(from)")
            #expect(!Self.tableProblems(in: drifted, hidden: true).isEmpty, "\(to)")
        }
    }

    @Test func aPageThatDriftsFromTheEngineFailsTheTableCheck() throws {
        let page = try Self.sectionFive()
        let fourK = "| 4K, 2560 x 1440 | 3 | 161 x 87, 97 x 52, 97 x 30 | 161 x 87, 97 x 51, 97 x 30 |"
        let drifts = [
            ("14-inch, 1800 x 1131", "14-inch, 1800 x 1169"),
            ("Odyssey, 2560 x 1440", "Odyssey, 3440 x 1440"),
            ("8 x 15 pt at 1x", "9 x 16 pt at 1x"),
            ("8 x 15.5 pt at 2x", "8.5 x 16 pt at 2x"),
            ("Golden values at 13 pt", "Golden values at 14 pt"),
            ("| 4 | 111 x 67, 66 x 40, 347.5 x 413 pt", "| 4 | 111 x 67, 66 x 40, 348 x 413 pt"),
            ("| 3 |", "| 2 |"),
            ("97 x 54, 97 x 30", "97 x 54, 97 x 31"),
            ("126.5 x 154 pt, 78.5 x 89 pt, 42.5 x 55 pt", "126.5 x 155 pt, 78.5 x 89 pt, 42.5 x 55 pt"),
            ("58 x 30, 307 x 532 pt", "58 x 30, 307 x 533 pt"),
            ("58 x 30", "57 x 30"),
            ("|\n\nA text frame is", "|\n\(fourK)\n\nA text frame is"),
        ]
        for (from, to) in drifts {
            let drifted = page.replacingOccurrences(of: from, with: to)
            #expect(drifted != page, "the section no longer says \(from)")
            #expect(!Self.tableProblems(in: drifted).isEmpty, "\(to)")
        }
    }

    static func sectionFive() throws -> String {
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let text = try String(contentsOf: root.appending(path: "docs/SPEC.md"), encoding: .utf8)
        let section = try #require(text.components(separatedBy: "\n## 5. ").dropFirst().first)
        return section.components(separatedBy: "\n## 6. ")[0]
    }

    static let tableDisplays = ["14-inch": Display.laptop, "Odyssey": Display.odyssey]

    /// The grids alone would pass a page whose window, cell or point size had drifted, so every number
    /// the table rests on is held to the fixtures the golden tables lay out from. The hidden table follows its own
    /// lead-in line and lays out without the sidebar, at the point size and cells of the first table.
    static func tableProblems(in section: String, hidden: Bool = false) -> [String] {
        let lines = section.components(separatedBy: "\n")
        guard let start = lines.firstIndex(where: { $0.hasPrefix(hidden ? "With the sidebar hidden, " : "Golden values at ") }),
              let size = lines[start].firstMatch(of: /(?:^|, )(?:Golden values )?at (\d+) pt/).flatMap({ Int($0.1) })
        else { return ["no line gives the table's point size"] }
        var stated: [Int: CGSize] = [:]
        for match in lines[start].matches(of: /(\d+(?:\.\d+)?) x (\d+(?:\.\d+)?) pt at (\d+)x/) {
            guard let width = Double(match.1), let height = Double(match.2), let scale = Int(match.3) else { continue }
            stated[scale] = CGSize(width: width, height: height)
        }
        let rows = lines[(start + 1)...].drop { !$0.hasPrefix("|") }.prefix { $0.hasPrefix("|") }.dropFirst(2)
        guard !rows.isEmpty else { return ["no table follows the line"] }
        var problems: [String] = []
        var used: [Int: CGSize] = [:]
        for row in rows {
            let fields = row.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }
            let label = fields.first?.components(separatedBy: ", ") ?? []
            guard fields.count == 4, label.count == 2, let display = tableDisplays[label[0]],
                  let count = Int(fields[1])
            else {
                problems.append("no display or frame count in \(row)")
                continue
            }
            used[Int(display.scale)] = display.cell(points: size)
            let window = label[1].components(separatedBy: " x ").compactMap { Double($0) }
            if window.count != 2 || CGSize(width: window[0], height: window[1]) != display.window {
                problems.append("\(fields[0]) is not \(display.name)")
            }
            for (rounding, text) in [(SplitRounding.cell, fields[2]), (.pixel, fields[3])] {
                let out = layout(display.input(leaves: count, size: size, rounding: rounding, showsSidebar: !hidden))
                if out.issue != nil { problems.append("\(fields[0]), \(count) frames, \(rounding): \(String(describing: out.issue))") }
                if slots(out) != text { problems.append("\(fields[0]), \(count) frames, \(rounding): \(slots(out))") }
            }
        }
        if stated != used { problems.append("cells \(stated) where the displays use \(used)") }
        return problems
    }

    /// How the section writes a layout: each text frame as columns x rows, and each miniature as its width x height
    /// in points.
    static func slots(_ out: LayoutOutput) -> String {
        func points(_ value: CGFloat) -> String {
            value == value.rounded() ? "\(Int(value))" : "\(value)"
        }
        return out.leaves.map { leaf in
            leaf.isMiniature
                ? "\(points(leaf.frame.width)) x \(points(leaf.frame.height)) pt"
                : "\(leaf.columns) x \(leaf.rows)"
        }.joined(separator: ", ")
    }
}
