import IOSurface
import Metal
@testable import PliRender
import PliTerminal
import Testing

@Suite(.serialized) struct ResizeInFlightTests {
    /// A large leaf whose frames keep the shared queue busy, so a small leaf's frame is still
    /// waiting for the GPU when the test resizes it.
    private struct Load {
        let leaf: LeafRenderer
        let terminal: Terminal
        let screen: String

        init(renderer: Renderer) throws {
            let m = try CellMetrics(pointSize: 13, scale: 2)
            leaf = try LeafRenderer(renderer: renderer, pointSize: 13, scale: 2, width: 500 * m.width, height: 130 * m.height)
            terminal = try Terminal(columns: 500, rows: 130, scrollbackLimitBytes: 0)
            try leaf.attach(terminal)
            var text = "\u{1b}[?25l\u{1b}[H"
            for row in 0..<130 {
                text += "\u{1b}[4\(row % 7 + 1)m" + String(repeating: "W", count: 500)
                if row < 129 { text += "\r\n" }
            }
            screen = text
        }

        func queueWork() throws {
            for _ in 0..<3 {
                terminal.write(screen)
                _ = try leaf.renderSettled()
            }
        }
    }

    private func drain(_ renderer: Renderer) throws {
        let marker = try #require(renderer.queue.makeCommandBuffer())
        marker.commit()
        marker.waitUntilCompleted()
    }

    @Test func setSizeNeverRewritesAFrameStillOnTheGPU() throws {
        let renderer = try Renderer()
        let load = try Load(renderer: renderer)
        var corrupted = 0, trials = 0
        for _ in 0..<10 {
            let f = try Fixture(renderer: renderer)
            f.leaf.cpuRowLimit = 0
            f.terminal.write("\u{1b}[?25l\u{1b}[48;2;255;0;0mAAAAAAAAAA")
            try load.queueWork()
            guard try f.leaf.renderSettled() == .presented, let before = f.leaf.presentedSurface else { continue }
            trials += 1
            try f.leaf.setSize(width: f.leaf.width + 16, height: f.leaf.height, padding: f.padding)
            f.terminal.write("\u{1b}[0m\u{1b}[2J\u{1b}[4;1H\u{1b}[48;2;0;255;0mBBBBBBBBBB")
            _ = try f.leaf.renderSettled()
            try drain(renderer)
            let p = try Pixels(try Target.image(of: before))
            let red = p.count(in: f.cell(2, 0)) { $0.red > 150 && $0.green < 80 }
            let green = p.count(in: f.cell(2, 3)) { $0.green > 150 && $0.red < 80 }
            if red == 0 || green > 0 { corrupted += 1 }
        }
        #expect(trials == 10)
        #expect(corrupted == 0, "the frame before setSize drew the next frame's instances in \(corrupted) of \(trials)")
    }

    @Test func captureAfterSetSizeIsTheFrameBeforeIt() throws {
        let f = try Fixture()
        f.terminal.write("\u{1b}[?25l\u{1b}[48;2;255;0;0mAAAA")
        _ = try f.leaf.renderSettled()
        let width = f.leaf.width
        try f.leaf.setSize(width: width + 16, height: f.leaf.height, padding: f.padding)
        let image = try #require(try f.leaf.capture())
        #expect(image.width == width)
        #expect(try Pixels(image).count(in: f.cell(1, 0)) { $0.red > 150 && $0.green < 80 } > 0)
    }
}

/// SPEC 12.4: the first frame at a new size waited for the GPU to schedule a surface it had never seen, 5.7 ms in the
/// first swap of a run. A leaf about to change size makes that surface during the move and queues a clear of it.
@Suite(.serialized) struct PrepareSurfaceTests {
    @Test func preparingMakesTheNextSurfaceAtTheNewSizeAndLeavesTheScreenAlone() throws {
        let f = try Fixture()
        f.terminal.write("hello")
        _ = try f.leaf.renderSettled()
        let shown = try #require(f.leaf.presentedSurface)
        let (width, height) = (f.leaf.width + 32, f.leaf.height + 31)
        try f.leaf.prepare(width: width, height: height)
        #expect(f.leaf.presentedSurface === shown)
        let ready = try #require(f.leaf.preparedSurface)
        #expect(IOSurfaceGetWidth(ready) == width && IOSurfaceGetHeight(ready) == height)
        #expect(f.leaf.width == width && f.leaf.height == height)
    }

    @Test func theFirstFrameAtTheNewSizeDrawsIntoThePreparedSurfaceWhole() throws {
        let f = try Fixture()
        f.terminal.write("hello")
        _ = try f.leaf.renderSettled()
        try f.leaf.prepare(width: f.leaf.width + 32, height: f.leaf.height + 31)
        let ready = try #require(f.leaf.preparedSurface)
        #expect(try f.leaf.renderSettled() == .presented)
        #expect(f.leaf.presentedSurface === ready)
        #expect(f.leaf.lastFrame.fullRebuild)
        #expect(f.leaf.preparedSurface == nil)
        let p = try f.pixels()
        #expect(p.count(in: f.cell(0, 0, span: 5)) { $0 != pliBackground } > 0)
    }

    @Test func preparingTheSameSizeTwiceMakesOneSurface() throws {
        let f = try Fixture()
        _ = try f.leaf.renderSettled()
        try f.leaf.prepare(width: f.leaf.width + 32, height: f.leaf.height)
        let first = try #require(f.leaf.preparedSurface)
        try f.leaf.prepare(width: f.leaf.width, height: f.leaf.height)
        #expect(f.leaf.preparedSurface === first)
    }

    @Test func aLeafThatNeverDrewHasNothingToPrepare() throws {
        let f = try Fixture()
        #expect(f.leaf.preparedSurface == nil)
    }
}
