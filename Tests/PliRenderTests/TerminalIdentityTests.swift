import PliRender
import PliTerminal
import Testing

// SPEC 7.3 and 7.4: a resync drops the stale mirror and attaches a new one. libghostty-vt
// hands a freed terminal's memory to the next one, so nothing about the old mirror may
// survive into the new one's frames.
@Suite struct TerminalIdentityTests {
    private func inked(_ f: Fixture, _ p: Pixels, row: Int, columns: Int) -> Bool {
        p.count(in: f.cell(0, row, span: columns)) { $0.distance(to: pliBackground) > 8 } > 0
    }

    private func drawStaleMirror(on leaf: LeafRenderer) throws {
        let stale = try Terminal(columns: 20, rows: 6, scrollbackLimitBytes: 0)
        try leaf.attach(stale)
        stale.write("\u{1b}[?25lfirst\r\nrow two")
        _ = try leaf.renderSettled()
        leaf.detach()
    }

    private func helperScreen() throws -> Terminal {
        let helper = try Terminal(columns: 20, rows: 6, scrollbackLimitBytes: 0)
        helper.write("\u{1b}[?25l\u{1b}[4;1Hsecond")
        return helper
    }

    private func expectOnlyTheNewScreen(_ f: Fixture) throws {
        let p = try f.pixels()
        #expect(!inked(f, p, row: 0, columns: 5), "row 0 still shows the dropped mirror")
        #expect(!inked(f, p, row: 1, columns: 7), "row 1 still shows the dropped mirror")
        #expect(inked(f, p, row: 3, columns: 6), "the new mirror's row never drew")
        #expect(f.leaf.lastFrame.fullRebuild)
    }

    @Test func aMirrorMadeAfterTheOldOneIsFreedDrawsOnlyItsOwnRows() throws {
        let renderer = try Renderer()
        for _ in 0..<20 {
            let f = try Fixture(renderer: renderer)
            try drawStaleMirror(on: f.leaf)
            let fresh = try helperScreen()
            try f.leaf.attach(fresh)
            #expect(try f.leaf.renderSettled() == .presented)
            try expectOnlyTheNewScreen(f)
        }
    }

    @Test func aMirrorRestoredFromASnapshotDrawsOnlyTheSnapshot() throws {
        let renderer = try Renderer()
        let snapshot = try helperScreen().snapshot()
        for _ in 0..<20 {
            let f = try Fixture(renderer: renderer)
            try drawStaleMirror(on: f.leaf)
            let restored = try Terminal(snapshot: snapshot, scrollbackLimitBytes: 0)
            try f.leaf.attach(restored)
            #expect(try f.leaf.renderSettled() == .presented)
            try expectOnlyTheNewScreen(f)
        }
    }

    @Test func aMirrorRebuiltFromAReplayDrawsOnlyTheReplay() throws {
        let renderer = try Renderer()
        let replay = try helperScreen().vtReplay()
        for _ in 0..<20 {
            let f = try Fixture(renderer: renderer)
            try drawStaleMirror(on: f.leaf)
            let mirror = try Terminal(columns: 20, rows: 6, scrollbackLimitBytes: 0)
            mirror.write(replay)
            try f.leaf.attach(mirror)
            #expect(try f.leaf.renderSettled() == .presented)
            try expectOnlyTheNewScreen(f)
        }
    }

    @Test func reattachingTheSameTerminalRedrawsItWhole() throws {
        let f = try Fixture()
        f.terminal.write("\u{1b}[?25lsame")
        _ = try f.leaf.renderSettled()
        try f.leaf.attach(f.terminal)
        #expect(try f.leaf.renderSettled() == .presented)
        #expect(f.leaf.lastFrame.fullRebuild)
        let p = try f.pixels()
        #expect(inked(f, p, row: 0, columns: 4))
    }
}
