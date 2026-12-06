import CoreGraphics
import Testing
import PliDesign

/// The quit confirmation's lengths, words and colors are held to the sentences of SPEC 11.10.
@Suite struct QuitConfirmDesignTests {
    let section: String

    init() throws {
        section = try Spec().section("### 11.10 Quitting")
    }

    private func ratio(_ value: Double) -> String { String(format: "%.1f", value) }

    @Test func theCardIsSettingsFormAtASmallerSize() {
        let m = Metrics.QuitConfirm.self
        for phrase in [
            "\(written(m.width)) pt wide with \(written(m.padding)) pt of padding and the \(written(Metrics.cardRadius)) pt card radius",
            "New York \(written(Typography.display)) pt, `text`, on a \(written(m.titleLine)) pt line",
            "\(written(m.lineGap)) pt below it comes one line in SF Pro \(written(Typography.name)), `textDim`",
            "\(written(m.footGap)) pt below the line",
            "each \(written(m.button.width)) by \(written(m.button.height)) pt with the \(written(Metrics.ViewSwitch.radius)) pt radius and \(written(m.buttonGap)) pt apart",
            "The card is \(written(m.height)) pt tall",
        ] {
            #expect(section.contains(phrase), "11.10 should read: \(phrase)")
        }
        #expect(m.width == Metrics.Settings.width, "the card keeps settings' width, which the line fits")
        #expect(m.contentWidth == 432)
        #expect(m.height == 154)
    }

    @Test func theCardSharesSettingsLengthsAndKeepsItsOwnLine() {
        let m = Metrics.QuitConfirm.self
        #expect(m.padding == Metrics.Settings.padding)
        #expect(m.titleLine == Metrics.Settings.titleLine)
        #expect(m.footGap == Metrics.Settings.sectionGap)
        #expect(m.button == Metrics.Settings.doneSize)
        #expect(m.buttonGap == Metrics.Settings.actionGap)
        #expect(m.lineGap == 8 && m.line == 18)
    }

    @Test func theWordsAreWhatTheSpecQuotes() {
        for text in [QuitConfirmText.title, QuitConfirmText.line] {
            #expect(section.contains("\"\(text)\""), "11.10 should quote \(text)")
        }
        #expect(QuitConfirmText.title == "Quit pli?")
        #expect(QuitConfirmText.line == "Your sessions keep running, and pli picks them up when it opens again.")
        #expect(QuitConfirmText.cancel == "Cancel" && QuitConfirmText.quit == "Quit")
        #expect(section.contains("The line is \(written(QuitConfirmText.lineWidth)) pt wide, inside the \(written(Metrics.QuitConfirm.contentWidth)) pt content width"))
    }

    @Test(arguments: Appearance.allCases)
    func quitIsTheOneFilledControlAndItsLabelReadsOnTheFill(_ appearance: Appearance) {
        let colors = appearance.colors
        #expect(appearance.primaryFill == .text)
        #expect(appearance.primaryLabel == appearance.depth.overlayFill)
        let against = WCAG.contrast(colors[appearance.primaryFill], colors[appearance.primaryLabel])
        #expect(against >= 7, "the label reads \(against) to 1 on the fill, past the 4.5 to 1 floor")
        #expect(section.contains("\(ratio(against)) to 1"), "11.10 should carry \(ratio(against)) to 1")
    }

    @Test(arguments: Appearance.allCases)
    func theFillStandsOffTheCardItSitsOn(_ appearance: Appearance) {
        let colors = appearance.colors
        let card = colors[appearance.depth.overlayFill]
        #expect(WCAG.contrast(colors[appearance.primaryFill], card) >= 3, "a graphic holds 3 to 1 against its ground")
    }

    @Test func theFillDoesNotSpendTheAccent() {
        for appearance in Appearance.allCases { #expect(appearance.primaryFill != .accent) }
    }
}
