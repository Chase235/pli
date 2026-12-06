import Testing
import PliDesign

/// Each length is held to the sentence the spec states it in.
@Suite struct MetricsTests {
    let spec: Spec

    init() throws {
        spec = try Spec()
    }

    @Test func spaceIsWhatSectionFifteenThreeWrites() throws {
        let space = try spec.section("### 15.3 Space")
        let sidebar = Metrics.Sidebar.self
        let toggle = Metrics.ViewSwitch.self
        let phrases: [String] = [
            "The window inset and every gap are \(written(Metrics.inset)) pt.",
            "Every card has a \(written(Metrics.cardRadius)) pt radius with continuous corners.",
            "Each frame keeps \(written(Metrics.padding)) pt of padding on the left, right and bottom",
            "below a \(written(Metrics.strip)) pt label strip whose midline sits \(written(Metrics.strip / 2)) pt below",
            "The sidebar card keeps \(written(sidebar.padding)) pt of inner padding.",
            "Favorites sit on a \(written(sidebar.favoritePitch)) pt pitch.",
            "Frame rows are \(written(sidebar.leafRow)) pt tall on a \(written(sidebar.leafRowPitch)) pt pitch",
            "folder rows are \(written(sidebar.folderRow)) pt with their frames indented \(written(sidebar.memberIndent)) pt.",
            "The room switch is \(written(toggle.height)) pt tall with an \(written(toggle.radius)) pt radius",
            "its current segment is \(written(toggle.segmentHeight)) pt with a \(written(toggle.segmentRadius)) pt radius.",
            "take an \(written(sidebar.rowRadius)) pt radius",
            "the active row's fill sits \(written(sidebar.rowInset)) pt in from the card's sides",
            "The dot grid is \(written(Metrics.DotGrid.dot)) pt dots on a \(written(Metrics.DotGrid.pitch)) pt pitch.",
        ]
        for phrase in phrases {
            #expect(space.contains(phrase), "15.3 should read: \(phrase)")
        }
    }

    @Test func theLayoutRulesUseTheSameGeometry() throws {
        let rules = try spec.section("## 5. Layout engine")
        for phrase in [
            "`metrics.inset` (\(written(Metrics.inset)) pt)",
            "`metrics.gap` (\(written(Metrics.gap)) pt)",
            "`metrics.strip` (\(written(Metrics.strip)) pt)",
            "`metrics.padding` (\(written(Metrics.padding)) pt)",
            "`metrics.mark` (\(written(Metrics.Mark.diameter)) pt)",
        ] {
            #expect(rules.contains(phrase), "section 5 should read: \(phrase)")
        }
    }

    @Test func aCardsRadiusIsTwelveOrHalfItsShorterSideWhenThatIsLess() {
        #expect(Metrics.cardRadius(width: 400, height: 300) == 12)
        #expect(Metrics.cardRadius(width: 24, height: 90) == 12)
        #expect(Metrics.cardRadius(width: 23, height: 90) == 11.5)
        #expect(Metrics.cardRadius(width: 90, height: 8.5) == 4.25)
        #expect(Metrics.cardRadius(width: 8.5, height: 17) == 4.25)
        #expect(Metrics.cardRadius(width: 0, height: 17) == 0)
        #expect(Metrics.cardRadius(width: -3, height: 17) == 0)
    }

    @Test func theMiniatureAndTheRadiusAreWhatTheCanvasWrites() throws {
        let canvas = try spec.section("### 8.5 The canvas")
        #expect(canvas.contains("a \(written(Metrics.cardRadius)) pt radius (or half its shorter side when that is less"))
        #expect(canvas.contains("goes when under \(written(Metrics.Miniature.nameLeast)) pt (`Metrics.Miniature.nameLeast`)"))
        #expect(canvas.contains("the mark alone sits where the strip's mark sits, \(written(Metrics.strip / 2)) pt below the top"))
    }

    @Test func cardEdgesAreWhatTheCanvasWrites() throws {
        let canvas = try spec.section("### 8.5 The canvas")
        #expect(canvas.contains("a \(written(Metrics.hairline)) pt inside edge in `hairline`"))
        #expect(canvas.contains("carries a \(written(Metrics.activeEdge)) pt edge along its top side only"))
    }

    @Test func marksAreTheSizesTheirTableGives() throws {
        let marks = try spec.section("### 9.2 Marks")
        let mark = Metrics.Mark.self
        for phrase in [
            "| Filled dot | \(written(mark.diameter)) pt disc in `text` |",
            "| Ring | \(written(mark.diameter)) pt circle, \(written(mark.stroke)) pt stroke, in `text` |",
            "| Small dim dot | \(written(mark.idleDiameter)) pt disc in `textDim` |",
            "| Dash | \(written(mark.dash.width)) x \(written(mark.dash.height)) pt bar in `textDim` |",
        ] {
            #expect(marks.contains(phrase), "9.2 should read: \(phrase)")
        }
    }

    @Test func folderRowsCarryTheirPillAndTheirRise() throws {
        let folders = try spec.section("### 11.2 Folders")
        let pill = Metrics.CountPill.self
        #expect(folders.contains("a count pill \(written(pill.size.width)) x \(written(pill.size.height)) pt with a \(written(pill.radius)) pt radius"))
        #expect(folders.contains("they rise \(written(Metrics.liftRise)) pt at the lifted depth"))
    }

    @Test func theWordmarkAndItsPlateSitWhereSectionElevenSetsThem() throws {
        let sidebar = try spec.section("## 11. Sidebar")
        let wordmark = Metrics.Wordmark.self
        for phrase in [
            "\(wordmark.size.width) x \(wordmark.size.height) pt",
            "stop \(written(wordmark.clearance)) pt above the plate's top edge",
        ] {
            #expect(sidebar.contains(phrase), "11 should read: \(phrase)")
        }
    }
}
