import PliRender
import Testing

private let hideCursor = "\u{1b}[?25l"

@Suite struct SpritePixelTests {
    @Test(arguments: [1.0, 2.0])
    func horizontalLinesJoinAcrossCells(scale: Double) throws {
        let f = try Fixture(scale: scale)
        let p = try f.draw(hideCursor + "\u{2500}\u{2500}\u{2500}\u{2500}\r\n\u{2501}\u{2501}\u{2501}\r\n\u{2550}\u{2550}\u{2550}")
        for row in 0..<3 {
            let span = f.cell(0, row, span: 3)
            let litRows = (0..<span.height).filter { y in
                (0..<span.width).allSatisfy { p[span.x + $0, span.y + y] == pliForeground }
            }
            #expect(!litRows.isEmpty, "row \(row) has no unbroken line")
        }
    }

    @Test(arguments: [1.0, 2.0])
    func verticalLinesJoinAcrossRows(scale: Double) throws {
        let f = try Fixture(scale: scale)
        let p = try f.draw(hideCursor + "\u{2502}\u{2503}\u{2551}\r\n\u{2502}\u{2503}\u{2551}\r\n\u{2502}\u{2503}\u{2551}")
        for column in 0..<3 {
            let top = f.cell(column, 0)
            let litColumns = (0..<top.width).filter { x in
                (0..<(3 * top.height)).allSatisfy { p[top.x + x, top.y + $0] == pliForeground }
            }
            #expect(!litColumns.isEmpty, "column \(column) has no unbroken line")
        }
    }

    @Test(arguments: [1.0, 2.0])
    func boxCornersCloseTheOutline(scale: Double) throws {
        let f = try Fixture(scale: scale)
        let p = try f.draw(hideCursor + "\u{250C}\u{2500}\u{2510}\r\n\u{2502} \u{2502}\r\n\u{2514}\u{2500}\u{2518}", name: "box-\(Int(scale))x")
        let m = f.metrics
        let thick = m.boxThickness
        let midY = (m.height - thick) / 2, midX = (m.width - thick) / 2
        let topLine = f.cell(0, 0).y + midY, bottomLine = f.cell(0, 2).y + midY
        let leftLine = f.cell(0, 0).x + midX, rightLine = f.cell(2, 0).x + midX
        for x in leftLine...(rightLine + thick - 1) {
            #expect(p[x, topLine] == pliForeground && p[x, bottomLine] == pliForeground, "gap at x \(x)")
        }
        for y in topLine...(bottomLine + thick - 1) {
            #expect(p[leftLine, y] == pliForeground && p[rightLine, y] == pliForeground, "gap at y \(y)")
        }
        #expect(p.all(in: f.cell(1, 1)) { $0 == pliBackground })
    }

    @Test func crossingsMeetEveryNeighbor() throws {
        let f = try Fixture(scale: 2)
        let p = try f.draw(hideCursor + "\u{253C}\u{253C}\r\n\u{253C}\u{253C}")
        let m = f.metrics
        let midX = (m.width - m.boxThickness) / 2, midY = (m.height - m.boxThickness) / 2
        for x in 0..<(2 * m.width) {
            #expect(p[f.padding + x, f.padding + midY] == pliForeground)
        }
        for y in 0..<(2 * m.height) {
            #expect(p[f.padding + midX, f.padding + y] == pliForeground)
        }
    }

    @Test(arguments: [1.0, 2.0])
    func blocksFillExactly(scale: Double) throws {
        let f = try Fixture(scale: scale)
        let p = try f.draw(hideCursor + "\u{2588}\u{2580}\u{2584}\u{258C}\u{2590}", name: "blocks-\(Int(scale))x")
        let m = f.metrics
        #expect(p.all(in: f.cell(0, 0)) { $0 == pliForeground })
        let upper = f.cell(1, 0), lower = f.cell(2, 0), left = f.cell(3, 0), right = f.cell(4, 0)
        let upperRows = (0..<m.height).filter { p[upper.x + 1, upper.y + $0] == pliForeground }.count
        let lowerRows = (0..<m.height).filter { p[lower.x + 1, lower.y + $0] == pliForeground }.count
        #expect(upperRows == Int((Double(m.height) / 2).rounded()))
        #expect(lowerRows == Int((Double(m.height) / 2).rounded()))
        #expect(p[upper.x, upper.y] == pliForeground && p[upper.x, upper.y + m.height - 1] == pliBackground)
        #expect(p[lower.x, lower.y] == pliBackground && p[lower.x, lower.y + m.height - 1] == pliForeground)
        #expect(p[left.x, left.y + 2] == pliForeground && p[left.x + m.width - 1, left.y + 2] == pliBackground)
        #expect(p[right.x, right.y + 2] == pliBackground && p[right.x + m.width - 1, right.y + 2] == pliForeground)
    }

    @Test func shadesAreUniform() throws {
        let f = try Fixture(scale: 2)
        let p = try f.draw(hideCursor + "\u{2591}\u{2592}\u{2593}")
        var levels: [UInt8] = []
        for column in 0..<3 {
            let cell = f.cell(column, 0)
            let first = p[cell.x, cell.y]
            #expect(p.all(in: cell) { $0 == first })
            levels.append(first.red)
        }
        #expect(levels[0] > pliBackground.red && levels[0] < levels[1] && levels[1] < levels[2] && levels[2] < pliForeground.red)
    }

    @Test(arguments: [1.0, 2.0])
    func powerlineTrianglesSpanTheCellHeight(scale: Double) throws {
        let f = try Fixture(scale: scale)
        let p = try f.draw(hideCursor + "\u{E0B0}\u{E0B2}", name: "powerline-\(Int(scale))x")
        let m = f.metrics
        let right = f.cell(0, 0), left = f.cell(1, 0)
        #expect((0..<m.height).allSatisfy { p[right.x, right.y + $0] != pliBackground })
        #expect(p[right.x + m.width - 1, right.y] == pliBackground)
        #expect(p[right.x + m.width - 1, right.y + m.height / 2] != pliBackground)
        #expect((0..<m.height).allSatisfy { p[left.x + m.width - 1, left.y + $0] != pliBackground })
        #expect(p[left.x, left.y] == pliBackground)
        #expect(p.all(in: f.cell(2, 0)) { $0 == pliBackground })
    }
}
