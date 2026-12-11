import CoreGraphics
import Foundation
import PliDesign
import Testing

/// The plate under the wordmark at the sidebar's foot (SPEC 11.4): its size from the wordmark's height and the golden
/// ratio, its palette the opposite one, and the wordmark's optical center.
@Suite struct PlateMetricsTests {
    private func fixed(_ value: CGFloat, _ places: Int = 2) -> String {
        String(format: "%.\(places)f", Double(value))
    }

    @Test func theRatioIsTheGoldenRatio() {
        #expect(abs(Double(Metrics.Plate.ratio) - (1 + 5.0.squareRoot()) / 2) < 1e-12)
        #expect(abs(Double(Metrics.Plate.ratio) - 1.618033988749895) < 1e-12)
    }

    @Test func paddingAboveAndBelowIsPhiTimesTheWordmarksHeight() {
        let height = Metrics.Wordmark.size.height
        #expect(abs(Double(Metrics.Plate.padding) - 1.618033988749895 * Double(height)) < 1e-9)
        #expect(abs(Metrics.Plate.padding - 57.2) < 0.05, "the brief's 57.2 pt")
    }

    @Test func theHeightIsTheWordmarkAndItsPaddingAboveAndBelow() {
        let height = Metrics.Wordmark.size.height
        #expect(abs(Metrics.Plate.height - (height + 2 * Metrics.Plate.padding)) < 1e-9)
        #expect(abs(Metrics.Plate.height - 149.8) < 0.05, "the brief's 149.8 pt")
    }

    @Test func theOpticalCenterSitsInsideTheDrawingNearItsBoundingBoxCenter() {
        let size = Metrics.Wordmark.size
        let center = Metrics.Plate.opticalCenter
        #expect(center.x > 0 && center.x < size.width && center.y > 0 && center.y < size.height)
        let offset = Metrics.Plate.opticalOffset
        #expect(abs(offset.width - (center.x - size.width / 2)) < 1e-9)
        #expect(abs(offset.height - (center.y - size.height / 2)) < 1e-9)
        #expect(offset.width > 0 && offset.width < 6, "the frame's mass pulls the eye's center right of the box's")
        #expect(abs(offset.height) < 4)
    }

    @Test func thePlateTakesTheOppositePalette() {
        #expect(Appearance.graphite.opposite == .day)
        #expect(Appearance.day.opposite == .graphite)
        for appearance in Appearance.allCases { #expect(appearance.opposite.opposite == appearance) }
    }

    /// The wordmark is `text` on `surface` of the opposite palette, so Day's plate carries Graphite's pair and the
    /// reverse. Its hover is the opposite palette's `accentText`, held to the graphic floor.
    @Test(arguments: Appearance.allCases)
    func theWordmarkReadsOnThePlateAtRestAndOnHover(_ appearance: Appearance) {
        let plate = appearance.opposite.colors
        let rest = WCAG.contrast(plate.text, plate.surface)
        let hover = WCAG.contrast(plate.accentText, plate.surface)
        #expect(rest >= 4.5, "text on the plate reads \(rest) to 1 in \(appearance)")
        #expect(hover >= 3, "accentText on the plate reads \(hover) to 1 in \(appearance)")
    }

    @Test func sectionElevenFourWritesThePlate() throws {
        let section = try Spec().section("### 11.4 Wordmark")
        for phrase in [
            "\(fixed(Metrics.Wordmark.size.width)) x \(fixed(Metrics.Wordmark.size.height)) pt",
            "1.618 times its height, \(fixed(Metrics.Plate.padding)) pt each",
            "\(fixed(Metrics.Plate.height)) pt from its top edge to the card's bottom edge",
            "its optical center is \(fixed(Metrics.Plate.opticalCenter.x, 3)) pt across and \(fixed(Metrics.Plate.opticalCenter.y, 3)) pt down the drawing",
            "stop \(written(Metrics.Wordmark.clearance)) pt above the plate's top edge",
        ] {
            #expect(section.contains(phrase), "11.4 should read: \(phrase)")
        }
    }
}
