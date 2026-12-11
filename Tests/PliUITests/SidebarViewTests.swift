import AppKit
import PliDesign
import PliProtocol
import PliRender
import PliState
import PliTerminal
@testable import PliUI
import Testing

@MainActor @Suite struct SidebarViewTests {
    // PliState names the persisted choice of list SidebarView too, so a file that imports both qualifies the view.
    private func sidebar(_ size: CGSize = CGSize(width: 260, height: 900)) -> PliUI.SidebarView {
        let view = PliUI.SidebarView(frame: NSRect(origin: .zero, size: size))
        view.layoutSubtreeIfNeeded()
        view.cardView.card.layoutIfNeeded()
        return view
    }

    @Test func theCardFillsTheSidebarAtRest() {
        let view = sidebar()
        #expect(view.cardView.frame == view.bounds)
        #expect(view.cardView.card.bounds.size == view.bounds.size)
        #expect(view.cardView.card.level == .rest)
        #expect(!view.cardView.card.isActive && !view.cardView.card.fades)
        #expect(view.subviews.first === view.cardView, "every other part of the sidebar draws above the card")
    }

    @Test(arguments: [CGSize(width: 260, height: 900), CGSize(width: 373, height: 1420)])
    func theWordmarkSitsOnThePlateInTheCardsStack(_ size: CGSize) {
        let view = sidebar(size)
        let mark = view.wordmark
        #expect(mark.superlayer === view.plate)
        #expect(view.plate.superlayer === view.cardView.card.steadyContent)
        let offset = Metrics.Plate.opticalOffset.width
        #expect(abs(view.plate.frame.minX + mark.frame.midX + offset - size.width / 2) < 0.005, "its optical center on the card's axis")
        #expect(abs(mark.frame.width - Metrics.Wordmark.size.width) < 0.005, "it never scales with the sidebar")
        #expect(abs(mark.frame.height - Metrics.Wordmark.size.height) < 0.005)
    }

    @Test func theListStopsAboveThePlate() {
        let view = sidebar()
        let padding = Metrics.Sidebar.padding
        let area = view.listArea
        #expect(area.minX == padding && area.minY == padding)
        #expect(area.maxX == view.bounds.width - padding)
        #expect(abs(area.maxY - (view.plate.frame.minY - Metrics.Wordmark.clearance)) < 0.001)
    }

    @Test func aNewPaletteRecolorsTheCardAndTheWordmark() {
        let view = sidebar()
        view.palette = .day
        #expect(view.cardView.card.appearance == .day)
        #expect(view.wordmark.color == AppearanceTokens.graphite[.text], "Day's plate carries Graphite's pair")
        #expect(view.wordmark.animationKeys() == nil)
    }

    @Test func theCanvasHostsTheSidebarInItsLayoutRect() throws {
        _ = NSApplication.shared
        let harness = try Harness()
        let system = StubSystemAppearance(.graphite)
        let canvas = CanvasView(
            manager: harness.manager, driver: nil, appearance: AppearanceModel(system: system))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1800, height: 1131), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentView = canvas
        canvas.frame = NSRect(x: 0, y: 0, width: 1800, height: 1131)
        canvas.relayout()
        let geometry = try #require(canvas.geometry)
        #expect(canvas.sidebar.frame == geometry.sidebar)
        #expect(canvas.sidebar.palette == .graphite)
        canvas.appearanceModel.show(.day)
        #expect(canvas.sidebar.palette == .day)
    }

    /// Drawn by Core Animation, as the reference renders show it: the wordmark in the opposite palette's text on its plate.
    @Test(arguments: Appearance.allCases)
    func theWordmarkDrawsInTheOppositeTextOnThePlate(_ appearance: Appearance) throws {
        let view = sidebar(CGSize(width: 260, height: 300))
        view.palette = appearance
        let card = view.cardView.card
        let scene = CALayer()
        scene.frame = CGRect(x: 0, y: 0, width: 280, height: 320)
        card.removeFromSuperlayer()
        scene.addSublayer(card)
        card.frame = CGRect(x: 10, y: 10, width: 260, height: 300)
        let render = try LayerRender(scene, size: scene.bounds.size, scale: 2, ground: appearance.colors.bg.cgColor())
        render.save("sidebar-foot-\(appearance)")
        let mark = view.wordmark.frame.offsetBy(dx: 10 + view.plate.frame.minX, dy: 10 + view.plate.frame.minY)
        let text = appearance.opposite.colors.text
        let stem = render[mark.minX + 32, mark.minY + 14]
        #expect(stem == RGB(red: text.red, green: text.green, blue: text.blue), "the l's stem")
        let bowl = render[mark.minX + 15, mark.minY + 17.5]
        let surface = appearance.opposite.colors.surface
        #expect(bowl == RGB(red: surface.red, green: surface.green, blue: surface.blue), "the p's open bowl")
    }
}
