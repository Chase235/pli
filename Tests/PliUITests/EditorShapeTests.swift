import AppKit
import PliDesign
@testable import PliUI
import Testing

/// The rename field is the one fill in the sidebar that once stood square. It takes the system's continuous corners and a
/// hairline edge, in the app and in its capture alike.
@MainActor @Suite struct EditorShapeTests {
    @Test func theShapeIsRoundedWithAHairlineEdge() {
        let layer = CALayer()
        let tokens = Appearance.graphite.tokens
        EditorShape.apply(to: layer, tokens: tokens)
        #expect(layer.cornerRadius == Metrics.Sidebar.editorRadius && layer.cornerCurve == .continuous)
        #expect(layer.borderWidth == Metrics.hairline && layer.borderColor == tokens[.hairlineActive])
        #expect(layer.backgroundColor == tokens[.surfaceRaised])
        #expect(Metrics.Sidebar.editorRadius == 4)
    }

    @Test func theCaptureStandInTakesTheSameShape() {
        let tokens = Appearance.day.tokens
        let standIn = EditorStandIn(text: "cache-eviction", tokens: tokens, scale: 2)
        #expect(standIn.cornerRadius == Metrics.Sidebar.editorRadius && standIn.borderColor == tokens[.hairlineActive])
    }
}
