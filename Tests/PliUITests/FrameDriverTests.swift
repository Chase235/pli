import AppKit
import IOSurface
import PliProtocol
import PliRender
import PliTerminal
@testable import PliUI
import Testing

@MainActor @Suite struct FrameDriverTests {
    @MainActor
    private final class Stage {
        let driver: FrameDriver
        let window: NSWindow
        let surface = NSView(frame: NSRect(x: 0, y: 0, width: 80, height: 31))
        let host = CALayer()
        var terminal: Terminal?
        let id = SessionID()

        init() throws {
            _ = NSApplication.shared
            driver = FrameDriver(renderer: try Renderer())
            window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 100), styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            surface.wantsLayer = true
            host.frame = surface.bounds
            surface.layer?.addSublayer(host)
            window.contentView?.addSubview(surface)
            terminal = try Terminal(columns: 10, rows: 2, scrollbackLimitBytes: 0)
            let id = id
            driver.terminal = { [weak self] asked in asked == id ? self?.terminal : nil }
            driver.start(on: surface)
        }

        func show(active: Bool = true, width: Int = 160, height: Int = 62) throws {
            try driver.show(id, in: host, width: width, height: height, pointSize: 13, scale: 2, active: active)
        }

        var hosted: CALayer? { host.sublayers?.first }

        func close() {
            driver.stop()
            window.close()
        }
    }

    @Test func aDirtyLeafPresentsIntoItsHostedLayerThenTheLinkRests() throws {
        let stage = try Stage()
        defer { stage.close() }
        try stage.show()
        stage.terminal?.write("hello")
        #expect(stage.hosted?.frame == stage.host.bounds)
        #expect(stage.driver.wantsRefresh)
        #expect(stage.driver.refresh() == [stage.id])
        #expect(stage.hosted?.contents != nil)
        #expect(stage.hosted?.contentsScale == 2)
        #expect(stage.driver.refresh().isEmpty)
        #expect(!stage.driver.wantsRefresh)
        #expect(!stage.driver.isRunning)
        stage.driver.markDirty(stage.id)
        #expect(stage.driver.wantsRefresh)
    }

    @Test func aScreenOfNewGlyphsSpreadsOverRefreshesAndTheLinkRunsUntilItIsComplete() throws {
        let stage = try Stage()
        defer { stage.close() }
        let terminal = try Terminal(columns: 50, rows: 10, scrollbackLimitBytes: 0)
        stage.terminal = terminal
        try stage.show(width: 800, height: 310)
        var text = "\u{1b}[?25l"
        for index in 0..<225 {
            text.unicodeScalars.append(Unicode.Scalar(0x4E00 + UInt32(index))!)
            if index % 25 == 24, index < 224 { text += "\r\n" }
        }
        terminal.write(text)
        let before = stage.driver.renderer.atlas.count
        var made: [Int] = []
        while made.count < 20, stage.driver.wantsRefresh {
            let drew = stage.driver.refresh()
            guard drew == [stage.id] else { break }
            made.append(stage.driver.renderer.atlas.count - before - made.reduce(0, +))
        }
        #expect(made.count == (225 + FrameDriver.newGlyphsPerRefresh - 1) / FrameDriver.newGlyphsPerRefresh)
        #expect(made.allSatisfy { $0 <= FrameDriver.newGlyphsPerRefresh })
        #expect(stage.driver.renderer.atlas.count - before == 225, "made \(made) total \(stage.driver.renderer.atlas.count - before)")
        #expect(stage.driver.refresh().isEmpty)
        #expect(!stage.driver.wantsRefresh)
    }

    @Test func nothingDrawsWhilePliCannotDraw() throws {
        let stage = try Stage()
        defer { stage.close() }
        try stage.show(active: false)
        stage.driver.setCanDraw(false)
        #expect(!stage.driver.wantsRefresh)
        #expect(stage.driver.refresh().isEmpty)
        stage.driver.setCanDraw(true)
        #expect(stage.driver.refresh() == [stage.id])
    }

    @Test func aHiddenLeafIsForgottenAndLeavesItsHost() throws {
        let stage = try Stage()
        defer { stage.close() }
        try stage.show()
        stage.driver.hide(stage.id)
        #expect(stage.hosted == nil)
        #expect(stage.driver.refresh().isEmpty)
        #expect(try stage.driver.capture(stage.id) == nil)
    }

    @Test func aReplacedMirrorIsAttachedAndADroppedOneDetached() throws {
        let stage = try Stage()
        defer { stage.close() }
        try stage.show()
        stage.driver.refresh()
        let fresh = try Terminal(columns: 10, rows: 2, scrollbackLimitBytes: 0)
        fresh.write("\u{1b}[?25lnew")
        stage.terminal = fresh
        stage.driver.mirrorChanged(stage.id)
        #expect(stage.driver.refresh() == [stage.id])
        let image = try #require(try stage.driver.capture(stage.id))
        #expect(image.width == 160)
        stage.terminal = nil
        stage.driver.mirrorChanged(stage.id)
        #expect(stage.driver.refresh() == [stage.id])
    }

    @Test func aHeldLeafKeepsItsHeldScreenUntilTheHoldEnds() throws {
        let stage = try Stage()
        defer { stage.close() }
        try stage.show()
        let terminal = try #require(stage.terminal)
        let driver = stage.driver
        let id = stage.id
        terminal.onRenderHold = { held in driver.renderHold(id, held: held) }
        terminal.write("\u{1b}[?25lbefore")
        driver.refresh()
        terminal.write("\u{1b}[?2026h\u{1b}[2J")
        driver.markDirty(id)
        driver.refresh()
        let held = try #require(try driver.capture(id))
        terminal.write("\u{1b}[?2026l")
        driver.refresh()
        let live = try #require(try driver.capture(id))
        #expect(held.dataProvider?.data != live.dataProvider?.data)
    }

    @Test func aMovingLeafHoldsItsImageAnchoredAtTheEdgeNearerTheCursor() throws {
        let stage = try Stage()
        defer { stage.close() }
        try stage.show()
        stage.terminal?.write("\u{1b}[?25lbefore")
        stage.driver.refresh()
        let before = try #require(try stage.driver.capture(stage.id))
        stage.driver.hold(stage.id, anchor: .bottom)
        #expect(stage.driver.isHolding(stage.id))
        #expect(stage.hosted?.contentsGravity == .bottomLeft)
        stage.terminal?.write("\u{1b}[2Jafter")
        stage.driver.output(stage.id)
        stage.driver.refresh()
        #expect(try stage.driver.capture(stage.id)?.dataProvider?.data == before.dataProvider?.data)
    }

    @Test func aResizedLeafRevealsAtTheEndOfTheFirstHoldAfterTheResize() throws {
        let stage = try Stage()
        defer { stage.close() }
        try stage.show()
        let terminal = try #require(stage.terminal)
        let driver = stage.driver
        let id = stage.id
        terminal.onRenderHold = { held in driver.renderHold(id, held: held) }
        terminal.write("\u{1b}[?25lbefore")
        driver.refresh()
        let before = try #require(try driver.capture(id))
        try driver.show(id, in: stage.host, width: 240, height: 62, pointSize: 13, scale: 2, active: true)
        driver.resized(id)
        #expect(driver.isHolding(id))
        terminal.write("\u{1b}[?2026h\u{1b}[2J\u{1b}[Hredrawn")
        driver.output(id)
        driver.refresh()
        #expect(try driver.capture(id)?.dataProvider?.data == before.dataProvider?.data)
        terminal.write("\u{1b}[?2026l")
        #expect(!driver.isHolding(id))
        #expect(stage.hosted?.contentsGravity == .topLeft)
        #expect(driver.refresh() == [id])
        #expect(try driver.capture(id)?.width == 240)
    }

    @Test func aResizedLeafThatHearsNothingYetStaysHeldUntilTheCap() async throws {
        let stage = try Stage()
        defer { stage.close() }
        try stage.show()
        stage.terminal?.write("x")
        stage.driver.refresh()
        let start = ContinuousClock.now
        stage.driver.resized(stage.id)
        #expect(stage.driver.isHolding(stage.id))
        let deadline = try #require(stage.driver.revealDeadline(stage.id))
        #expect(deadline - start >= RevealGate.cap)
        #expect(await eventually(timeout: .seconds(1)) { !stage.driver.isHolding(stage.id) })
        #expect(stage.driver.revealDeadline(stage.id) == nil)
    }

    @Test func aResizedLeafRevealsOnceTheOutputAfterItGoesQuiet() async throws {
        let stage = try Stage()
        defer { stage.close() }
        try stage.show()
        stage.terminal?.write("x")
        stage.driver.refresh()
        stage.driver.resized(stage.id)
        let heard = ContinuousClock.now
        stage.terminal?.write("\u{1b}[Hredrawn")
        stage.driver.output(stage.id)
        #expect(stage.driver.isHolding(stage.id))
        let deadline = try #require(stage.driver.revealDeadline(stage.id))
        #expect(deadline >= heard + RevealGate.quiet)
        #expect(deadline < heard + RevealGate.cap)
        #expect(await eventually(timeout: .seconds(1)) { !stage.driver.isHolding(stage.id) })
        #expect(stage.driver.wantsRefresh)
    }

    @Test func aLeafThatShowedNothingYetIsNotHeld() throws {
        let stage = try Stage()
        defer { stage.close() }
        try stage.show()
        stage.driver.resized(stage.id)
        stage.driver.hold(stage.id, anchor: .top)
        #expect(!stage.driver.isHolding(stage.id))
    }

    @Test func hidingAHeldLeafDropsItsWake() throws {
        let stage = try Stage()
        defer { stage.close() }
        try stage.show()
        stage.terminal?.write("x")
        stage.driver.refresh()
        stage.driver.resized(stage.id)
        stage.driver.hide(stage.id)
        #expect(!stage.driver.isHolding(stage.id))
    }
}

private func purgeability(_ surface: IOSurfaceRef) -> UInt32 {
    var state: UInt32 = 0
    // 3 is kIOSurfacePurgeableKeepCurrent: report the state without changing it.
    IOSurfaceSetPurgeable(surface, 3, &state)
    return state
}

private func presented(_ layer: CALayer?) -> IOSurfaceRef? {
    guard let contents = layer?.contents as CFTypeRef?, CFGetTypeID(contents) == IOSurfaceGetTypeID() else { return nil }
    return unsafeDowncast(contents, to: IOSurfaceRef.self)
}

/// Renderer 0.2 in the app: SPEC 8.2's attach hold, settling and the CPU and GPU route, and SPEC 6.3's last image.
extension FrameDriverTests {
    @Test func theSurfaceOffScreenGoesVolatileOnTheRefreshAfterTheLastDraw() throws {
        let stage = try Stage()
        defer { stage.close() }
        try stage.show()
        stage.terminal?.write("\u{1b}[?25lone")
        #expect(stage.driver.refresh() == [stage.id])
        let first = try #require(presented(stage.hosted))
        stage.terminal?.write(" two")
        stage.driver.output(stage.id)
        #expect(stage.driver.refresh() == [stage.id])
        let second = try #require(presented(stage.hosted))
        #expect(first !== second)
        #expect(purgeability(first) == 0)
        #expect(stage.driver.refresh().isEmpty)
        #expect(purgeability(first) == 1)
        #expect(purgeability(second) == 0)
        #expect(!stage.driver.wantsRefresh)
    }

    @Test func aMirrorRestoredInsideAProgramsUpdateDrawsOnceItsHoldLapses() async throws {
        let stage = try Stage()
        defer { stage.close() }
        stage.driver.renderHoldLimit = .milliseconds(80)
        stage.terminal?.write("\u{1b}[?25l\u{1b}[?2026hhalf of an update")
        try stage.show()
        stage.driver.refresh()
        #expect(stage.hosted?.contents == nil)
        stage.driver.refresh()
        #expect(!stage.driver.wantsRefresh)
        #expect(await eventually(timeout: .seconds(2)) { stage.driver.wantsRefresh })
        #expect(stage.driver.refresh() == [stage.id])
        #expect(presented(stage.hosted) != nil)
    }

    @Test func oneChangedRowDrawsOnTheCPUAndAWholeScreenOnTheGPU() throws {
        let stage = try Stage()
        defer { stage.close() }
        let metrics = try CellMetrics(pointSize: 13, scale: 2)
        stage.terminal = try Terminal(columns: 40, rows: 20, scrollbackLimitBytes: 0)
        try stage.driver.show(
            stage.id, in: stage.host, width: 40 * metrics.width, height: 20 * metrics.height, pointSize: 13, scale: 2,
            active: true)
        stage.terminal?.write("\u{1b}[?25l" + (1 ... 20).map { "line \($0)" }.joined(separator: "\r\n"))
        stage.driver.refresh()
        #expect(stage.driver.lastFrame(stage.id)?.drewOnCPU == false)
        stage.terminal?.write("\u{1b}[1;1Hspinner a")
        stage.driver.output(stage.id)
        stage.driver.refresh()
        stage.terminal?.write("\u{1b}[1;1Hspinner b")
        stage.driver.output(stage.id)
        stage.driver.refresh()
        let frame = try #require(stage.driver.lastFrame(stage.id))
        #expect(frame.drewOnCPU)
        #expect((1 ... 2).contains(frame.rowsDrawn), "a surface also draws the rows it missed while the other drew: \(frame)")
        #expect(stage.driver.frames.cpu >= 1)
        #expect(stage.driver.frames.gpu >= 1)
    }

    @Test func aLeafThatComesBackShowsItsLastImageUntilItsScreenDraws() throws {
        let stage = try Stage()
        defer { stage.close() }
        try stage.show()
        stage.terminal?.write("\u{1b}[?25lbefore")
        stage.driver.refresh()
        let before = try #require(presented(stage.hosted))
        stage.driver.hide(stage.id)
        #expect(stage.hosted == nil)
        stage.terminal = nil
        try stage.show()
        let shown = try #require(presented(stage.hosted))
        #expect(shown === before, "the image on return is the surface that was presented, not a copy of it")
        #expect(purgeability(shown) == 0)
        stage.driver.refresh()
        #expect(presented(stage.hosted) === shown)

        let restored = try Terminal(columns: 10, rows: 2, scrollbackLimitBytes: 0)
        restored.write("\u{1b}[?25lafter")
        stage.terminal = restored
        stage.driver.mirrorChanged(stage.id)
        #expect(stage.driver.refresh() == [stage.id])
        #expect(presented(stage.hosted) != nil)
    }

    @Test func aLastImageStaysThroughAnAttachHoldAndGoesWithItsSession() async throws {
        let stage = try Stage()
        defer { stage.close() }
        stage.driver.renderHoldLimit = .milliseconds(80)
        try stage.show()
        stage.terminal?.write("\u{1b}[?25lbefore")
        stage.driver.refresh()
        stage.driver.hide(stage.id)
        let restored = try Terminal(columns: 10, rows: 2, scrollbackLimitBytes: 0)
        restored.write("\u{1b}[?25l\u{1b}[?2026hhalf")
        stage.terminal = restored
        try stage.show()
        let shown = try #require(presented(stage.hosted))
        stage.driver.refresh()
        stage.driver.refresh()
        #expect(presented(stage.hosted) === shown)
        #expect(!stage.driver.wantsRefresh)
        #expect(await eventually(timeout: .seconds(2)) { stage.driver.wantsRefresh })
        stage.driver.refresh()
        #expect(presented(stage.hosted) != nil)

        stage.driver.forget(stage.id)
        try stage.show()
        #expect(stage.hosted?.contents == nil)
        stage.driver.hide(stage.id)
        stage.driver.dropImages(except: [])
        try stage.show()
        #expect(stage.hosted?.contents == nil)
    }
}

/// SPEC 6.3 and 16.3: what frames off the canvas hold. Each keeps its last presented surface, marked volatile, and
/// only the most recent few keep one at all.
extension FrameDriverTests {
    @MainActor
    private final class Crowd {
        let driver: FrameDriver
        let window: NSWindow
        let surface = NSView(frame: NSRect(x: 0, y: 0, width: 80, height: 31))
        let ids: [SessionID]
        private var hosts: [SessionID: CALayer] = [:]
        private var terminals: [SessionID: Terminal] = [:]

        init(count: Int) throws {
            _ = NSApplication.shared
            driver = FrameDriver(renderer: try Renderer())
            window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 100), styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            surface.wantsLayer = true
            window.contentView?.addSubview(surface)
            ids = (0..<count).map { _ in SessionID() }
            for id in ids {
                let host = CALayer()
                host.frame = surface.bounds
                surface.layer?.addSublayer(host)
                hosts[id] = host
                let terminal = try Terminal(columns: 10, rows: 2, scrollbackLimitBytes: 0)
                terminal.write("\u{1b}[?25l\(id.uuid.uuidString.prefix(8))")
                terminals[id] = terminal
            }
            driver.terminal = { [weak self] id in self?.terminals[id] }
            driver.start(on: surface)
        }

        func show(_ id: SessionID) throws {
            try driver.show(id, in: hosts[id]!, width: 160, height: 62, pointSize: 13, scale: 2, active: true)
        }

        func hosted(_ id: SessionID) -> CALayer? { hosts[id]?.sublayers?.first }

        /// Draws the leaf's screen, then sends it off canvas.
        func drawAndLeave(_ id: SessionID) throws {
            try show(id)
            driver.refresh()
            driver.hide(id)
        }

        func close() {
            driver.stop()
            window.close()
        }
    }

    @Test func tenLeavesOffTheCanvasHoldOnlyTheMostRecentFewAsVolatileSurfaces() throws {
        let crowd = try Crowd(count: 10)
        defer { crowd.close() }
        for id in crowd.ids { try crowd.drawAndLeave(id) }
        let limit = FrameDriver.heldLimit
        #expect(limit < 10)
        #expect(crowd.driver.heldImages == Array(crowd.ids.suffix(limit)), "the most recent to leave stay, oldest first")
        for id in crowd.driver.heldImages {
            #expect(crowd.driver.heldImage(id)?.isVolatile == true)
        }
    }

    @Test func aLeafThatReturnsShowsItsImageAtOnceWhenHeldAndTheGroundWhenNot() throws {
        let crowd = try Crowd(count: 10)
        defer { crowd.close() }
        for id in crowd.ids { try crowd.drawAndLeave(id) }
        let newest = try #require(crowd.ids.last), oldest = try #require(crowd.ids.first)
        try crowd.show(newest)
        let shown = try #require(presented(crowd.hosted(newest)))
        #expect(purgeability(shown) == 0)
        try crowd.show(oldest)
        #expect(crowd.hosted(oldest)?.contents == nil, "nothing is held for it, so the card's ground shows until its screen draws")
        crowd.driver.refresh()
        #expect(presented(crowd.hosted(oldest)) != nil)
    }

    @Test func aLeafThatReturnsTakesItsImageOutOfTheHeldSet() throws {
        let crowd = try Crowd(count: 3)
        defer { crowd.close() }
        for id in crowd.ids { try crowd.drawAndLeave(id) }
        #expect(crowd.driver.heldImages == crowd.ids)
        try crowd.show(crowd.ids[1])
        #expect(crowd.driver.heldImages == [crowd.ids[0], crowd.ids[2]])
    }

    @Test func aSurfaceThePurgerTookShowsTheGroundOnReturn() throws {
        let crowd = try Crowd(count: 2)
        defer { crowd.close() }
        let id = crowd.ids[0]
        try crowd.drawAndLeave(id)
        let held = try #require(crowd.driver.heldImage(id))
        #expect(IOSurfaceSetPurgeable(held.surface, 2, nil) == KERN_SUCCESS)
        try crowd.show(id)
        #expect(crowd.hosted(id)?.contents == nil)
        crowd.driver.refresh()
        #expect(presented(crowd.hosted(id)) != nil, "the redraw runs as it does for any leaf")
    }

    @Test func aClosedSessionHoldsNothingAndNeverCopiesItsLastFrame() throws {
        let crowd = try Crowd(count: 2)
        defer { crowd.close() }
        let id = crowd.ids[0]
        try crowd.show(id)
        crowd.driver.refresh()
        crowd.driver.forget(id)
        #expect(crowd.driver.heldImages.isEmpty)
        try crowd.drawAndLeave(crowd.ids[1])
        #expect(crowd.driver.heldImages == [crowd.ids[1]])
        crowd.driver.dropImages(except: [])
        #expect(crowd.driver.heldImages.isEmpty)
    }
}
