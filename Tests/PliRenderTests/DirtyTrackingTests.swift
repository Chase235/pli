import IOSurface
import PliRender
import PliTerminal
import Testing

@Suite struct DirtyTrackingTests {
    private func presented(_ leaf: LeafRenderer) throws -> IOSurfaceRef? {
        guard try leaf.renderSettled() == .presented else { return nil }
        return leaf.presentedSurface
    }

    @Test func anUnchangedTerminalRendersNothing() throws {
        let f = try Fixture()
        f.terminal.write("hello")
        #expect(try presented(f.leaf) != nil)
        let second = try f.leaf.renderSettled()
        #expect(second == .unchanged)
        #expect(f.leaf.lastFrame == FrameStats())
    }

    @Test func aOneRowChangeRebuildsOneRow() throws {
        let f = try Fixture(columns: 40, rows: 10)
        f.terminal.write("one\r\ntwo\r\nthree\u{1b}[5;1H")
        _ = try f.leaf.renderSettled()
        #expect(f.leaf.lastFrame.fullRebuild)
        f.terminal.write("x")
        #expect(try presented(f.leaf) != nil)
        #expect(f.leaf.lastFrame.drew)
        #expect(!f.leaf.lastFrame.fullRebuild)
        #expect(f.leaf.lastFrame.rowsRebuilt == 1)
    }

    @Test func aCursorShapeChangeRedrawsWithoutRebuildingRows() throws {
        let f = try Fixture()
        _ = try f.leaf.renderSettled()
        f.terminal.write("\u{1b}[6 q")
        #expect(try presented(f.leaf) != nil)
        #expect(f.leaf.lastFrame.rowsRebuilt == 0)
    }

    @Test func deactivatingRedrawsOnlyTheCursor() throws {
        let f = try Fixture()
        _ = try f.leaf.renderSettled()
        f.leaf.isActive = false
        #expect(try presented(f.leaf) != nil)
        #expect(f.leaf.lastFrame.rowsRebuilt == 0)
        #expect(try f.leaf.renderSettled() == .unchanged)
    }

    @Test func aFrozenLeafHoldsItsFrameUntilThawed() throws {
        let f = try Fixture()
        let first = try presented(f.leaf)
        f.leaf.freeze()
        #expect(f.leaf.isFrozen)
        f.terminal.write("changed")
        #expect(try f.leaf.renderSettled() == .frozen)
        #expect(f.leaf.presentedSurface == first)
        f.leaf.thaw()
        let thawed = try presented(f.leaf)
        #expect(thawed != nil && thawed != first)
    }

    @Test func framesAlternateBetweenTwoSurfaces() throws {
        let f = try Fixture()
        var seen: [IOSurfaceRef] = []
        for index in 0..<4 {
            f.terminal.write("\(index)")
            if let s = try presented(f.leaf) { seen.append(s) }
        }
        #expect(seen.count == 4)
        #expect(seen[0] === seen[2] && seen[1] === seen[3] && seen[0] !== seen[1])
    }

    @Test func aSurfaceStillOnScreenDefersTheFrame() throws {
        let f = try Fixture()
        f.terminal.write("a")
        let first = try #require(try presented(f.leaf))
        f.terminal.write("b")
        _ = try f.leaf.renderSettled()
        IOSurfaceIncrementUseCount(first)
        f.terminal.write("c")
        let deferred = try f.leaf.render()
        IOSurfaceDecrementUseCount(first)
        #expect(deferred == .deferred)
        let next = try presented(f.leaf)
        #expect(next === first)
        let p = try f.pixels()
        #expect(p.count(in: f.cell(2, 0)) { $0 != pliBackground } > 0)
    }

    @Test func resizingDrawsAtTheNewSize() throws {
        let f = try Fixture()
        _ = try f.leaf.renderSettled()
        try f.leaf.setSize(width: 200, height: 120, padding: 2)
        let s = try #require(try presented(f.leaf))
        #expect(IOSurfaceGetWidth(s) == 200 && IOSurfaceGetHeight(s) == 120)
        #expect(f.leaf.lastFrame.fullRebuild)
    }

    @Test func rejectsUnusableSizes() throws {
        let f = try Fixture()
        #expect(throws: RenderError.invalidSurfaceSize(width: 0, height: 10)) {
            try f.leaf.setSize(width: 0, height: 10, padding: 0)
        }
        #expect(throws: RenderError.invalidSurfaceSize(width: 40000, height: 10)) {
            try f.leaf.setSize(width: 40000, height: 10, padding: 0)
        }
        #expect(throws: RenderError.invalidPadding(-1)) {
            try f.leaf.setSize(width: 100, height: 100, padding: -1)
        }
        #expect(throws: RenderError.invalidPadding(50)) {
            try f.leaf.setSize(width: 100, height: 100, padding: 50)
        }
    }

    @Test func changingTheFontRebuildsEveryRow() throws {
        let f = try Fixture(scale: 2)
        f.terminal.write("abc")
        _ = try f.leaf.renderSettled()
        try f.leaf.setFont(pointSize: 16, scale: 2)
        _ = try f.leaf.renderSettled()
        #expect(f.leaf.lastFrame.fullRebuild)
        #expect(f.leaf.metrics.width > 16)
    }

    @Test func captureBeforeAnyFrameIsNil() throws {
        let f = try Fixture()
        #expect(try f.leaf.capture() == nil)
    }

    @Test func leavesRebuildAfterAnotherLeafResetsTheAtlas() throws {
        let renderer = try Renderer()
        let a = try Fixture(renderer: renderer)
        let b = try Fixture(renderer: renderer)
        b.terminal.write("\u{1b}[?25lsteady")
        _ = try b.leaf.renderSettled()
        try renderer.atlas.reset()
        a.terminal.write("other glyphs")
        _ = try a.leaf.renderSettled()
        b.terminal.write("!")
        _ = try b.leaf.renderSettled()
        #expect(b.leaf.lastFrame.fullRebuild)
        let p = try b.pixels()
        for column in 0..<7 {
            #expect(p.count(in: b.cell(column, 0)) { $0 != pliBackground } > 0, "cell \(column) lost its glyph")
        }
    }

    @Test func aFullAtlasResetsAndStillDraws() throws {
        let renderer = try Renderer(grayscaleAtlasSide: 64, colorAtlasSide: 64, maxAtlasSide: 128)
        let f = try Fixture(columns: 60, rows: 8, scale: 2, renderer: renderer)
        var text = "\u{1b}[?25l"
        for cp in 0x4E00..<(0x4E00 + 200) {
            text += String(UnicodeScalar(UInt32(cp)).map(Character.init) ?? " ")
        }
        f.terminal.write(text)
        #expect(try presented(f.leaf) != nil)
        #expect(renderer.atlas.generation > 0)
        f.terminal.write("\u{1b}[2J\u{1b}[Hplain")
        _ = try f.leaf.renderSettled()
        let p = try f.pixels()
        for column in 0..<5 {
            #expect(p.count(in: f.cell(column, 0)) { $0 != pliBackground } > 0)
        }
    }
}

@Suite struct TerminalSwitchTests {
    @Test func attachingAnotherTerminalRebuildsEverything() throws {
        let f = try Fixture()
        f.terminal.write("\u{1b}[?25lfirst")
        _ = try f.leaf.renderSettled()
        let other = try Terminal(columns: 20, rows: 6, scrollbackLimitBytes: 0)
        other.write("\u{1b}[?25l\u{1b}[3;1Hsecond")
        try f.leaf.attach(other)
        _ = try f.leaf.renderSettled()
        #expect(f.leaf.lastFrame.fullRebuild)
        let p = try f.pixels()
        #expect(p.all(in: f.cell(0, 0, span: 5)) { $0 == pliBackground })
        #expect(p.count(in: f.cell(0, 2, span: 6)) { $0 != pliBackground } > 0)
    }
}
