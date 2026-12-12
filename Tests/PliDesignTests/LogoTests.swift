import CoreGraphics
import Foundation
import PliDesign
import Testing

/// Logo A's geometry and its session run, held to the letters they come from, as SPEC 11.4, 11.5 and 12.5 set them.
@Suite struct LogoTests {
    private let degrees = { (run: CGFloat) in atan(run) * 180 / .pi }

    @Test func theSlantIsTheLettersOwnTenAndAHalfDegrees() {
        let l = (37.6365 - 32.3991) / Logo.baseline
        let i = (45.7466 - 41.809) / (Logo.baseline - Logo.xHeight)
        #expect(abs(degrees(Logo.slant) - 10.50) < 0.01)
        #expect(abs(degrees(l) - degrees(i)) < 0.05, "the l and the i agree, so one slant serves both")
    }

    @Test func theFrameStandsAfterTheIByTheGoldenRatioTimesTheLToIGap() {
        #expect(abs(Logo.gap - 3.069) < 0.001)
        #expect(abs(Logo.frameGap / Logo.gap - 1.618) < 0.001)
        #expect(abs(Logo.frameGap - 4.965) < 0.001)
        let atBaseline = Logo.shear(CGPoint(x: Logo.Frame.x, y: Logo.baseline)).x
        #expect(abs(atBaseline - (41.809 + Logo.frameGap)) < 1e-9)
        let iAtXHeight = 41.809 + Logo.slant * (Logo.baseline - Logo.xHeight)
        let frameAtXHeight = Logo.shear(CGPoint(x: Logo.Frame.x, y: Logo.xHeight)).x
        #expect(abs(frameAtXHeight - iAtXHeight - Logo.frameGap) < 1e-9, "parallel to the i")
    }

    @Test func theFrameIsTheLsHeightAtFiveToFour() {
        #expect(Logo.Frame.height == Logo.baseline)
        #expect(abs(Logo.Frame.width / Logo.Frame.height - 1.25) < 1e-12)
        let box = Logo.framePath(.rest).boundingBoxOfPath
        #expect(abs(box.minY) < 1e-9 && abs(box.maxY - Logo.baseline) < 1e-9)
        #expect(abs(box.maxX - Logo.size.width) < 1e-9)
        let sharp = Logo.Frame.x + Logo.Frame.width + Logo.slant * Logo.Frame.height
        #expect(Logo.size.width < sharp && Logo.size.width > sharp - 1.5, "the curve keeps inside the sharp corner")
    }

    @Test func theSizeIsTheMetricsWordmarksToTheHundredth() {
        #expect(abs(Logo.size.width - Metrics.Wordmark.size.width) < 0.005, "drawn \(Logo.size.width)")
        #expect(abs(Logo.size.height - Metrics.Wordmark.size.height) < 0.005)
    }

    @Test func theCursorAndEveryLineShareTheChevronsStroke() {
        let arm = Logo.Prompt.thickness * sin(atan2(Logo.Prompt.height / 2, Logo.Prompt.width))
        #expect(abs(Logo.Prompt.stroke - arm) < 1e-12)
        #expect(abs(Logo.Prompt.cursorStart - 13.3) < 1e-9 && abs(Logo.Prompt.midline - 9.0) < 1e-9)
    }

    @Test func typingMovesTheCursorAlongAsTheWordsGrow() {
        var cursor = Logo.Prompt.cursorStart
        var written: CGFloat = 0
        for typed in 1...Logo.keyCount {
            let command = Logo.Screen(typed: typed, showsCursor: true, printed: 0).command
            let width = command.bars.map(\.width).reduce(0, +)
            #expect(command.cursor > cursor && width >= written, "key \(typed)")
            cursor = command.cursor
            written = width
        }
        let done = Logo.Screen.done.command
        #expect(done.bars.map(\.width) == Logo.words.map { $0.bar.width })
        #expect(abs(done.cursor - (Logo.words[1].bar.x + Logo.words[1].bar.width)) < 1e-9)
        #expect(Logo.Screen.rest.command.bars.isEmpty && Logo.Screen.rest.command.cursor == Logo.Prompt.cursorStart)
    }

    @Test func everyLineFitsInsideTheFrame() {
        for bar in Logo.words.map { $0.bar } + Logo.output {
            #expect(bar.x >= Logo.Frame.inset && bar.x + bar.width <= Logo.Frame.width - Logo.Frame.inset, "\(bar)")
        }
        let shapesRight = Logo.Shapes.x[2] + Logo.Shapes.triangleWidth
        #expect(shapesRight < Logo.Frame.width - Logo.Frame.inset)
        #expect(Logo.Shapes.midline + Logo.Shapes.size / 2 < Logo.Frame.height - Logo.Frame.radius / 2)
    }

    @Test func theDoneScreenCutsEveryLine() {
        let path = Logo.framePath(.done)
        for bar in Logo.words.map { $0.bar } + Logo.output {
            let center = Logo.shear(CGPoint(x: Logo.Frame.x + bar.x + bar.width / 2, y: bar.midline))
            #expect(!path.contains(center, using: .evenOdd), "\(bar) is cut")
            #expect(!path.contains(center, using: .winding), "and each hole winds against the outline")
        }
        let rest = Logo.framePath(.rest)
        let firstWord = Logo.words[0].bar
        #expect(rest.contains(Logo.shear(CGPoint(x: Logo.Frame.x + firstWord.x + 1, y: firstWord.midline)), using: .evenOdd))
    }

    @Test func theSweepRunsFromNothingToEverything() {
        let drawing = Logo.framePath(.rest).boundingBoxOfPath.union(CGRect(x: 0, y: 0, width: 47.05, height: Logo.descender))
        let none = Logo.sweepPath(0), all = Logo.sweepPath(1)
        var y: CGFloat = 0
        while y <= Logo.descender {
            var x: CGFloat = drawing.minX
            while x <= drawing.maxX {
                let point = CGPoint(x: x, y: y)
                let inside = Logo.unshear(point).x
                if inside > Logo.sweepStart + 0.01 { #expect(!none.contains(point), "\(point)") }
                if inside > Logo.sweepStart + 0.01, inside < Logo.sweepEnd - 0.01 { #expect(all.contains(point), "\(point)") }
                x += 1.7
            }
            y += 1.3
        }
        let half = Logo.sweepPath(0.5), rest = Logo.sweepPath(0.5, ahead: true)
        let edge = Logo.sweepStart + (Logo.sweepEnd - Logo.sweepStart) / 2
        for height in [0, Logo.baseline, Logo.descender] {
            let on = Logo.shear(CGPoint(x: edge, y: height))
            #expect(half.contains(CGPoint(x: on.x - 0.05, y: height)) && !half.contains(CGPoint(x: on.x + 0.05, y: height)), "the edge leans")
            #expect(rest.contains(CGPoint(x: on.x + 0.05, y: height)) && !rest.contains(CGPoint(x: on.x - 0.05, y: height)))
        }
        #expect(abs(Logo.sweepStart - Logo.slant * (Logo.descender - Logo.baseline)) < 1e-9, "the p's foot")
    }

    @Test func theSplashRunTypesInTheSlowEighthAndPrintsInTheFastPart() {
        let run = Logo.Run.splash
        #expect(run.duration == Splash.Time.fullEnd)
        #expect(zip(run.beats, run.beats.dropFirst()).allSatisfy { $0.time < $1.time })
        #expect(run.beats.first?.screen == .rest && run.beats.last?.screen == .done)
        for beat in run.beats where beat.screen.typed > 0 && beat.screen.showsCursor {
            #expect(beat.time > Splash.Time.fadeInEnd && beat.time < Splash.Time.firstEighthEnd, "typed at \(beat.time)")
        }
        for beat in run.beats where beat.screen.printed > 0 {
            #expect(beat.time > Splash.Time.firstEighthEnd && beat.time < Splash.Time.fullEnd, "printed at \(beat.time)")
        }
        #expect(run.screen(at: Splash.Time.firstEighthEnd) == Logo.Screen(typed: Logo.keyCount, showsCursor: false, printed: 0), "the command runs as the fast part starts")
    }

    @Test func theShapesAreTheLastToLandAndSettleAsTheSweepFills() {
        let run = Logo.Run.splash
        let lastBeat = run.beats.last?.time ?? 0
        #expect(run.landings.count == 3 && zip(run.landings, run.landings.dropFirst()).allSatisfy { $0 < $1 })
        #expect((run.landings.first ?? 0) > lastBeat, "after the output")
        let settled = (run.landings.last ?? 0) + run.landing
        #expect(settled <= Splash.Time.fullEnd && settled > Splash.Time.fullEnd - 0.05)
        #expect(run.landing == Motion.markDuration)
    }

    @Test func hoverPlaysTheSameRunInOnePointTwoSeconds() {
        let splash = Logo.Run.splash, hover = Logo.Run.hover
        #expect(abs(hover.duration - 1.2) < 1e-9)
        let factor = 1.2 / (Splash.Time.fullEnd - Splash.Time.fadeInEnd)
        #expect(hover.beats.map(\.screen) == splash.beats.map(\.screen))
        #expect(zip(hover.beats, splash.beats).allSatisfy { abs($0.time - max(0, $1.time - Splash.Time.fadeInEnd) * factor) < 1e-9 })
        #expect(hover.fill.times.first == 0 && hover.fill.values.first == 0)
        #expect(abs(hover.fill.value(at: (Splash.Time.firstEighthEnd - Splash.Time.fadeInEnd) * factor) - Splash.firstShare) < 1e-9)
        #expect(hover.fill.values.last == 1 && hover.fill.curves.count == hover.fill.times.count - 1)
        #expect(abs(hover.landing - Motion.markDuration * factor) < 1e-12)
    }

    @Test func thePlatesShapesAreTheRoomsRedBlueAndYellow() {
        let graphite = TerminalPalette.graphite.ansi, day = TerminalPalette.day.ansi
        #expect(Logo.hues(onPlate: .day) == [graphite[9], graphite[12], ColorTokens.graphite.accent], "Graphite's room, with its brass")
        #expect(Logo.hues(onPlate: .graphite) == [day[9], day[12], day[11]])
        for hue in Logo.hues(onPlate: .graphite) {
            #expect(WCAG.contrast(hue, ColorTokens.graphite.accentText) >= 3, "\(hue) reads on Graphite's brass")
        }
    }

    @Test func sectionsElevenAndTwelveWriteTheRun() throws {
        let spec = try Spec()
        let logo = try spec.section("### 11.4 Wordmark")
        for phrase in [
            "leans at the letters' 10.50 degrees",
            "\(String(format: "%.3f", Double(Logo.frameGap))) pt after the i",
            "continuous corners of \(written(Logo.Frame.radius)) pt",
        ] {
            #expect(logo.contains(phrase), "11.4 should read: \(phrase)")
        }
        let hover = try spec.section("### 11.5 Settings")
        #expect(hover.contains("plays once in \(written(CGFloat(Logo.Run.hoverDuration))) s"), "11.5 should give the hover run's length")
    }
}
