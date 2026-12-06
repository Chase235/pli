import CoreGraphics
import PliDesign
import Testing

/// The gauges' geometry and warning rule (SPEC 11.12).
@Suite struct GaugeMetricsTests {
    typealias Gauge = Metrics.Gauge

    @Test func theScaleRunsFromEightOClockToFour() {
        #expect(Gauge.angle(0) == -120)
        #expect(Gauge.angle(0.5) == 0)
        #expect(Gauge.angle(1) == 120)
        #expect(Gauge.angle(-0.2) == -120 && Gauge.angle(1.4) == 120, "shares outside the scale hold at its ends")
    }

    @Test func halfwayPointsStraightUpWithYGrowingDown() {
        let top = Gauge.point(0.5, radius: 40, center: CGPoint(x: 46, y: 46))
        #expect(abs(top.x - 46) < 1e-9 && abs(top.y - 6) < 1e-9)
        let zero = Gauge.point(0, radius: 40, center: CGPoint(x: 46, y: 46))
        #expect(zero.x < 46 && zero.y > 46, "zero sits low on the left")
    }

    @Test func aDialKeepsItsSizeUntilTheCardRunsShort() {
        #expect(Gauge.diameter(cardWidth: 260) == 92)
        #expect(Gauge.diameter(cardWidth: 247.5) == 92)
        #expect(Gauge.diameter(cardWidth: 216) == 86)
        #expect(Gauge.diameter(cardWidth: 200) == 78)
    }

    @Test func theBandHoldsTheCellTheGapTheResetLineAndTheUpdatedLine() {
        #expect(Gauge.updatedBaseline(92) == Gauge.resetBaseline(92) + 14)
        #expect(Gauge.band(92) == CGFloat(70 + 10 + 8 + 14 + 3))
        #expect(Gauge.cell(46) == 35)
    }

    @Test(arguments: [
        (0.79, 0.827, false),
        (0.62, 0.40, true),
        (0.49, 0.40, false),
        (1.0, 0.86, true),
        (0.20, 0.01, false),
    ])
    func warnsWhenSpentOrAheadOfTheWeek(used: Double, elapsed: Double, warns: Bool) {
        #expect(Gauge.warns(used: used, elapsed: elapsed) == warns)
    }

    @Test func thePaceMarkWaitsOutTheGuard() {
        #expect(!Gauge.showsPace(elapsed: 0.02))
        #expect(Gauge.showsPace(elapsed: 0.03))
    }
}
