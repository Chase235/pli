import AppKit
import PliDesign
import PliProtocol
import PliState
import PliTerminal
@testable import PliUI
import Testing

private extension SRGB {
    var rgb: RGB { RGB(red: red, green: green, blue: blue) }
}

private extension RGB {
    func steps(from other: RGB) -> Int {
        max(abs(Int(red) - Int(other.red)), abs(Int(green) - Int(other.green)), abs(Int(blue) - Int(other.blue)))
    }
}

/// A sidebar line that must be cut short draws the front of its text, as the label strip does (SPEC 11.1 and 8.5). Core
/// Animation draws nothing for an attributed string that carries its own font once the line has to be truncated.
@MainActor @Suite struct SidebarRowTextTests {
    private let name = "pricing-work-for-the-spring-launch-of-the-ledger"

    private func summary() -> SessionSummary {
        SessionSummary(
            id: SessionID(), number: 3, repository: "atlas", worktree: name, isOnCanvas: true, isActive: false, mark: .smallDimDot, folder: nil)
    }

    /// The pixels drawn on line one, between the mark and the number, for a row `width` points across.
    private func ink(rowWidth width: CGFloat, appearance: Appearance) throws -> Int {
        let scene = CALayer()
        scene.frame = CGRect(x: 0, y: 0, width: width + 20, height: 46)
        let row = SidebarRowLayer()
        row.frame = CGRect(x: 10, y: 0, width: width, height: 46)
        scene.addSublayer(row)
        let item = SidebarRow(id: .frame(summary().id), content: .frame(summary(), indented: false))
        row.update(item, size: row.bounds.size, drawing: SidebarDrawing(palette: appearance, scale: 2))
        let ground = appearance.colors.bg
        let render = try LayerRender(scene, size: scene.bounds.size, scale: 2, ground: ground.cgColor())
        render.save("sidebar-row-\(Int(width))-\(appearance)")
        let sidebar = Metrics.Sidebar.self
        let inset = sidebar.padding - sidebar.rowInset
        let left = 10 + inset + Metrics.Mark.diameter + sidebar.markGap
        let number = SidebarText.width("3", font: Fonts.data)
        let right = 10 + width - inset - number - sidebar.nameGap
        var count = 0
        var y: CGFloat = 2
        while y < sidebar.firstLine + 10 {
            var x = left
            while x < right {
                if render[x, y].steps(from: ground.rgb) > 8 { count += 1 }
                x += 0.5
            }
            y += 0.5
        }
        return count
    }

    @Test(arguments: Appearance.allCases)
    func aNameWiderThanItsRowDrawsItsFrontAndNotNothing(_ appearance: Appearance) throws {
        let wide = try ink(rowWidth: 520, appearance: appearance)
        #expect(wide > 0, "the whole name draws in a wide row")
        for width in [260, 200, 150] as [CGFloat] {
            let narrow = try ink(rowWidth: width, appearance: appearance)
            #expect(narrow > 0, "a row \(width) pt across draws the front of a long name")
            #expect(narrow < wide, "and less of it than the wide row")
        }
    }

    @Test func aPlainTextLayerHoldsAPlainStringWithItsFaceAndColorOnTheLayer() {
        let layer = TextLayer()
        let color = AppearanceTokens.graphite[.text]
        layer.set("pricing work", font: Fonts.name, color: color, scale: 2)
        #expect(layer.string as? String == "pricing work")
        #expect((layer.font as? NSFont)?.fontName == Fonts.name.fontName)
        #expect(layer.fontSize == Fonts.name.pointSize)
        #expect(layer.foregroundColor == color)
        #expect(layer.truncationMode == .end)
    }

    @Test func aTrackedLabelKeepsItsTrackingAsAnAttributedString() throws {
        let layer = TextLayer()
        layer.set("Favorites", font: Fonts.label, color: AppearanceTokens.graphite[.textFaint], kern: Fonts.labelKern, scale: 2)
        let text = try #require(layer.string as? NSAttributedString)
        #expect(text.string == "Favorites")
        #expect(text.attribute(NSAttributedString.Key(kCTKernAttributeName as String), at: 0, effectiveRange: nil) as? CGFloat == Fonts.labelKern)
    }

    @Test func settingTheSameTextAgainChangesNothing() {
        let layer = TextLayer()
        let color = AppearanceTokens.graphite[.text]
        layer.set("pricing work", font: Fonts.name, color: color, scale: 2)
        layer.string = "left alone"
        layer.set("pricing work", font: Fonts.name, color: color, scale: 2)
        #expect(layer.string as? String == "left alone", "an unchanged line is not set again")
    }
}
