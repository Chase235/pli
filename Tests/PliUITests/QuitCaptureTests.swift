import AppKit
import PliDesign
import PliRender
@testable import PliUI
import Testing

private func pixel(_ image: CGImage, x: Int, y: Int) -> (red: Int, green: Int, blue: Int)? {
    guard let space = CGColorSpace(name: CGColorSpace.sRGB),
          let context = CGContext(
            data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return nil }
    context.draw(image, in: CGRect(x: -x, y: y - image.height + 1, width: image.width, height: image.height))
    guard let data = context.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
    return (Int(data[0]), Int(data[1]), Int(data[2]))
}

@MainActor @Suite struct QuitCaptureTests {
    private let window = CGSize(width: 1800, height: 1131)

    private func leaves() -> [CaptureLeaf] {
        (0..<3).map { CaptureLeaf(name: "leaf \($0 + 1)", mark: .filledDot, content: "\u{1b}[?25lleaf\($0 + 1)$ ") }
    }

    private func near(_ a: (red: Int, green: Int, blue: Int)?, _ b: SRGB, within tolerance: Int = 3) -> Bool {
        guard let a else { return false }
        return abs(a.red - Int(b.red)) <= tolerance && abs(a.green - Int(b.green)) <= tolerance && abs(a.blue - Int(b.blue)) <= tolerance
    }

    @Test(arguments: Appearance.allCases)
    func theCardSitsCenteredOverABlurredSceneWithQuitFilled(_ appearance: Appearance) throws {
        let capture = try CanvasCapture(pointSize: 13, scale: 2, appearance: appearance)
        let scene = try capture.render(window: window, leaves: leaves(), sidebar: .frames)
        let result = try capture.renderQuitConfirm(over: scene, window: window, state: QuitScene())
        #expect(result.image.width == 3600 && result.image.height == 2262)
        #expect(result.blurDrawn, "the renderer drew the scrim's blur")
        let size = QuitGeometry().size
        let origin = CGPoint(x: ((window.width - size.width) / 2).rounded(), y: ((window.height - size.height) / 2).rounded())
        let g = QuitGeometry()
        let quit = (x: Int((origin.x + g.quit.minX + 6) * 2), y: Int((origin.y + g.quit.midY) * 2))
        #expect(near(pixel(result.image, x: quit.x, y: quit.y), appearance.colors[appearance.primaryFill]), "Quit is filled in the ink")
        let blank = (x: Int((origin.x + g.title.maxX - 20) * 2), y: Int((origin.y + g.title.midY) * 2))
        #expect(near(pixel(result.image, x: blank.x, y: blank.y), appearance.colors[appearance.depth.overlayFill]), "the card is the overlay's fill")
    }

    @Test(arguments: Appearance.allCases)
    func theFocusRingShowsAroundTheFocusedButtonOnly(_ appearance: Appearance) throws {
        let capture = try CanvasCapture(pointSize: 13, scale: 2, appearance: appearance)
        let scene = try capture.render(window: window, leaves: leaves(), sidebar: .frames)
        var withFocus = QuitScene()
        withFocus.showsFocus = true
        var without = QuitScene()
        without.showsFocus = false
        let on = try capture.renderQuitConfirm(over: scene, window: window, state: withFocus).image
        let off = try capture.renderQuitConfirm(over: scene, window: window, state: without).image
        let g = QuitGeometry()
        let origin = CGPoint(x: ((window.width - g.size.width) / 2).rounded(), y: ((window.height - g.size.height) / 2).rounded())
        let above = (x: Int((origin.x + g.quit.midX) * 2), y: Int((origin.y + g.quit.minY - 2) * 2))
        let ink = appearance.colors[.text]
        #expect(near(pixel(on, x: above.x, y: above.y), ink, within: 40), "the ring is in text above Quit")
        #expect(!near(pixel(off, x: above.x, y: above.y), ink, within: 40))
    }
}
