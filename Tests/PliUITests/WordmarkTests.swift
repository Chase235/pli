import AppKit
import PliDesign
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

    @Test func theLayerDrawsTheSourcesPathsAsWritten() throws {
        let source = try sourcePaths()
        #expect(source.count == 3, "the p, the l and the i")
        #expect(WordmarkLayer.pathData == source)
    }

    @Test func theDrawingIsFortySevenByThirtyFivePoints() throws {
        let layer = WordmarkLayer()
        let size = Metrics.Wordmark.size
        #expect(abs(layer.bounds.width - size.width) < 0.005 && abs(layer.bounds.height - size.height) < 0.005)
        #expect(layer.bounds.origin == .zero)
        let path = try #require(layer.path)
        #expect(abs(path.boundingBoxOfPath.width - size.width) < 0.005)
        #expect(abs(path.boundingBoxOfPath.height - size.height) < 0.005)
    }

    @Test func theBowlOfThePIsOpen() throws {
        let layer = WordmarkLayer()
        let parent = CALayer()
        parent.isGeometryFlipped = true
        parent.addSublayer(layer)
        layer.layoutIfNeeded()
        let path = try #require(layer.path)
        #expect(!path.contains(CGPoint(x: 15, y: 17.5), using: layer.fillRule == .evenOdd ? .evenOdd : .winding))
        #expect(path.contains(CGPoint(x: 32, y: 14)), "the l's stem")
        #expect(path.contains(CGPoint(x: 43.5, y: 2.4)), "the i's dot")
    }

    @Test(arguments: Appearance.allCases)
    func itFillsInTextAndInAccentTextWhenHighlightedWithoutAnimating(_ appearance: Appearance) {
        let layer = WordmarkLayer()
        layer.appearance = appearance == .graphite ? .day : .graphite
        layer.appearance = appearance
        #expect(layer.fillColor == AppearanceTokens.of(appearance)[.text])
        layer.isHighlighted = true
        #expect(layer.fillColor == AppearanceTokens.of(appearance)[.accentText])
        layer.isHighlighted = false
        #expect(layer.animationKeys() == nil)
        layer.frame = CGRect(x: 10, y: 10, width: layer.bounds.width, height: layer.bounds.height)
        #expect(layer.animationKeys() == nil)
        #expect(layer.action(forKey: "fillColor") == nil)
    }

    @Test func anUnflippedTreeTurnsTheDrawingUpright() throws {
        let flipped = CALayer(), upright = CALayer()
        flipped.isGeometryFlipped = true
        let down = WordmarkLayer(), up = WordmarkLayer()
        flipped.addSublayer(down)
        upright.addSublayer(up)
        down.layoutIfNeeded()
        up.layoutIfNeeded()
        let height = up.bounds.height
        let stem = CGPoint(x: 32, y: 14)
        #expect(try #require(down.path).contains(stem))
        #expect(try #require(up.path).contains(CGPoint(x: stem.x, y: height - stem.y)))
        #expect(!(try #require(up.path).contains(CGPoint(x: 3, y: 33))), "the descender sits at the bottom of the screen")
        #expect(try #require(up.path).contains(CGPoint(x: 3, y: height - 33)))
    }
}
