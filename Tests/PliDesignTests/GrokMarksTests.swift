import CoreGraphics
import Foundation
import PliDesign
import Testing

/// The seven Grok Bot marks (SPEC 11.16): Carbon's 32 grid with a 2-unit margin.
@Suite struct GrokMarksTests {
    @Test func theMarksRunInTheOrderABotTakesThem() {
        #expect(GrokMark.allCases == [.wedge, .orbit, .explore, .squares, .mast, .corner, .tab])
        #expect(GrokMark.allCases.map(\.rawValue) == ["wedge", "orbit", "explore", "squares", "mast", "corner", "tab"])
    }

    @Test(arguments: GrokMark.allCases)
    func everyMarkParsesInsideItsMargin(_ mark: GrokMark) throws {
        let box = try SVGPath.path(mark.pathData).boundingBoxOfPath
        #expect(!box.isEmpty, "\(mark)")
        #expect(box.minX >= 2 - 0.01 && box.minY >= 2 - 0.01, "\(mark): \(box)")
        #expect(box.maxX <= 30 + 0.01 && box.maxY <= 30 + 0.01, "\(mark): \(box)")
    }

    /// The marks fill even-odd, as the mock does, so a ring is a band of ink around ground.
    @Test func aRingIsHollowUnderEvenOdd() throws {
        let orbit = try SVGPath.path(GrokMark.orbit.pathData)
        #expect(orbit.contains(CGPoint(x: 16, y: 3), using: .evenOdd), "the ring's band is ink")
        #expect(!orbit.contains(CGPoint(x: 10, y: 10), using: .evenOdd), "inside the ring and outside the ellipse is ground")
        #expect(!orbit.contains(CGPoint(x: 16, y: 16), using: .evenOdd), "so is the ellipse's middle")
    }

    /// Tab's page is a 2-unit frame with three lines of text inside it and a solid thumb-index tab at its edge.
    @Test func tabIsAPageWithLinesAndASolidTab() throws {
        let page = try SVGPath.path(GrokMark.tab.pathData)
        #expect(page.contains(CGPoint(x: 3, y: 16), using: .evenOdd), "the page's edge is ink")
        #expect(!page.contains(CGPoint(x: 18, y: 25), using: .evenOdd), "inside the page is ground")
        for line in [CGPoint(x: 12, y: 11), CGPoint(x: 12, y: 16), CGPoint(x: 10, y: 21)] {
            #expect(page.contains(line, using: .evenOdd), "a line of text at \(line) is ink")
        }
        #expect(!page.contains(CGPoint(x: 15, y: 21), using: .evenOdd), "the last line runs short")
        #expect(page.contains(CGPoint(x: 27, y: 10), using: .evenOdd), "the tab is one solid shape")
        #expect(!page.contains(CGPoint(x: 27, y: 20), using: .evenOdd), "below the tab is ground")
    }
}
