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
        #expect(Gauge.diameter(cardWidth: 240) == 84)
        #expect(Gauge.diameter(cardWidth: 228) == 84)
        #expect(Gauge.diameter(cardWidth: 216) == 78)
        #expect(Gauge.diameter(cardWidth: 200) == 70)
    }

    @Test func aWiderCardGrowsTheDialsJustShortOfTheirShare() {
        #expect(Gauge.diameter(cardWidth: 260) == 87, "the 14 inch display at full screen")
        #expect(Gauge.diameter(cardWidth: 371) == 135, "a display 2560 points wide")
        #expect(Gauge.diameter(cardWidth: 437) == 157, "and no larger than 157")
        #expect(Gauge.diameter(cardWidth: 600) == 157)
    }

    @Test func strokesAndTypeGrowWithTheDialAndNeverShrink() {
        #expect(Gauge.growth(84) == 1 && Gauge.growth(70) == 1)
        #expect(Gauge.growth(168) == 2)
    }

    @Test func theDialsSitTwentyTwoPointsApartAndTheBandIsTheirHeight() {
        #expect(Gauge.band(84) == 84 && Gauge.band(70) == 70)
        #expect(Gauge.gap == 22)
        #expect(Gauge.pairWidth(84) == 190)
        #expect(Gauge.pairWidth(70) == 162, "a shrunk pair keeps its gap")
        #expect(Gauge.pairWidth(168) == 380, "a grown pair grows its gap with it")
    }

    @Test func eachFaceSitsBehindItsRingWithAShadeFromAboveAndALiftAtItsFoot() {
        let light = Gauge.faceDepth(dark: false), dark = Gauge.faceDepth(dark: true)
        #expect(light.shade.offsetY == 2.5 && light.shade.blur == 7 && light.shade.alpha == 0.26)
        #expect(light.lift.offsetY == -1 && light.lift.blur == 2 && light.lift.alpha == 0.5)
        #expect(dark.shade.alpha == 0.6 && dark.lift.alpha == 0.06, "a dark face takes a deeper shade and a fainter lift")
    }

    @Test func majorsMarkEveryTenthAndTheLastFifthIsTheLimits() {
        #expect(Gauge.majors == [0, 0.1, 0.2, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8, 0.9, 1])
        #expect(Gauge.minors == [0.05, 0.15, 0.25, 0.35, 0.45, 0.55, 0.65, 0.75, 0.85, 0.95])
        #expect(Gauge.limitFrom == 0.8)
    }

    @Test func theLabelAndTheReadingSitInTheGapTheNeedleNeverCrosses() {
        // At zero and at full the needle lies 30 degrees below the horizontal, so a line `drop` below the hub meets it
        // `drop` / tan(30) out to either side. SF Pro's capitals stand 0.36 of the size above their centre line.
        let reach = { (drop: CGFloat) in drop / tan(CGFloat.pi / 6) }
        let labelTop = Gauge.labelDrop - 0.36 * Gauge.label
        #expect(reach(labelTop) > 16.5, "five capitals at 8.5 pt with 10 percent tracking")
        #expect(reach(Gauge.readingDrop - 0.36 * Gauge.numeral) > Gauge.readingWidth / 2)
        #expect(labelTop > Gauge.needleTail, "the tail clears the label when the needle stands at half")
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
