import CoreGraphics
import PliDesign
import PliLayout
import PliProtocol
@testable import PliUI
import Testing

@Suite struct CanvasGeometryTests {
    private let ids = (0..<5).map { _ in SessionID() }

    private func grid(_ geometry: CanvasGeometry) -> [String] {
        geometry.placements.map { "\($0.size?.columns ?? 0)x\($0.size?.rows ?? 0)" }
    }

    /// The cell-snapped values in SPEC section 5's table, which PliLayout pins too.
    @Test func theFourteenInchHoldsThreeLeavesAtThirteenPoints() {
        let cell = CellPixels(width: 16, height: 31, scale: 2)
        let geometry = CanvasGeometry(window: CGSize(width: 1800, height: 1131), cell: cell, sessions: Array(ids.prefix(3)))
        #expect(geometry.cap == 10)
        #expect(geometry.textCap == 3)
        #expect(grid(geometry) == ["111x67", "66x40", "66x22"])
        #expect(geometry.placements.map(\.session) == Array(ids.prefix(3)))
        #expect(geometry.placements.map(\.slot) == [0, 1, 2])
        #expect(geometry.sidebar.width == 259.5)
        #expect(geometry.placements.first?.size?.cellWidth == 16)
        #expect(geometry.placements.first?.size?.cellHeight == 31)
    }

    @Test func withTheSidebarHiddenTheFramesRunAcrossTheWholeContentRect() {
        let cell = CellPixels(width: 16, height: 31, scale: 2)
        let geometry = CanvasGeometry(
            window: CGSize(width: 1800, height: 1131), cell: cell, sessions: Array(ids.prefix(3)), showsSidebar: false)
        #expect(!geometry.showsSidebar)
        #expect(geometry.canvas == CGRect(x: 10, y: 10, width: 1780, height: 1111))
        #expect(grid(geometry) == ["132x67", "79x40", "79x22"])
        #expect(geometry.cap == 10 && geometry.textCap == 3)
        #expect(CanvasGeometry(window: CGSize(width: 1800, height: 1131), cell: cell, sessions: []).showsSidebar)
    }

    /// The card is laid out at the width it has when it shows, then rests past the window's left edge, so showing it
    /// again slides it back the same distance.
    @Test func aHiddenSidebarRestsWholeAndClearPastTheWindowsLeftEdge() {
        let cell = CellPixels(width: 16, height: 31, scale: 2)
        let window = CGSize(width: 1800, height: 1131)
        let shown = CanvasGeometry(window: window, cell: cell, sessions: [])
        let hidden = CanvasGeometry(window: window, cell: cell, sessions: [], showsSidebar: false)
        #expect(hidden.sidebar.size == shown.sidebar.size)
        #expect(hidden.sidebar.minY == shown.sidebar.minY)
        #expect(hidden.sidebar.maxX == -Metrics.Sidebar.slideClearance)
        #expect(hidden.sidebar.maxX < 0, "no part of the card is inside the window")
    }

    @Test func aHiddenSidebarRaisesTheCapWhereTheSidebarLeftRoomForOneFrame() {
        let cell = CellPixels(width: 16, height: 31, scale: 2)
        let narrow = CGSize(width: 700, height: 900)
        #expect(CanvasGeometry(window: narrow, cell: cell, sessions: []).cap == 1)
        #expect(CanvasGeometry(window: narrow, cell: cell, sessions: [], showsSidebar: false).cap == 10)
    }

    @Test func theOdysseyHoldsThreeLeavesAtThirteenPoints() {
        let cell = CellPixels(width: 8, height: 15, scale: 1)
        let geometry = CanvasGeometry(window: CGSize(width: 2560, height: 1440), cell: cell, sessions: Array(ids.prefix(3)))
        #expect(geometry.cap == 10)
        #expect(geometry.textCap == 3)
        #expect(grid(geometry) == ["161x90", "97x54", "97x30"])
    }

    @Test func surfacesHoldTheirGridInWholePixels() throws {
        let cell = CellPixels(width: 16, height: 31, scale: 2)
        let geometry = CanvasGeometry(window: CGSize(width: 1800, height: 1131), cell: cell, sessions: Array(ids.prefix(2)))
        for placement in geometry.placements {
            let size = try #require(placement.size)
            let pixels = try #require(placement.surfacePixels)
            #expect(pixels.width == Int(size.columns) * 16)
            #expect(pixels.height == Int(size.rows) * 31)
            #expect(CGFloat(pixels.width) == placement.layout.grid.width * 2)
            #expect(CGFloat(pixels.height) == placement.layout.grid.height * 2)
        }
    }

    @Test func anEmptyCanvasStillReportsItsCapAndSidebar() {
        let cell = CellPixels(width: 16, height: 31, scale: 2)
        let geometry = CanvasGeometry(window: CGSize(width: 1800, height: 1131), cell: cell, sessions: [])
        #expect(geometry.placements.isEmpty)
        #expect(geometry.cap == 10)
        #expect(geometry.textCap == 3)
        #expect(geometry.sidebar.width > 0)
    }

    @Test func aWindowTooSmallForALeafPlacesNothing() {
        let cell = CellPixels(width: 16, height: 31, scale: 2)
        let geometry = CanvasGeometry(window: CGSize(width: 20, height: 10), cell: cell, sessions: Array(ids.prefix(2)))
        #expect(geometry.placements.isEmpty)
        #expect(geometry.cap == 0)
        #expect(geometry.textCap == 0)
    }

    /// The 14-inch cuts the slots after its second frame as miniatures, and a miniature draws no terminal.
    @Test func framesPastTheTextSlotsArePlacedAsMiniaturesWithNoTerminalSize() throws {
        let cell = CellPixels(width: 16, height: 31, scale: 2)
        let geometry = CanvasGeometry(window: CGSize(width: 1800, height: 1131), cell: cell, sessions: Array(ids.prefix(5)))
        #expect(geometry.placements.map(\.isMiniature) == [false, false, true, true, true])
        #expect(geometry.placements.map(\.slot) == [0, 1, 2, 3, 4])
        for placement in geometry.placements where placement.isMiniature {
            #expect(placement.size == nil && placement.surfacePixels == nil)
            #expect(placement.layout.grid.width > 0)
        }
        for placement in geometry.placements where !placement.isMiniature {
            #expect(placement.size != nil && placement.surfacePixels != nil)
        }
    }

    @Test func tenFramesPlaceOnEveryDisplayAndAnEleventhPlacesNone() {
        for (window, cell) in [
            (CGSize(width: 1800, height: 1131), CellPixels(width: 16, height: 31, scale: 2)),
            (CGSize(width: 2560, height: 1440), CellPixels(width: 8, height: 15, scale: 1)),
        ] {
            let ten = (0..<10).map { _ in SessionID() }
            let placed = CanvasGeometry(window: window, cell: cell, sessions: ten)
            #expect(placed.placements.count == 10)
            #expect(placed.placements.filter { !$0.isMiniature }.count <= placed.textCap)
            let eleven = CanvasGeometry(window: window, cell: cell, sessions: ten + [SessionID()])
            #expect(eleven.placements.isEmpty)
        }
    }

    @Test func theLayoutAndTheDesignAgreeOnTheCardMetrics() {
        let layout = LayoutMetrics.standard
        #expect(layout.strip == Metrics.strip && layout.gap == Metrics.gap && layout.padding == Metrics.padding)
        #expect(layout.inset == Metrics.inset && layout.mark == Metrics.Mark.diameter)
    }

    @Test func badInputGivesAnEmptyCanvasAndNoCrash() {
        for cell in [CellPixels(width: 0, height: 31, scale: 2), CellPixels(width: 16, height: 31, scale: 0)] {
            let geometry = CanvasGeometry(window: CGSize(width: 1800, height: 1131), cell: cell, sessions: ids)
            #expect(geometry.placements.isEmpty)
        }
        let nan = CanvasGeometry(window: CGSize(width: CGFloat.nan, height: 900), cell: CellPixels(width: 8, height: 15, scale: 1), sessions: ids)
        #expect(nan.placements.isEmpty)
    }

    @Test func moreSessionsThanTheLayoutTakesPlaceNone() {
        let cell = CellPixels(width: 8, height: 15, scale: 1)
        let many = (0..<(LayoutInput.maxLeaves + 1)).map { _ in SessionID() }
        let geometry = CanvasGeometry(window: CGSize(width: 2560, height: 1440), cell: cell, sessions: many)
        #expect(geometry.placements.isEmpty)
    }

    @Test func placementsLookUpBySession() {
        let cell = CellPixels(width: 8, height: 15, scale: 1)
        let geometry = CanvasGeometry(window: CGSize(width: 2560, height: 1440), cell: cell, sessions: Array(ids.prefix(3)))
        #expect(geometry.placement(for: ids[1])?.slot == 1)
        #expect(geometry.placement(for: ids[4]) == nil)
    }
}
