import AppKit
import PliDesign
@testable import PliUI
import Testing

@MainActor
struct HairlineButtonLayerTests {
    @Test func aDisabledButtonDimsItsLabel() throws {
        let tokens = Appearance.graphite.tokens
        let button = HairlineButtonLayer()
        button.update("Go", in: CGRect(x: 0, y: 0, width: 60, height: 26), enabled: false, tokens: tokens, scale: 2)
        let label = try #require(button.sublayers?.compactMap { $0 as? CATextLayer }.first)
        #expect(label.foregroundColor == tokens[.textDim])
        button.update("Go", in: CGRect(x: 0, y: 0, width: 60, height: 26), enabled: true, tokens: tokens, scale: 2)
        #expect(label.foregroundColor == tokens[.text])
    }
}
