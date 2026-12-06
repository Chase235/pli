import CoreGraphics
import Testing
import PliLayout

@Suite struct InputTests {
    static let window = CGSize(width: 1800, height: 1131)
    static let cell = CGSize(width: 8, height: 15.5)

    @Test(arguments: [CGFloat.nan, .infinity, -.infinity, 0, -0.0, -1, 0.4, 8.5, 9, 1e300])
    func scaleThatIsNotAWholeNumberFromOneToEightIsInvalid(scale: CGFloat) {
        let out = layout(LayoutInput(window: Self.window, leafCount: 1, scale: scale))
        #expect(out.issue == .invalidScale)
        #expect(out.leaves.isEmpty)
        #expect(out.cap == 0)
        #expect(out.sidebar == .zero && out.canvas == .zero)
    }

    @Test(arguments: [
        CGSize(width: CGFloat.nan, height: 900),
        CGSize(width: 1200, height: CGFloat.infinity),
        CGSize(width: -CGFloat.infinity, height: CGFloat.nan),
        CGSize(width: -1, height: 900),
        CGSize(width: 1200, height: -0.5),
        CGSize(width: CGFloat.greatestFiniteMagnitude, height: 900),
    ])
    func windowThatIsNegativeOrNotFiniteIsInvalid(window: CGSize) {
        let out = layout(LayoutInput(window: window, leafCount: 1, scale: 2))
        #expect(out.issue == .invalidWindow)
        #expect(out.leaves.isEmpty)
        #expect(out.cap == 0)
        #expect(out.sidebar == .zero && out.canvas == .zero)
    }

    @Test func windowOverThePixelLimitIsInvalid() {
        let limit = CGFloat(LayoutInput.maxPixels)
        #expect(layout(LayoutInput(window: CGSize(width: limit + 1, height: 100), leafCount: 0, scale: 1)).issue == .invalidWindow)
        #expect(layout(LayoutInput(window: CGSize(width: 100, height: limit / 2 + 1), leafCount: 0, scale: 2)).issue == .invalidWindow)
        #expect(layout(LayoutInput(window: CGSize(width: limit, height: limit), leafCount: 0, scale: 1)).issue == nil)
    }

    @Test(arguments: [
        CGSize(width: 0, height: 15),
        CGSize(width: 8, height: -1),
        CGSize(width: CGFloat.nan, height: 15),
        CGSize(width: 8, height: CGFloat.infinity),
        CGSize(width: 0.2, height: 15),
        CGSize(width: 8, height: CGFloat(LayoutInput.maxPixels) + 1),
    ])
    func cellThatIsNotPositiveFiniteAndWithinTheLimitIsInvalid(cell: CGSize) {
        let out = layout(LayoutInput(window: Self.window, leafCount: 1, cell: cell, scale: 1))
        #expect(out.issue == .invalidCell)
        #expect(out.leaves.isEmpty)
        #expect(out.cap == 0)
    }

    static let offGrid: [(CGSize, CGFloat)] = [
        (CGSize(width: 8.036, height: 15.311), 1),
        (CGSize(width: 8, height: 15.5), 1),
        (CGSize(width: 8.25, height: 15.5), 2),
        (CGSize(width: 7.5, height: 14.1), 2),
        (CGSize(width: 8, height: 15.5), 3),
    ]

    static let onGrid: [(CGSize, CGFloat)] = [
        (CGSize(width: 8, height: 15.5), 2),
        (CGSize(width: 7.5, height: 14), 2),
        (CGSize(width: 8, height: 15), 1),
        (CGSize(width: 25.0 / 3, height: 47.0 / 3), 3),
        (CGSize(width: 8, height: 15.5), 2.4),
    ]

    /// Core Text measures SF Mono at 13 pt and 1x as 8.036 by 15.311 px, per section 5 of the
    /// native-geometry research. A grid counted at a rounded cell overflows its leaf when drawn at that one.
    @Test(arguments: offGrid)
    func cellOffTheDevicePixelGridIsInvalid(cell: CGSize, scale: CGFloat) {
        let out = layout(LayoutInput(window: Self.window, leafCount: 1, cell: cell, scale: scale))
        #expect(out.issue == .invalidCell)
        #expect(out.leaves.isEmpty)
        #expect(out.cap == 0)
    }

    @Test(arguments: onGrid)
    func cellOnTheDevicePixelGridLaysOutAtThatCell(cell: CGSize, scale: CGFloat) throws {
        let out = layout(LayoutInput(window: Self.window, leafCount: 1, cell: cell, scale: scale))
        let leaf = try #require(out.leaves.first)
        #expect(out.issue == nil)
        #expect(leaf.labelStrip.height == 48)
        #expect(abs(leaf.grid.width - CGFloat(leaf.columns) * cell.width) < 1e-9)
        #expect(abs(leaf.grid.height - CGFloat(leaf.rows) * cell.height) < 1e-9)
        #expect(leaf.grid.maxX <= leaf.frame.maxX - 20)
        #expect(leaf.grid.maxY <= leaf.frame.maxY - 20)
    }

    static var metrics: [WritableKeyPath<LayoutMetrics, CGFloat>] { [\.inset, \.gap, \.padding, \.strip] }

    /// 10.25 pt at 2x is 20.5 px, which rounds to 21 px, or 10.5 pt; at 1x, 9.5 pt rounds to 10.
    static let fractional: [(CGFloat, LayoutMetrics, LayoutMetrics)] = [
        (2, LayoutMetrics(inset: 10.25, gap: 9.8, padding: 20.2, strip: 47.75), LayoutMetrics(inset: 10.5)),
        (1, LayoutMetrics(inset: 10.5, gap: 9.5, padding: 19.4, strip: 47.6), LayoutMetrics(inset: 11, padding: 19)),
    ]

    @Test(arguments: fractional)
    func metricsRoundToWholeDevicePixelsAsTheWindowDoes(scale: CGFloat, given: LayoutMetrics, whole: LayoutMetrics) {
        var input = LayoutInput(window: Self.window, leafCount: 3, cell: CGSize(width: 8, height: 15), scale: scale)
        input.metrics = whole
        let expected = layout(input)
        input.metrics = given
        #expect(layout(input) == expected)
        #expect(expected.issue == nil && expected.leaves.count == 3)
        #expect(expected.sidebar.origin == CGPoint(x: whole.inset, y: whole.inset))
    }

    @Test(arguments: [CGFloat(-1), -0.0, -1e-300, -.infinity, .infinity, .nan])
    func metricUnderZeroOrNotFiniteCountsAsZero(value: CGFloat) {
        for metric in Self.metrics {
            var input = LayoutInput(window: Self.window, leafCount: 3, cell: Self.cell, scale: 2)
            let standard = layout(input)
            input.metrics[keyPath: metric] = 0
            let expected = layout(input)
            input.metrics[keyPath: metric] = value
            #expect(layout(input) == expected, "\(metric)")
            #expect(expected != standard, "\(metric)")
        }
    }

    /// The mark's width changes only which label a miniature shows, so six leaves on the 14-inch show it.
    @Test(arguments: [CGFloat(-1), -0.0, -1e-300, -.infinity, .infinity, .nan, 1e300])
    func markMetricThatCannotWorkIsClampedAndNeverTraps(value: CGFloat) {
        var input = LayoutInput(window: Self.window, leafCount: 6, cell: Self.cell, scale: 2)
        input.metrics.mark = value
        let out = layout(input)
        #expect(out.issue == nil || out.issue == .canvasTooSmall)
        #expect(out.cap >= out.textCap && out.textCap >= 1)
        #expect(TilingCheck(input)?.problems(out) == [])
    }

    @Test(arguments: [CGFloat(LayoutInput.maxPixels), 1e9, 1e300, .greatestFiniteMagnitude])
    func metricPastAnyWindowLeavesNoRoomAndNeverTraps(value: CGFloat) {
        for metric in Self.metrics {
            var input = LayoutInput(window: Self.window, leafCount: 1, cell: Self.cell, scale: 8)
            input.metrics[keyPath: metric] = value
            let out = layout(input)
            #expect(out.issue == .canvasTooSmall, "\(metric)")
            #expect(out.cap == 0 && out.leaves.isEmpty, "\(metric)")
        }
    }

    @Test(arguments: [Int.min, -1, LayoutInput.maxLeaves + 1, Int.max])
    func leafCountOutsideZeroToTheLimitIsInvalid(count: Int) {
        let out = layout(LayoutInput(window: Self.window, leafCount: count, cell: Self.cell, scale: 2))
        #expect(out.issue == .invalidLeafCount)
        #expect(out.leaves.isEmpty)
    }

    @Test(arguments: [(3, -1), (3, 3), (3, Int.max), (3, Int.min), (0, 1), (0, -1)])
    func activeIndexOutsideTheLeavesIsInvalid(count: Int, index: Int) {
        let out = layout(LayoutInput(window: Self.window, leafCount: count, activeIndex: index, cell: Self.cell, scale: 2))
        #expect(out.issue == .activeIndexOutOfRange)
        #expect(out.leaves.isEmpty)
        #expect(out.activeLeaf == nil)
    }

    @Test func checksRunInCaseOrder() {
        var input = LayoutInput(
            window: CGSize(width: CGFloat.nan, height: -1),
            leafCount: -1,
            activeIndex: -1,
            cell: CGSize(width: 0, height: 0),
            scale: .nan
        )
        #expect(layout(input).issue == .invalidScale)
        input.scale = 2
        #expect(layout(input).issue == .invalidWindow)
        input.window = Self.window
        #expect(layout(input).issue == .invalidCell)
        input.cell = Self.cell
        #expect(layout(input).issue == .invalidLeafCount)
        input.leafCount = 2
        #expect(layout(input).issue == .activeIndexOutOfRange)
        input.activeIndex = 1
        #expect(layout(input).issue == nil)
    }
}
