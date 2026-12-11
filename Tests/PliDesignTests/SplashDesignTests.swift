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
        #expect(edges.map(\.0) == [0, t.fadeInEnd, t.firstEighthEnd, t.fullEnd, t.warmEnd])
        #expect(edges.map(\.1) == [t.fadeInEnd, t.firstEighthEnd, t.fullEnd, t.warmEnd, t.goneAt])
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

    @Test func theLogoSitsAtTheImagesCenter() {
        #expect(Splash.center == CGPoint(x: 360, y: 204))
        #expect(Splash.Loader.scale == 2)
        let loader = Splash.Loader.self
        #expect(abs(loader.origin.x + loader.size.width / 2 - 360) < 1e-9, "its box centers across")
        #expect(abs(loader.origin.y + Logo.baseline * loader.scale / 2 - 204) < 1e-9, "its letters' body centers down")
        for phrase in [
            "Logo A stands at the image's exact center, by the owner's call",
            "two points to a unit of its drawing, \(written((loader.size.width * 100).rounded() / 100)) pt wide",
            "its ink is white at \(written(loader.trackAlpha))",
            "The fill is `\(loader.fill)`",
            "warms to `\(loader.warmFill)`",
        ] {
            #expect(section.contains(phrase), "12.5 should read: \(phrase)")
        }
        #expect(!section.contains("glow") && !section.contains("halo") && !section.contains(" ring"), "the glow is gone, and so is the bar")
    }

    @Test func theShapesAreDaysRedBlueAndYellowAndReadOnTheFill() {
        let day = TerminalPalette.day.ansi
        #expect(Splash.Loader.hues == [day[1], day[4], day[3]])
        for hue in Splash.Loader.hues {
            for fill in [Splash.Loader.fill, Splash.Loader.warmFill] {
                #expect(WCAG.contrast(hue, fill) >= 3, "\(hue) on \(fill) holds the graphic floor")
            }
        }
    }

    @Test func theFillWarms() {
        func channels(_ color: SRGB) -> (Int, Int, Int) { (Int(color.red), Int(color.green), Int(color.blue)) }
        let (fr, fg, fb) = channels(Splash.Loader.fill)
        let (wr, wg, wb) = channels(Splash.Loader.warmFill)
        #expect(fr - fb < wr - wb, "red over blue grows toward the sky's amber")
        #expect(fg > wg)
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

    @Test func theFillWarmsFromTwoPointNineToThreePointFour() {
        let warmth = Splash.keyframes(.warmth)
        #expect(warmth.value(at: Splash.Time.fullEnd) == 0)
        #expect(warmth.value(at: Splash.Time.warmEnd) == 1)
        #expect(warmth.duration == Splash.Time.warmEnd)
        #expect(warmth.value(at: 3.1) > 0 && warmth.value(at: 3.1) < 1)
    }

    @Test func theSplashFadesInByPointTwoAndIsGoneByFour() {
        let opacity = Splash.keyframes(.opacity)
        #expect(opacity.value(at: 0) == 0)
        #expect(opacity.value(at: Splash.Time.fadeInEnd) == 1)
        #expect(opacity.value(at: Splash.Time.warmEnd) == 1)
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
            let moving = [after.fill != before.fill, after.warmth != before.warmth, after.opacity != before.opacity].filter { $0 }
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
