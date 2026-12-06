import CoreGraphics
import Foundation
import Testing
import PliDesign

@Suite struct MotionTests {
    @Test func noSpringOvershoots() {
        #expect(Motion.relayout.bounce == 0)
        #expect(Motion.exit.bounce == 0)
    }

    @Test func exitsRunFasterThanEntrances() {
        #expect(Motion.exit.perceptualDuration < Motion.relayout.perceptualDuration)
    }

    @Test func theMarkCurveNeverRunsTimeBackward() {
        let curve = Motion.markCurve
        #expect((0...1).contains(curve.x1) && (0...1).contains(curve.x2))
    }

    @Test(arguments: Appearance.allCases)
    func aLiftedLeafShowsMoreOfItsContentThanAnInactiveOne(_ appearance: Appearance) {
        let inactive = Motion.inactiveScrim(appearance)
        #expect(Motion.liftedScrim < inactive && inactive < 1)
        #expect(Motion.liftedScrim > 0)
    }

    @Test func thePrimitivesAreTheOnesSectionTwelveOneWrites() throws {
        let rows = try Spec.rows(under: "| Primitive |", in: Spec().section("### 12.1 Primitives"))
        func row(_ name: String) throws -> String {
            try #require(rows.first { $0.first == name }, "12.1 has no \(name) row").joined(separator: " | ")
        }
        let relayout = Motion.relayout
        let exit = Motion.exit
        let curve = Motion.markCurve
        #expect(try row("Relayout spring").contains("perceptual \(written(relayout.perceptualDuration)) s, bounce \(written(relayout.bounce))"))
        #expect(try row("Exit fade").contains("perceptual \(written(exit.perceptualDuration)) s, bounce \(written(exit.bounce))"))
        #expect(try row("Mark transition").contains("\(milliseconds(Motion.markDuration)) ms on the swift curve"))
        #expect(try row("Mark transition").contains("controlPoints: \(curve.x1), \(curve.y1), \(curve.x2), \(curve.y2)"))
        #expect(try row("Lift").contains("after a \(milliseconds(Motion.liftDwell)) ms dwell"))
    }

    private func milliseconds(_ seconds: TimeInterval) -> Int {
        Int((seconds * 1000).rounded())
    }
}
