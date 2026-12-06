import CoreGraphics
import Testing
import PliDesign

/// Settings' lengths are held to the sentences of SPEC 11.5.
@Suite struct SettingsDesignTests {
    let section: String

    init() throws {
        section = try Spec().section("### 11.5 Settings")
    }

    @Test func theCardAndItsTypeAreWhatTheSpecWrites() {
        let m = Metrics.Settings.self
        for phrase in [
            "\(written(m.width)) pt wide with \(written(m.padding)) pt of padding and the \(written(Metrics.cardRadius)) pt card radius",
            "New York \(written(Typography.display)) pt, `text`, with \(written(m.titleGap)) pt below it",
            "12 pt above their control, and sections are \(written(m.sectionGap)) pt apart",
            "SF Mono 11 and \(written(Typography.stepperValue))",
        ] {
            #expect(section.contains(phrase), "11.5 should read: \(phrase)")
        }
        #expect(m.labelGap == 12)
        #expect(Typography.label == 11 && Typography.name == 13 && Typography.data == 11)
    }

    @Test func theTilesAndTheirRingsAreWhatTheSpecWrites() {
        let m = Metrics.Settings.self
        for phrase in [
            "its icon at \(written(m.tile)) pt, \(written(m.tileGap)) pt apart, with the name \(written(m.nameGap)) pt below",
            "a \(written(m.chosenRing)) pt ring in `accent`, \(written(m.ringOffset)) pt outside the icon",
            "A hovered tile carries a \(written(m.hoverRing)) pt ring in `hairlineActive`",
        ] {
            #expect(section.contains(phrase), "11.5 should read: \(phrase)")
        }
    }

    @Test func theWordmarkHitAreaIsAtLeastFortyFourPoints() {
        #expect(Metrics.Settings.hit >= 44)
        #expect(section.contains("\(written(Metrics.Settings.hit)) pt each way at least"))
    }

    @Test func theWindowKeepsTheCardWholeWithItsMargin() {
        #expect(Metrics.Settings.windowMargin == 24)
        #expect(section.contains("\(written(Metrics.Settings.windowMargin)) pt of margin on each side"))
    }

    @Test func theCardFitsItsContentWidth() {
        let m = Metrics.Settings.self
        let tiles = 3 * m.tile + 2 * m.tileGap
        #expect(tiles <= m.contentWidth)
        #expect(m.contentWidth == 432)
    }

    @Test(arguments: Appearance.allCases)
    func theScrimIsTheBlurAndTintTheSpecWrites(_ appearance: Appearance) {
        let scrim = appearance.scrim
        #expect(section.contains("A blur of \(written(scrim.blur)) pt"))
        let tint = String(format: "%.2f", Double(scrim.tint))
        #expect(section.contains("\(tint) in \(appearance == .graphite ? "Graphite" : "Day")"), "tint \(tint)")
        #expect(scrim.tint > 0 && scrim.tint < 1)
    }
}
