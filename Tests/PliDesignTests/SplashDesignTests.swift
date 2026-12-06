import CoreGraphics
import Foundation
import Testing
import PliDesign

/// SPEC 12.5's table and sentences, held to the constants, and the timeline as data.
@Suite struct SplashDesignTests {
    let section: String

    init() throws {
        section = try Spec().section("### 12.5 The launch splash")
    }

    @Test func theTableIsTheTimeline() throws {
        let rows = try Spec.rows(under: "| From | To | What happens |", in: section)
        let edges = rows.map { (Double($0[0].replacingOccurrences(of: " s", with: "")), Double($0[1].replacingOccurrences(of: " s", with: ""))) }
        let t = Splash.Time.self
        #expect(edges.map(\.0) == [0, t.fadeInEnd, t.firstEighthEnd, t.fullEnd, t.glowEnd])
        #expect(edges.map(\.1) == [t.fadeInEnd, t.firstEighthEnd, t.fullEnd, t.glowEnd, t.goneAt])
    }

    @Test func theSplashIsHeldFourSeconds() {
        #expect(Splash.Time.goneAt == 4.0)
        #expect(Splash.steps.last?.time == 4.0 && Splash.steps.first?.time == 0)
        #expect(section.contains("for 4.0 s, from its first frame to its last"))
    }

    @Test func theWindowIsTheImageInPointsWithItsCornersAndMargin() {
        #expect(Splash.size == CGSize(width: 720, height: 408))
        #expect(Splash.windowSize == CGSize(width: 720 + 128, height: 408 + 128))
        for phrase in [
            "the image, \(written(Splash.size.width)) x \(written(Splash.size.height)) pt",
            "continuous corners of \(written(Splash.cornerRadius)) pt (provisional)",
            "Clear margin of \(written(Splash.shadowMargin)) pt",
        ] {
            #expect(section.contains(phrase), "12.5 should read: \(phrase)")
        }
    }

    @Test func theShadowIsTheOverlayDepth() {
        #expect(Splash.shadow == Depth.graphite.overlay)
        #expect(Splash.shadow.count == 3)
        #expect(Splash.shadow.allSatisfy { $0.offsetY == $0.blur / 2 })
    }

    @Test func theBarSitsOnTheCrossingAndIsAsWideAsTheLineRunsInsideTheRing() {
        // The crossing as measured from the pixels of the 1440 x 816 file: 725.98 px across and 390.57 px down.
        #expect(abs(Splash.crossing.x - 725.98 / 2) < 0.1 && abs(Splash.crossing.y - 390.57 / 2) < 0.1)
        #expect(Splash.center == CGPoint(x: 360, y: 204))
        #expect(abs(Splash.crossingAboveCenter - 8.7) < 1e-9)
        #expect(abs(Splash.Bar.width - Splash.lineChord) < 0.1, "the bar is the circle's chord at the drawn line's height")
        #expect(Splash.Bar.width < Splash.innerCircleDiameter)
        #expect(Splash.Bar.height == 3)
        #expect(abs(Splash.innerCircleOffset.x) < 4 && abs(Splash.innerCircleOffset.y) < 4)
        #expect(abs(Splash.crossing.x - (Splash.center.x + Splash.innerCircleOffset.x)) < 0.1, "the lines cross on the ring's vertical")
        for phrase in [
            "The bar sits where the drawing's lines cross, by the owner's call",
            "\(written(Splash.crossing.x)) pt from the image's left and \(written(Splash.crossing.y)) pt from its top",
            "\(written((Splash.crossingAboveCenter * 10).rounded() / 10)) pt above it",
            "\(written(Splash.Bar.width)) pt, the circle's chord at the line's height",
            "\(written(Splash.Bar.width)) pt wide and \(written(Splash.Bar.height)) pt tall with round ends",
            "is \(written(Splash.innerCircleDiameter)) pt across",
            "The track is white at \(written(Splash.Bar.trackAlpha))",
            "The fill is `\(Splash.Bar.fill)`",
            "warms to `\(Splash.Bar.warmFill)`",
            "amber `\(Splash.Glow.color)`",
        ] {
            #expect(section.contains(phrase), "12.5 should read: \(phrase)")
        }
        #expect(section.contains("its center sits \(written(Splash.innerCircleOffset.x)) pt right"))
        #expect(section.contains("\(written(Splash.innerCircleOffset.y)) pt above"))
        #expect(!section.contains("exact center"))
    }

    @Test func theGlowIsFiveHalosOfTheBarsCapsuleThatFallOffInStrength() {
        let halos = Splash.Glow.halos
        #expect(halos.count == 5)
        #expect(zip(halos, halos.dropFirst()).allSatisfy { $0.spread < $1.spread && $0.blur < $1.blur && $0.alpha >= $1.alpha })
        #expect(halos.allSatisfy { (0...1).contains($0.alpha) && $0.shadowRadius == $0.blur / 2 })
        #expect(halos.first?.alpha == 1, "the nearest halo is at full strength, so the bloom reads at once")
        #expect(halos.last.map { $0.spread + $0.shadowRadius < Splash.innerCircleDiameter * 0.75 } == true, "the bloom stays inside the ring's reach")
        let spreads = halos.map { written($0.spread) }, blurs = halos.map { written($0.blur) }, alphas = halos.map { written($0.alpha) }
        func list(_ items: [String]) -> String { items.dropLast().joined(separator: ", ") + " and " + items[items.count - 1] }
        #expect(section.contains("five halos"))
        #expect(section.contains("outset by \(list(spreads)) pt"))
        #expect(section.contains("blurs of \(list(blurs))"))
        #expect(section.contains("strengths of \(list(alphas))"))
    }

    @Test func theFillWarmsAndTheGlowIsAmber() {
        func channels(_ color: SRGB) -> (Int, Int, Int) { (Int(color.red), Int(color.green), Int(color.blue)) }
        let (fr, fg, fb) = channels(Splash.Bar.fill)
        let (wr, wg, wb) = channels(Splash.Bar.warmFill)
        let (gr, gg, gb) = channels(Splash.Glow.color)
        #expect(fr - fb < wr - wb && wr - wb < gr - gb, "red over blue grows with each step toward amber")
        #expect(fg > wg && wg > gg)
        #expect(gr > gb)
    }

    @Test func theCurvesAreTheSwiftCurveAndOneNamedGap() {
        #expect(Splash.swiftCurve == Motion.markCurve)
        let slow = Splash.slowCurve
        #expect(section.contains("controlPoints: \(slow.x1), \(Int(slow.y1)), \(slow.x2), \(Int(slow.y2))"))
        for curve in [Splash.slowCurve, Splash.swiftCurve] {
            #expect((0...1).contains(curve.x1) && (0...1).contains(curve.x2), "time never runs backward")
            #expect((0...1).contains(curve.y1) && (0...1).contains(curve.y2), "no overshoot")
        }
    }

    @Test func theFirstEighthIsFilledByTwoPointTwoSeconds() {
        let fill = Splash.keyframes(.fill)
        #expect(fill.value(at: 0) == 0 && fill.value(at: Splash.Time.fadeInEnd) == 0)
        let eighth: CGFloat = 1.0 / 8.0
        #expect(Splash.firstShare == eighth)
        #expect(abs(fill.value(at: Splash.Time.firstEighthEnd) - eighth) < 1e-12)
        #expect(fill.value(at: 1.2) < 1.0 / 8.0 && fill.value(at: 1.2) > 0)
    }

    @Test func theBarIsFullByTwoPointNineSeconds() {
        let fill = Splash.keyframes(.fill)
        #expect(fill.value(at: Splash.Time.fullEnd) == 1)
        #expect(fill.duration == Splash.Time.fullEnd)
        #expect(fill.value(at: Splash.Time.fullEnd - 0.01) < 1)
        #expect(fill.value(at: 4) == 1)
    }

    @Test func theFillIsMonotonicAndTheRestIsMuchFasterThanTheFirstEighth() {
        let fill = Splash.keyframes(.fill)
        let times = stride(from: 0.0, through: 3.0, by: 0.01).map { $0 }
        let values = times.map(fill.value(at:))
        #expect(zip(values, values.dropFirst()).allSatisfy { $0 <= $1 })
        let slow = (1.0 / 8.0) / (Splash.Time.firstEighthEnd - Splash.Time.fadeInEnd)
        let fast = (7.0 / 8.0) / (Splash.Time.fullEnd - Splash.Time.firstEighthEnd)
        #expect(fast > 10 * slow)
    }

    @Test func theGlowGrowsFromTwoPointNineToThreePointFour() {
        let glow = Splash.keyframes(.glow)
        #expect(glow.value(at: Splash.Time.fullEnd) == 0)
        #expect(glow.value(at: Splash.Time.glowEnd) == 1)
        #expect(glow.duration == Splash.Time.glowEnd)
        #expect(glow.value(at: 3.1) > 0 && glow.value(at: 3.1) < 1)
        #expect(Splash.reducedGlowAt == Splash.Time.fullEnd)
    }

    @Test func theSplashFadesInByPointTwoAndIsGoneByFour() {
        let opacity = Splash.keyframes(.opacity)
        #expect(opacity.value(at: 0) == 0)
        #expect(opacity.value(at: Splash.Time.fadeInEnd) == 1)
        #expect(opacity.value(at: Splash.Time.glowEnd) == 1)
        #expect(opacity.value(at: Splash.Time.goneAt) == 0)
        #expect(opacity.duration == Splash.Time.goneAt)
    }

    @Test func eachSegmentHasOneCurveAndEveryStepRunsForward() {
        for channel in Splash.Channel.allCases {
            let keyframes = Splash.keyframes(channel)
            #expect(keyframes.curves.count == keyframes.times.count - 1)
            #expect(zip(keyframes.times, keyframes.times.dropFirst()).allSatisfy { $0 < $1 })
        }
    }

    @Test func onlyOneChannelMovesInAStretch() {
        for (before, after) in zip(Splash.steps, Splash.steps.dropFirst()) {
            let moving = [after.fill != before.fill, after.glow != before.glow, after.opacity != before.opacity].filter { $0 }
            #expect(moving.count <= 1, "the step at \(after.time) s moves more than one channel")
        }
    }

    @Test func aCurveSolvesTheCubicBezier() {
        let linear = TimingCurve(x1: 0, y1: 0, x2: 1, y2: 1)
        #expect(abs(linear.progress(at: 0.37) - 0.37) < 1e-6)
        #expect(Splash.swiftCurve.progress(at: 0) == 0 && abs(Splash.swiftCurve.progress(at: 1) - 1) < 1e-9)
        #expect(Splash.swiftCurve.progress(at: 0.3) > 0.3, "the swift curve lands softly, so it runs ahead")
        #expect(Splash.slowCurve.progress(at: 0.25) < 0.25 && abs(Splash.slowCurve.progress(at: 0.5) - 0.5) < 1e-3)
    }
}
