import AppKit
import PliDesign
import PliTerminal
@testable import PliUI
import Testing

private extension SRGB {
    var rgb: RGB { RGB(red: red, green: green, blue: blue) }
}

private func near(_ a: RGB, _ b: RGB, within steps: Int = 2) -> Bool {
    max(abs(Int(a.red) - Int(b.red)), abs(Int(a.green) - Int(b.green)), abs(Int(a.blue) - Int(b.blue))) <= steps
}

@MainActor @Suite struct DotGridTests {
    private func grid(_ appearance: Appearance, scale: CGFloat, size: CGSize) -> DotGridLayer {
        let layer = DotGridLayer()
        layer.scale = scale
        layer.appearance = appearance
        layer.frame = CGRect(origin: .zero, size: size)
        return layer
    }

    @Test(arguments: Appearance.allCases, [1.0, 2.0])
    func theTileHoldsOneDotOnTheGroundAtThePitch(_ appearance: Appearance, _ scale: CGFloat) throws {
        let tile = DotGridLayer.tile(appearance, scale: scale)
        #expect(tile.width == Int(Metrics.DotGrid.pitch * scale))
        #expect(tile.height == tile.width)
        let render = try LayerRender(
            { let layer = CALayer(); layer.contents = tile; layer.contentsScale = scale
                layer.frame = CGRect(x: 0, y: 0, width: 16, height: 16); return layer }(),
            size: CGSize(width: 16, height: 16), scale: scale, ground: CGColor(gray: 0.5, alpha: 1))
        let colors = appearance.colors
        if scale == 1 {
            // A 1.5 px dot at the middle of a pixel edge covers parts of the four pixels around it.
            #expect(!near(render[8, 8], colors.bg.rgb, within: 3), "the dot sits at the middle of its cell, \(render[8, 8])")
        } else {
            #expect(near(render[8, 8], colors.grid.rgb, within: 6), "the dot sits at the middle of its cell, \(render[8, 8])")
        }
        #expect(near(render[1, 1], colors.bg.rgb), "the cell is the ground, \(render[1, 1])")
        #expect(near(render[15, 8], colors.bg.rgb))
    }

    @Test(arguments: Appearance.allCases)
    func theDotsRepeatOnASixteenPointPitchFromTheTopLeft(_ appearance: Appearance) throws {
        // A height that is no multiple of the pitch shows which corner the pattern counts from.
        let size = CGSize(width: 330, height: 250)
        let layer = grid(appearance, scale: 2, size: size)
        let render = try LayerRender(layer, size: size, scale: 2, ground: CGColor(gray: 0.5, alpha: 1))
        render.save("dotgrid-\(appearance)")
        let colors = appearance.colors
        for column in [0, 1, 5, 19] {
            for row in [0, 1, 7, 14] {
                let point = (x: CGFloat(8 + 16 * column), y: CGFloat(8 + 16 * row))
                #expect(near(render[point.x, point.y], colors.grid.rgb, within: 6), "dot \(column), \(row) read \(render[point.x, point.y])")
                #expect(near(render[point.x + 8, point.y + 8], colors.bg.rgb), "between dots, \(column), \(row)")
            }
        }
        #expect(near(render[329, 249], colors.bg.rgb) || near(render[329, 249], colors.grid.rgb, within: 6))
    }

    @Test func itIsDrawnOnceAndOnlyAnAppearanceOrScaleChangeDrawsItAgain() {
        let layer = grid(.graphite, scale: 2, size: CGSize(width: 800, height: 600))
        let drawn = layer.tileBuilds
        layer.frame = CGRect(x: 0, y: 0, width: 1800, height: 1131)
        layer.layoutIfNeeded()
        layer.frame = CGRect(x: 0, y: 0, width: 640, height: 480)
        layer.layoutIfNeeded()
        layer.appearance = .graphite
        layer.scale = 2
        #expect(layer.tileBuilds == drawn, "a resize, or what already holds, draws nothing")
        layer.appearance = .day
        #expect(layer.tileBuilds == drawn + 1)
        layer.scale = 1
        #expect(layer.tileBuilds == drawn + 2)
        layer.scale = 1
        #expect(layer.tileBuilds == drawn + 2)
    }

    @Test func itNeverAnimatesAndNeverRasterizes() {
        let layer = grid(.graphite, scale: 2, size: CGSize(width: 800, height: 600))
        layer.appearance = .day
        layer.frame = CGRect(x: 10, y: 10, width: 700, height: 500)
        layer.layoutIfNeeded()
        #expect(layer.animationKeys() == nil)
        #expect(!layer.shouldRasterize)
        #expect(layer.isOpaque, "the tile carries the ground, so nothing blends")
        #expect(layer.shadowOpacity == 0)
    }
}

@MainActor @Suite struct DotGridViewTests {
    @Test func theViewFillsItsBoundsWithTheGridAndLetsClicksThrough() {
        let view = DotGridView(frame: NSRect(x: 0, y: 0, width: 640, height: 480))
        view.layoutSubtreeIfNeeded()
        #expect(view.isFlipped, "the pattern counts from the top left")
        #expect(view.grid.frame == view.bounds)
        #expect(view.hitTest(NSPoint(x: 10, y: 10)) == nil)
        view.frame = NSRect(x: 0, y: 0, width: 800, height: 500)
        view.layoutSubtreeIfNeeded()
        #expect(view.grid.frame == view.bounds)
        #expect(view.grid.tileBuilds == 1)
    }

    @Test func itFollowsTheAppearanceAndTheBackingScale() {
        let view = DotGridView(frame: NSRect(x: 0, y: 0, width: 640, height: 480))
        view.palette = .day
        #expect(view.grid.appearance == .day)
        view.backingScale = 1
        #expect(view.grid.scale == 1)
    }
}
