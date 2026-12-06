import CoreGraphics
import PliDesign
import Testing

@Suite struct SidebarMetricsTests {
    @Test func spacingInsideTheCardIsWhatSectionFifteenThreeWrites() throws {
        let space = try Spec().section("### 15.3 Space")
        let sidebar = Metrics.Sidebar.self
        for phrase in [
            "the \"Favorites\" label takes an \(written(sidebar.labelRow)) pt line and sits \(written(sidebar.labelGap)) pt above the first favorite",
            "the room switch sits \(written(sidebar.sectionGap)) pt below the last favorite",
            "the list starts \(written(sidebar.listGap)) pt below the switch",
            "A folder's members start \(written(sidebar.folderTail)) pt below its row",
            "the next folder starts \(written(sidebar.groupGap)) pt below the last member",
            "the loose frames start \(written(sidebar.sectionGap)) pt below the last folder",
            "center \(written(sidebar.firstLine)) pt and \(written(sidebar.secondLine)) pt below the row's top",
            "A mark sits \(written(sidebar.markGap)) pt before its name",
            "a folder's count pill \(written(sidebar.pillGap)) pt after its name",
            "the focus ring is \(written(sidebar.focusRing)) pt",
            "The rename field is \(written(sidebar.editorHeight)) pt tall and its text sits \(written(sidebar.editorTextInset)) pt inside its edge",
            "A hidden sidebar rests \(written(sidebar.slideClearance)) pt past the window's left edge",
        ] {
            #expect(space.contains(phrase), "15.3 should read: \(phrase)")
        }
    }

    /// The card slides out on the relayout spring and hides once it settles, so its shadow must be clear of the window
    /// by then, and the clearance keeps it clear on both palettes.
    @Test(arguments: Appearance.allCases)
    func aHiddenSidebarsRestingPlaceClearsItsRestShadow(_ appearance: Appearance) {
        let reach: CGFloat = appearance.depth.rest.map { abs($0.offsetY) + $0.blur + max($0.spread, 0) }.max() ?? 0
        #expect(Metrics.Sidebar.slideClearance >= reach, "rest shadow reaches \(reach) pt")
    }

    @Test func theRenameFieldFitsLineOneWithoutReachingLineTwo() {
        let sidebar = Metrics.Sidebar.self
        #expect(sidebar.firstLine - sidebar.editorHeight / 2 >= 0, "it stays inside the row")
        #expect(sidebar.firstLine + sidebar.editorHeight / 2 <= sidebar.secondLine, "it ends above line two's center")
        #expect(sidebar.editorTextInset > 0)
    }

    /// The rename field's selection takes `hairlineActive`, as the palette's field does, and the name keeps `text` on it.
    @Test(arguments: Appearance.allCases)
    func theNameReadsOnItsSelectionAndTheFieldReadsOnItsGround(_ appearance: Appearance) {
        let colors = appearance.colors
        #expect(WCAG.contrast(colors[.text], colors[.hairlineActive]) >= 4.5)
        #expect(WCAG.contrast(colors[.text], colors[.surfaceRaised]) >= 4.5)
    }

    @Test func aFrameRowsLinesFitInsideItsHeight() {
        let sidebar = Metrics.Sidebar.self
        #expect(sidebar.firstLine < sidebar.secondLine)
        #expect(sidebar.secondLine < sidebar.leafRow)
        #expect(sidebar.leafRowPitch >= sidebar.leafRow)
    }
}
