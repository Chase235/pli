import AppKit
import PliDesign
import PliTerminal
@testable import PliUI
import Testing

@Suite struct SVGPathDataTests {
    @Test func absoluteCommandsGiveTheirPoints() throws {
        let elements = try SVGPathData.parse("M1 2L3 4H5V6C7 8 9 10 11 12Z")
        #expect(elements == [
            .move(CGPoint(x: 1, y: 2)), .line(CGPoint(x: 3, y: 4)), .line(CGPoint(x: 5, y: 4)), .line(CGPoint(x: 5, y: 6)),
            .curve(CGPoint(x: 7, y: 8), CGPoint(x: 9, y: 10), CGPoint(x: 11, y: 12)), .close,
        ])
    }

    @Test func relativeCommandsCountFromTheCurrentPoint() throws {
        let elements = try SVGPathData.parse("m10 10 l5 0 h-2 v3 c1 1 2 2 3 3 z m1 1")
        #expect(elements == [
            .move(CGPoint(x: 10, y: 10)), .line(CGPoint(x: 15, y: 10)), .line(CGPoint(x: 13, y: 10)),
            .line(CGPoint(x: 13, y: 13)), .curve(CGPoint(x: 14, y: 14), CGPoint(x: 15, y: 15), CGPoint(x: 16, y: 16)), .close,
            .move(CGPoint(x: 11, y: 11)),
        ], "after a close the current point returns to the subpath's start")
    }

    @Test func numbersRunTogetherAsSVGAllows() throws {
        let elements = try SVGPathData.parse("M1-2.5.5 3e1L-.5-.5M1E-1,2e+1")
        #expect(elements == [
            .move(CGPoint(x: 1, y: -2.5)), .line(CGPoint(x: 0.5, y: 30)), .line(CGPoint(x: -0.5, y: -0.5)),
            .move(CGPoint(x: 0.1, y: 20)),
        ], "pairs after a move draw lines")
    }

    @Test func aCommandItCannotDrawOrAShortListIsRefused() {
        #expect(throws: SVGPathError.self) { try SVGPathData.parse("M0 0 Q1 1 2 2") }
        #expect(throws: SVGPathError.self) { try SVGPathData.parse("M0 0 L1") }
        #expect(throws: SVGPathError.self) { try SVGPathData.parse("L1 1") }
        #expect(throws: SVGPathError.self) { try SVGPathData.parse("M0 0 L1 x") }
    }
}

@MainActor @Suite struct WordmarkTests {
    /// The `d` attribute of each path in the source drawing, in order.
    private func sourcePaths() throws -> [String] {
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let svg = try String(contentsOf: root.appending(path: "Resources/pli-wordmark.svg"), encoding: .utf8)
        return svg.components(separatedBy: " d=\"").dropFirst().compactMap { $0.components(separatedBy: "\"").first }
    }

    @Test func theLettersAreTheSourcesPathsAsWritten() throws {
        let source = try sourcePaths()
        #expect(source.count == 3, "the p, the l and the i")
        #expect(WordmarkLayer.pathData == source)
    }

    @Test func theLogoFilesAreTheDrawingAtRest() throws {
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for file in LogoSVG.files {
            let text = try String(contentsOf: root.appending(path: file.path), encoding: .utf8)
            #expect(text == LogoSVG.document(fill: file.fill), "\(file.path) is stale: swift run pli-capture <root> logo")
        }
    }

    @Test func theFramesDataReadsBackAsTheFrame() throws {
        let frame = Logo.framePath(.rest)
        let read = SVGPathData.path(try SVGPathData.parse(LogoSVG.pathData(frame)))
        let (a, b) = (frame.boundingBoxOfPath, read.boundingBoxOfPath)
        #expect(abs(a.minX - b.minX) < 1e-3 && abs(a.maxX - b.maxX) < 1e-3 && abs(a.minY - b.minY) < 1e-3 && abs(a.maxY - b.maxY) < 1e-3)
        for point in [CGPoint(x: 70, y: 20), CGPoint(x: Logo.Frame.x + 12, y: 9), CGPoint(x: Logo.Frame.x + 22, y: 11.9)] {
            #expect(frame.contains(point) == read.contains(point), "\(point)")
        }
    }

    @Test func theLogoIsEightySevenByThirtyFivePoints() throws {
        let layer = WordmarkLayer()
        let size = Metrics.Wordmark.size
        #expect(abs(layer.bounds.width - size.width) < 0.005 && abs(layer.bounds.height - size.height) < 0.005)
        #expect(layer.bounds.origin == .zero)
        let box = try #require(layer.ink.path).boundingBoxOfPath
        #expect(abs(box.minX) < 0.005 && abs(box.minY) < 0.005)
        #expect(abs(box.maxX - size.width) < 0.005 && abs(box.maxY - size.height) < 0.005, "the frame's top right and the p's foot")
    }

    @Test func aScaleDrawsItLarger() throws {
        let layer = WordmarkLayer(scale: 2)
        #expect(abs(layer.bounds.width - 2 * Logo.size.width) < 1e-9)
        let box = try #require(layer.ink.path).boundingBoxOfPath
        #expect(abs(box.maxX - 2 * Logo.size.width) < 0.01 && abs(box.maxY - 2 * Logo.size.height) < 0.01)
    }

    @Test func theBowlOfThePAndThePromptAreOpen() throws {
        let path = try #require(WordmarkLayer().ink.path)
        #expect(!path.contains(CGPoint(x: 15, y: 17.5), using: .evenOdd), "the p's bowl")
        #expect(path.contains(CGPoint(x: 32, y: 14), using: .evenOdd), "the l's stem")
        #expect(path.contains(CGPoint(x: 43.5, y: 2.4), using: .evenOdd), "the i's dot")
        let chevron = Logo.shear(CGPoint(x: Logo.Frame.x + Logo.Frame.inset + Logo.Prompt.thickness / 2 + 0.3, y: Logo.Frame.inset + 0.5))
        #expect(!path.contains(chevron, using: .evenOdd), "the prompt is cut from the frame")
        #expect(path.contains(Logo.shear(CGPoint(x: Logo.Frame.x + 30, y: 20)), using: .evenOdd), "the frame's body")
    }

    @Test(arguments: Appearance.allCases)
    func itRestsInTextAndFillsInAccentTextWithoutAnimatingOnItsOwn(_ appearance: Appearance) {
        let layer = WordmarkLayer()
        layer.appearance = appearance == .graphite ? .day : .graphite
        layer.appearance = appearance
        let tokens = AppearanceTokens.of(appearance)
        #expect(layer.ink.fillColor == tokens[.text] && layer.fill.fillColor == tokens[.accentText])
        #expect(layer.color == tokens[.text])
        #expect(layer.marks.map(\.fillColor) == Logo.hues(onPlate: appearance).map { $0.cgColor() })
        #expect(layer.running.isEmpty && layer.animationKeys() == nil)
        layer.frame = CGRect(x: 10, y: 10, width: layer.bounds.width, height: layer.bounds.height)
        #expect(layer.running.isEmpty && layer.animationKeys() == nil)
        #expect(layer.action(forKey: "bounds") == nil && layer.ink.action(forKey: "fillColor") == nil)
    }

    @Test func atRestThePromptShowsAndNothingElse() throws {
        let layer = WordmarkLayer()
        #expect(layer.ink.path == WordmarkLayer.drawing(.rest))
        #expect(layer.marks.allSatisfy { $0.opacity == 0 })
        let behind = try #require(layer.behind.path).boundingBoxOfPath
        #expect(behind.width < 1 + Logo.slant * (Logo.descender + 2) + 1e-6, "the fill has nothing to show")
    }

    @Test func hoverPlaysTheRunOnceAndHoldsItsLastFrame() throws {
        let layer = WordmarkLayer()
        layer.isHighlighted = true
        let run = Logo.Run.hover
        #expect(Set(layer.running) == ["pli.logo.ink", "pli.logo.fill", "pli.logo.sweep", "pli.logo.fade", "pli.logo.land"])
        let sweep = try #require(layer.behind.animation(forKey: "pli.logo.sweep"))
        #expect(abs(sweep.duration - Logo.Run.hoverDuration) < 1e-9)
        #expect(layer.ink.path == WordmarkLayer.drawing(.done), "it holds the run's last frame")
        #expect(layer.marks.allSatisfy { $0.opacity == 1 })
        #expect(layer.color == layer.fill.fillColor)
        let land = try #require(layer.marks.last?.animation(forKey: "pli.logo.land"))
        #expect(abs(land.duration - ((run.landings.last ?? 0) + run.landing)) < 1e-9)
        layer.isHighlighted = false
        #expect(layer.running.isEmpty, "leaving cuts back to rest")
        #expect(layer.ink.path == WordmarkLayer.drawing(.rest) && layer.color == layer.ink.fillColor)
    }

    @Test func aClickStopsTheRunUntilTheHoverEnds() {
        let layer = WordmarkLayer()
        layer.isHighlighted = true
        layer.stopRun()
        #expect(layer.running.isEmpty && layer.ink.path == WordmarkLayer.drawing(.rest))
        layer.isHighlighted = false
        layer.isHighlighted = true
        #expect(!layer.running.isEmpty, "a new hover plays again")
    }

    @Test func underReduceMotionHoverShowsTheLastFrameWithoutMoving() {
        let layer = WordmarkLayer()
        layer.reducesMotion = { true }
        layer.isHighlighted = true
        #expect(layer.running.isEmpty)
        #expect(layer.ink.path == WordmarkLayer.drawing(.done) && layer.marks.allSatisfy { $0.opacity == 1 })
        #expect(layer.color == layer.fill.fillColor)
    }

    @Test(arguments: [false, true])
    func eitherTreeShowsTheDrawingUpright(_ flipped: Bool) throws {
        let layer = WordmarkLayer()
        layer.paint(ink: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1), fill: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1), hues: [])
        let scene = CALayer()
        scene.frame = CGRect(origin: .zero, size: layer.bounds.size)
        layer.frame = scene.bounds
        scene.addSublayer(layer)
        let render = try LayerRender(scene, size: scene.bounds.size, scale: 2, ground: CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1), flippedRoot: flipped)
        let ink = RGB(red: 0, green: 0, blue: 0), ground = RGB(red: 255, green: 255, blue: 255)
        #expect(render[3, 33] == ink, "the descender sits at the bottom")
        #expect(render[3, 2] == ground)
        #expect(render[Logo.size.width - 8, 3] == ink, "the frame's top right")
        #expect(render[Logo.size.width - 8, Logo.size.height - 2] == ground)
    }
}
