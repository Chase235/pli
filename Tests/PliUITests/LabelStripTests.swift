import AppKit
import PliDesign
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

/// SPEC 8.5: the name after the mark, shortened at its end when the strip is too narrow for it.
@MainActor @Suite struct LabelStripTests {
    private let name = "atlas / onboarding-flow"

    /// How many pixels in the name layer's frame differ from the ground, drawn by Core Animation.
    private func ink(stripWidth: CGFloat, name: String, appearance: Appearance = .graphite) throws -> (ink: Int, frame: CGRect) {
        let scene = CALayer()
        scene.frame = CGRect(x: 0, y: 0, width: stripWidth + 40, height: 48)
        let content = CALayer()
        let steady = CALayer()
        scene.addSublayer(content)
        scene.addSublayer(steady)
        let strip = LabelStrip(content: content, steady: steady)
        strip.appearance = appearance
        strip.name = name
        strip.layout(in: CGRect(x: 20, y: 0, width: stripWidth, height: 48))
        let ground = appearance.colors.bg
        let render = try LayerRender(scene, size: scene.bounds.size, scale: 2, ground: ground.cgColor())
        render.save("label-strip-\(Int(stripWidth))-\(appearance)")
        let frame = strip.nameLayer.frame
        var count = 0
        var y = frame.minY
        while y < frame.maxY {
            var x = frame.minX
            while x < frame.maxX {
                if render[x, y].steps(from: ground.rgb) > 8 { count += 1 }
                x += 0.5
            }
            y += 0.5
        }
        return (count, frame)
    }

    @Test(arguments: Appearance.allCases)
    func aNameWiderThanItsLayerDrawsItsFrontAndNotNothing(_ appearance: Appearance) throws {
        let wide = try ink(stripWidth: 400, name: name, appearance: appearance)
        #expect(wide.ink > 0, "the full name draws")
        for width in [216, 180, 150] as [CGFloat] {
            let narrow = try ink(stripWidth: width, name: name, appearance: appearance)
            #expect(narrow.frame.width < 8 * CGFloat(name.count), "the strip at \(width) is narrower than the name")
            #expect(narrow.ink > 0, "a strip \(width) pt across still draws the front of the name")
            #expect(narrow.ink < wide.ink, "and draws less of it than the wide strip")
        }
    }
}
