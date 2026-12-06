import IOSurface
@testable import PliRender
import PliTerminal
import Testing

/// SPEC 8.2: a leaf's surfaces are made when a frame first needs them, so a leaf holds only what it has drawn into.
@Suite struct SurfaceAllocationTests {
    private func sizes(_ leaf: LeafRenderer) -> [String] {
        leaf.surfaces.map { "\(IOSurfaceGetWidth($0))x\(IOSurfaceGetHeight($0))" }
    }

    @Test func aLeafHoldsNoSurfaceUntilItDraws() throws {
        let f = try Fixture(columns: 10, rows: 3)
        #expect(f.leaf.surfaces.isEmpty)
        #expect(f.leaf.presentedSurface == nil)
    }

    @Test func aLeafThatDrewOnceHoldsOneSurfaceAndTheSecondDrawMakesTheOther() throws {
        let f = try Fixture(columns: 10, rows: 3)
        f.terminal.write("one")
        _ = try f.leaf.renderSettled()
        #expect(f.leaf.surfaces.count == 1)
        f.terminal.write("two")
        _ = try f.leaf.renderSettled()
        #expect(f.leaf.surfaces.count == 2)
        for index in 0..<4 {
            f.terminal.write("\(index)")
            _ = try f.leaf.renderSettled()
        }
        #expect(f.leaf.surfaces.count == 2, "a leaf never holds more than a pair")
    }

    @Test func theSecondSurfaceDrawsWholeAndKeepsThePixelsOfTheFirst() throws {
        let f = try Fixture(columns: 10, rows: 3)
        f.terminal.write("\u{1b}[?25l\u{1b}[48;2;255;0;0mAAAA")
        let first = try f.draw()
        f.terminal.write("\u{1b}[0m\u{1b}[2;1HBB")
        _ = try f.leaf.renderSettled()
        #expect(f.leaf.lastFrame.rowsDrawn == 3, "a surface made now has missed every row")
        let second = try Pixels(try #require(try f.leaf.capture()))
        #expect(first.count(in: f.cell(0, 0, span: 4)) { $0.red > 150 && $0.green < 80 } > 0)
        #expect(second.count(in: f.cell(0, 0, span: 4)) { $0.red > 150 && $0.green < 80 } > 0)
    }

    @Test func aResizeReleasesBothSurfacesAndTheImageOnScreenStaysCapturable() throws {
        let f = try Fixture(columns: 10, rows: 3)
        f.terminal.write("\u{1b}[?25l\u{1b}[48;2;255;0;0mAAAA")
        _ = try f.leaf.renderSettled()
        f.terminal.write("\u{1b}[0m\u{1b}[2;1HBB")
        _ = try f.leaf.renderSettled()
        #expect(f.leaf.surfaces.count == 2)
        let width = f.leaf.width
        let shown = try #require(f.leaf.presentedSurface)
        try f.leaf.setSize(width: width + 16, height: f.leaf.height, padding: f.padding)
        #expect(f.leaf.surfaces.isEmpty, "the old pair is gone before any new surface exists")
        #expect(f.leaf.presentedSurface === shown)
        let image = try #require(try f.leaf.capture())
        #expect(image.width == width)
    }

    @Test func theFirstDrawAfterAResizeMakesOneSurfaceAtTheNewSize() throws {
        let f = try Fixture(columns: 10, rows: 3)
        f.terminal.write("one")
        _ = try f.leaf.renderSettled()
        f.terminal.write("two")
        _ = try f.leaf.renderSettled()
        let width = f.leaf.width + 16, height = f.leaf.height + 8
        try f.leaf.setSize(width: width, height: height, padding: f.padding)
        f.terminal.write("three")
        _ = try f.leaf.renderSettled()
        #expect(sizes(f.leaf) == ["\(width)x\(height)"])
        #expect(f.leaf.lastFrame.rowsDrawn == 3)
    }

    @Test func aSameSizeResizeKeepsTheSurfacesItHas() throws {
        let f = try Fixture(columns: 10, rows: 3)
        f.terminal.write("one")
        _ = try f.leaf.renderSettled()
        let before = f.leaf.surfaces
        try f.leaf.setSize(width: f.leaf.width, height: f.leaf.height, padding: f.padding)
        #expect(f.leaf.surfaces.count == before.count)
        #expect(zip(f.leaf.surfaces, before).allSatisfy { $0 === $1 })
    }
}
