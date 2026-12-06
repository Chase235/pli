import AppKit
import PliDesign
import PliState
@testable import PliUI
import Testing

private func near(_ a: CGSize, _ b: CGSize) -> Bool {
    abs(a.width - b.width) < 0.001 && abs(a.height - b.height) < 0.001
}

private func elements(_ path: CGPath) -> [CGPathElementType] {
    var types: [CGPathElementType] = []
    path.applyWithBlock { types.append($0.pointee.type) }
    return types
}

@MainActor @Suite struct MarkLayerTests {
    private func mark(_ mark: Mark, _ appearance: Appearance = .graphite) -> MarkLayer {
        let layer = MarkLayer(mark: mark)
        layer.appearance = appearance
        layer.frame = CGRect(x: 0, y: 0, width: 11, height: 11)
        layer.layoutIfNeeded()
        return layer
    }

    @Test func aMarkIsSevenPointsSquareUntilPlaced() {
        #expect(MarkLayer(mark: .ring).bounds.size == CGSize(width: Metrics.Mark.diameter, height: Metrics.Mark.diameter))
    }

    @Test func eachMarkTakesItsShapeAndSizeCenteredInItsBounds() throws {
        let center = CGPoint(x: 5.5, y: 5.5)
        let dot = try #require(mark(.filledDot).shape.path)
        #expect(near(dot.boundingBoxOfPath.size, CGSize(width: 7, height: 7)))
        #expect(dot.contains(center, using: .evenOdd))
        let ring = try #require(mark(.ring).shape.path)
        #expect(near(ring.boundingBoxOfPath.size, CGSize(width: Metrics.Mark.diameter, height: Metrics.Mark.diameter)))
        #expect(!ring.contains(center, using: .evenOdd), "a ring is open in the middle")
        let stroke = Metrics.Mark.stroke
        #expect(ring.contains(CGPoint(x: 2 + stroke / 2, y: 5.5), using: .evenOdd), "\(stroke) pt of ring")
        #expect(!ring.contains(CGPoint(x: 2 + stroke + 0.1, y: 5.5), using: .evenOdd))
        let idle = try #require(mark(.smallDimDot).shape.path)
        #expect(near(idle.boundingBoxOfPath.size, CGSize(width: Metrics.Mark.idleDiameter, height: Metrics.Mark.idleDiameter)))
        let dash = try #require(mark(.dash).shape.path)
        let size = Metrics.Mark.dash
        #expect(dash.boundingBoxOfPath == CGRect(x: 5.5 - size.width / 2, y: 5.5 - size.height / 2, width: size.width, height: size.height))
        #expect(dash.contains(CGPoint(x: 5.5 - size.width / 2 + 0.05, y: 5.5 - size.height / 2 + 0.05), using: .evenOdd), "square ends")
        for path in [dot, ring, idle, dash] {
            #expect(abs(path.boundingBoxOfPath.midX - center.x) < 0.001 && abs(path.boundingBoxOfPath.midY - center.y) < 0.001)
        }
    }

    @Test func everyMarkSharesOneOutlineSoAChangeMorphs() throws {
        let shapes = try Mark.allCases.map { try #require(mark($0).shape.path) }
        let first = elements(shapes[0])
        #expect(!first.isEmpty)
        for path in shapes { #expect(elements(path) == first) }
    }

    @Test(arguments: Appearance.allCases)
    func workingAndWaitingTakeTextAndIdleAndExitedTakeTextDim(_ appearance: Appearance) {
        let tokens = AppearanceTokens.of(appearance)
        #expect(mark(.filledDot, appearance).shape.fillColor == tokens[.text])
        #expect(mark(.ring, appearance).shape.fillColor == tokens[.text])
        #expect(mark(.smallDimDot, appearance).shape.fillColor == tokens[.textDim])
        #expect(mark(.dash, appearance).shape.fillColor == tokens[.textDim])
        #expect(Mark.allCases.allSatisfy { $0.token != .accent }, "no mark uses the accent")
    }

    @Test func aNewAppearanceRecolorsAtOnce() {
        let layer = mark(.filledDot)
        layer.appearance = .day
        #expect(layer.shape.fillColor == AppearanceTokens.day[.text])
        #expect(layer.shape.animationKeys() == nil)
    }

    @Test func aChangeRunsTheMarkTransitionOnceAndNeverLoops() throws {
        let layer = mark(.filledDot)
        let before = layer.shape.path
        layer.setMark(.ring, animated: true)
        #expect(layer.mark == .ring)
        let keys = try #require(layer.shape.animationKeys())
        #expect(Set(keys) == ["pli.mark.path", "pli.mark.fill"])
        for key in keys {
            let animation = try #require(layer.shape.animation(forKey: key) as? CABasicAnimation)
            #expect(animation.duration == Motion.markDuration)
            #expect(animation.repeatCount == 0 && !animation.autoreverses)
            var points: [Float] = [0, 0, 0, 0]
            animation.timingFunction?.getControlPoint(at: 1, values: &points[0])
            animation.timingFunction?.getControlPoint(at: 2, values: &points[2])
            let curve = Motion.markCurve
            #expect(points == [curve.x1, curve.y1, curve.x2, curve.y2])
        }
        let path = try #require(layer.shape.animation(forKey: "pli.mark.path") as? CABasicAnimation)
        #expect((path.fromValue as! CGPath) == before)
        #expect(layer.shape.path == mark(.ring).shape.path, "the model holds the new mark")
    }

    @Test func aChangeInsideATransitionLandsAtOnce() {
        let layer = mark(.filledDot)
        layer.setMark(.ring, animated: true)
        layer.setMark(.smallDimDot, animated: true)
        #expect(layer.shape.animationKeys() == nil)
        #expect(layer.shape.path == mark(.smallDimDot).shape.path)
        #expect(layer.shape.fillColor == AppearanceTokens.graphite[.textDim])
    }

    @Test func aChangeNotAnimatedCuts() {
        let layer = mark(.filledDot)
        layer.setMark(.dash, animated: false)
        layer.frame = CGRect(x: 20, y: 20, width: 9, height: 9)
        layer.layoutIfNeeded()
        #expect(layer.shape.animationKeys() == nil)
        #expect(layer.animationKeys() == nil)
    }
}
