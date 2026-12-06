import CoreGraphics
import Testing
import PliDesign

@Suite struct DepthTests {
    @Test(arguments: Appearance.allCases)
    func everyLayerFallsStraightDownByHalfItsBlur(_ appearance: Appearance) {
        for level in Elevation.allCases {
            for layer in appearance.depth[level] {
                #expect(layer.offsetY == layer.blur / 2, "\(level): \(layer)")
                #expect(layer.spread >= 0, "\(level): \(layer)")
            }
        }
    }

    @Test(arguments: Appearance.allCases)
    func restAndLiftedTakeAContactAndAKeyLayerAndTheOverlayAddsAThird(_ appearance: Appearance) {
        #expect(Elevation.allCases.map { appearance.depth[$0].count } == [2, 2, 3])
    }

    @Test(arguments: Appearance.allCases)
    func eachLevelReachesFartherThanTheOneUnderIt(_ appearance: Appearance) {
        let reach = Elevation.allCases.map { level in appearance.depth[level].map(\.blur).max() ?? 0 }
        #expect(zip(reach, reach.dropFirst()).allSatisfy { $0 < $1 }, "\(reach)")
    }

    /// The key layer grows by the rise, so its edge stays put on the canvas while the leaf goes up.
    @Test(arguments: Appearance.allCases)
    func theLiftKeepsTheKeyShadowWhereItLay(_ appearance: Appearance) throws {
        let rest = try #require(appearance.depth.rest.last)
        let lifted = try #require(appearance.depth.lifted.last)
        #expect(lifted.offsetY == rest.offsetY + Metrics.liftRise)
    }

    @Test(arguments: Appearance.allCases)
    func graphiteCastsBlackAndDayCastsItsOwnInk(_ appearance: Appearance) {
        let ink = switch appearance {
        case .graphite: SRGB(hex: 0x000000)
        case .day: ColorTokens.day.text
        }
        for level in Elevation.allCases {
            #expect(appearance.depth[level].allSatisfy { $0.color == ink }, "\(level)")
        }
    }

    @Test(arguments: Appearance.allCases)
    func theHighlightIsAOnePointWhiteLineInsideTheTopEdge(_ appearance: Appearance) {
        let highlight = appearance.depth.highlight
        #expect(highlight.width == 1)
        #expect(highlight.color == SRGB(hex: 0xFFFFFF))
        #expect(highlight.alpha > 0 && highlight.alpha < 1)
    }

    @Test func theOverlayCardFillsAsSectionFifteenFourSays() throws {
        let depth = try Spec().section("### 15.4 Depth")
        let sentence = "The overlay's card fills with `\(Depth.graphite.overlayFill.rawValue)` in Graphite "
            + "and `\(Depth.day.overlayFill.rawValue)` in Day"
        #expect(depth.contains(sentence), "15.4 should read: \(sentence)")
    }

    @Test func theHighlightDescribesItselfAsCSSsInsetLine() {
        let highlight = Highlight(width: 1, color: SRGB(hex: 0xFFFFFF), alpha: 0.04)
        #expect(highlight.description == "inset 0 1 0 0 #FFFFFF 0.04")
    }

    @Test func coreAnimationsRadiusIsHalfTheBlur() {
        let layer = ShadowLayer(offsetY: 8, blur: 16, spread: 0, color: SRGB(hex: 0x000000), alpha: 0.4)
        #expect(layer.shadowRadius == 8)
    }

    @Test func aLayerDescribesItselfInTheSpecsNotation() {
        let layer = ShadowLayer(offsetY: 1, blur: 2, spread: 0, color: SRGB(hex: 0x38342F), alpha: 0.1)
        #expect(layer.description == "0 1 2 0 #38342F 0.10")
    }

    /// A failed expectation prints its layers, so a description that traps would turn the failure into a crash.
    @Test func aLengthNoIntegerCanHoldStillDescribesItself() {
        let black = SRGB(hex: 0x000000)
        let infinite = ShadowLayer(offsetY: .infinity, blur: 2, spread: 0, color: black, alpha: 0.4)
        let huge = ShadowLayer(offsetY: 1, blur: 1e19, spread: 0, color: black, alpha: 0.4)
        #expect(infinite.description == "0 inf 2 0 #000000 0.40")
        #expect(huge.description == "0 1 1e+19 0 #000000 0.40")
    }
}
