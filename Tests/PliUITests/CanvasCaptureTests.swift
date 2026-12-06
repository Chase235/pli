import AppKit
import PliDesign
import PliLayout
import PliRender
import PliState
import PliTerminal
@testable import PliUI
import Testing

/// Reads one sRGB pixel of an image as RRGGBB.
private func hex(_ image: CGImage, x: Int, y: Int) -> String? {
    guard let space = CGColorSpace(name: CGColorSpace.sRGB),
          let context = CGContext(
            data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return nil }
    context.draw(image, in: CGRect(x: -x, y: y - image.height + 1, width: image.width, height: image.height))
    guard let data = context.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
    return (0..<3).map { String(format: "%02X", data[$0]) }.joined()
}

@MainActor @Suite struct CanvasCaptureTests {
    private func leaves(_ count: Int) -> [CaptureLeaf] {
        (0..<count).map { index in
            CaptureLeaf(name: "leaf \(index + 1)", mark: .filledDot, content: "\u{1b}[?25lleaf\(index + 1)$ ")
        }
    }

    private func token(_ token: ColorToken, _ appearance: Appearance) -> String {
        String(appearance.colors[token].description.dropFirst())
    }

    @Test(arguments: Appearance.allCases)
    func threeLeavesOnTheFourteenInchFillTheLayout(_ appearance: Appearance) throws {
        let window = CGSize(width: 1800, height: 1131)
        let capture = try CanvasCapture(pointSize: 13, scale: 2, appearance: appearance)
        let scene = try capture.render(window: window, leaves: leaves(3))
        #expect(scene.image.width == 3600)
        #expect(scene.image.height == 2262)
        #expect(scene.geometry.placements.count == 3)
        #expect(scene.offCanvas == 0)
        let sidebar = scene.geometry.sidebar
        #expect(hex(scene.image, x: Int(sidebar.midX * 2), y: Int(sidebar.midY * 2)) == token(.surface, appearance))
        let first = scene.geometry.placements[0].layout
        let second = scene.geometry.placements[1].layout.frame
        #expect(hex(scene.image, x: Int(first.frame.midX * 2), y: Int(first.frame.minY * 2)) == token(.accent, appearance), "the accent edge crowns the active frame, half a point deep")
        #expect(hex(scene.image, x: Int(second.midX * 2), y: Int(second.minY * 2) + 1) == token(.hairline, appearance), "an inactive frame keeps the plain hairline")
        #expect(hex(scene.image, x: Int(second.minX * 2) + 30, y: Int(second.maxY * 2) - 30) == token(.surface, appearance))
        // Half a gap from the frame, on a row between the dots, only the ground shows.
        let gap = Int(first.frame.maxX * 2) + 10
        let row = Int((first.frame.midY / 16).rounded(.down) * 16) * 2
        let between = try #require(hex(scene.image, x: gap, y: row))
        let ground = String(appearance.colors[.bg].description.dropFirst())
        #expect(abs(Int(between.prefix(2), radix: 16)! - Int(ground.prefix(2), radix: 16)!) <= 3, "only the ground, and a trace of the shadow")
        #expect(hex(scene.image, x: 16, y: 16) == token(.grid, appearance), "a dot of the grid in the margin, 8 pt in from the corner")
        let clear = (x: Int(first.grid.maxX * 2) - 4, y: Int(first.grid.maxY * 2) - 4)
        #expect(hex(scene.image, x: clear.x, y: clear.y) == token(.surface, appearance), "the terminal's clear ground shows the card")
    }

    @Test(arguments: Appearance.allCases)
    func aLiftedFolderRisesInTheLiftedToneAndEdge(_ appearance: Appearance) throws {
        var folder = leaves(3)
        folder[1].isLifted = true
        folder[2].isLifted = true
        let capture = try CanvasCapture(pointSize: 13, scale: 2, appearance: appearance)
        let scene = try capture.render(window: CGSize(width: 1800, height: 1131), leaves: folder)
        let second = scene.geometry.placements[1].layout.frame
        let third = scene.geometry.placements[2].layout.frame
        for frame in [second, third] {
            // An inactive frame's scrim lies over its lifted fill at 0.15, in the lifted tone, so the interior reads the fill.
            let lifted = appearance.colors[.surfaceLifted]
            let shown = try #require(hex(scene.image, x: Int(frame.minX * 2) + 30, y: Int(frame.maxY * 2) - 30 - 4))
            let expected: [Double] = [Double(lifted.red), Double(lifted.green), Double(lifted.blue)]
            for (index, want) in expected.enumerated() {
                let channel = Double(Int(shown.dropFirst(index * 2).prefix(2), radix: 16)!)
                #expect(abs(channel - want) <= 1, "channel \(index) of the lifted fill, \(shown)")
            }
            // It rises two points, so its edge sits at the top of the line above the frame's rest place.
            #expect(hex(scene.image, x: Int(frame.midX * 2), y: Int(frame.minY * 2) - 4 + 1) == token(.hairlineActive, appearance))
        }
        let first = scene.geometry.placements[0].layout.frame
        #expect(hex(scene.image, x: Int(first.minX * 2) + 30, y: Int(first.maxY * 2) - 30) == token(.surface, appearance), "the other frames hold")
    }

    @Test func leavesPastTheCapStayOffCanvas() throws {
        let capture = try CanvasCapture(pointSize: 13, scale: 1)
        let scene = try capture.render(window: CGSize(width: 2560, height: 1440), leaves: leaves(11))
        #expect(scene.geometry.cap == 10)
        #expect(scene.geometry.placements.count == 10)
        #expect(scene.offCanvas == 1)
        #expect(scene.image.width == 2560)
    }

    @Test(arguments: Appearance.allCases)
    func anEmptyCanvasIsTheGroundBesideTheSidebar(_ appearance: Appearance) throws {
        let capture = try CanvasCapture(pointSize: 13, scale: 1, appearance: appearance)
        let scene = try capture.render(window: CGSize(width: 1280, height: 800), leaves: [])
        #expect(scene.geometry.placements.isEmpty)
        #expect(hex(scene.image, x: 1000, y: 400) == token(.bg, appearance))
    }

    /// SPEC 5: with the sidebar hidden the canvas is the whole content rect, and no card is drawn where it was.
    @Test(arguments: Appearance.allCases)
    func aHiddenSidebarLeavesNoCardAndTheFrameTakesItsPlace(_ appearance: Appearance) throws {
        let window = CGSize(width: 1800, height: 1131)
        let capture = try CanvasCapture(pointSize: 13, scale: 1, appearance: appearance)
        let shown = try capture.render(window: window, leaves: leaves(1), sidebar: .frames)
        let hidden = try capture.render(window: window, leaves: leaves(1), sidebar: .frames, sidebarHidden: true)
        #expect(!hidden.geometry.showsSidebar && shown.geometry.showsSidebar)
        #expect(hidden.geometry.canvas == CGRect(x: 10, y: 10, width: 1780, height: 1111))
        #expect(hidden.geometry.placements[0].layout.frame == hidden.geometry.canvas)
        // In the shown sidebar's gap the ground shows, and hidden the one frame covers it.
        let gap = Int(shown.geometry.sidebar.maxX) + 4
        #expect(hex(shown.image, x: gap, y: 565) != token(.surface, appearance))
        #expect(hex(hidden.image, x: gap, y: 565) == token(.surface, appearance))
        // Where the sidebar's card stood, the hidden window draws the frame's own card, which has no rows.
        #expect(hex(hidden.image, x: Int(shown.geometry.sidebar.midX), y: 565) == token(.surface, appearance))
        #expect(hex(hidden.image, x: 4, y: 565) != token(.surface, appearance), "the window's inset still shows the ground")
    }

    @Test func aHiddenSidebarFitsMoreFramesInTheSameWindow() throws {
        let capture = try CanvasCapture(pointSize: 13, scale: 1)
        let window = CGSize(width: 700, height: 900)
        let shown = try capture.render(window: window, leaves: leaves(5))
        let hidden = try capture.render(window: window, leaves: leaves(5), sidebarHidden: true)
        #expect(shown.geometry.placements.count == 1 && shown.offCanvas == 4)
        #expect(hidden.geometry.placements.count == 5 && hidden.offCanvas == 0)
    }

    /// The capture tool draws the sidebar's foot with the same plate the app does, with a scene or without one, at rest and
    /// hovered, so the two cannot drift apart.
    @Test(arguments: Appearance.allCases)
    func theSidebarsFootInAWindowCaptureIsThePlateAtRestAndHovered(_ appearance: Appearance) throws {
        let window = CGSize(width: 1800, height: 1131)
        let capture = try CanvasCapture(pointSize: 13, scale: 2, appearance: appearance)
        for scene in [nil, SidebarScene.frames] as [SidebarScene?] {
            for hovered in [false, true] {
                let result = try capture.render(window: window, leaves: leaves(1), sidebar: scene, wordmarkHovered: hovered)
                let sidebar = result.geometry.sidebar
                let plate = WordmarkPlate.rect(in: sidebar.size, scale: 2)
                #expect(result.plate == plate, "the scene reports the plate it drew")
                func pixel(_ x: CGFloat, _ y: CGFloat) -> String? {
                    hex(result.image, x: Int(((sidebar.minX + x) * 2).rounded(.down)), y: Int(((sidebar.minY + y) * 2).rounded(.down)))
                }
                let ground = token(.surface, appearance.opposite)
                #expect(pixel(30, plate.minY + 12) == ground, "the plate, clear of the wordmark")
                #expect(pixel(30, plate.minY - 6) == token(.surface, appearance), "the card above it")
                #expect(pixel(0.25, sidebar.height - 0.25) != ground, "its bottom corner follows the card's")
                let origin = WordmarkPlate.wordmarkOrigin(in: plate.size)
                let stem = pixel(plate.minX + origin.x + 32, plate.minY + origin.y + 14)
                #expect(stem == token(hovered ? .accentText : .text, appearance.opposite), "the l's stem")
            }
        }
    }

    @Test func aSizeNoLayoutCanUseIsRefused() throws {
        let capture = try CanvasCapture(pointSize: 13, scale: 2)
        #expect(throws: CaptureError.self) { try capture.render(window: CGSize(width: 0, height: 0), leaves: []) }
    }
}

@MainActor @Suite struct CanvasCaptureSidebarTests {
    private func pixels(_ image: CGImage) -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: &bytes, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return [] }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return bytes
    }

    /// A sidebar scene fills the sidebar's card with its rows and leaves the rest of the window as it was.
    @Test(arguments: Appearance.allCases)
    func aSidebarSceneChangesOnlyTheSidebarsCard(_ appearance: Appearance) throws {
        let window = CGSize(width: 1800, height: 1131)
        let capture = try CanvasCapture(pointSize: 13, scale: 1, appearance: appearance)
        let content = [CaptureLeaf(name: "atlas / fix-ledger-totals", mark: .filledDot, content: "$ ")]
        let bare = try capture.render(window: window, leaves: content)
        let full = try capture.render(window: window, leaves: content, sidebar: .frames)
        let before = pixels(bare.image), after = pixels(full.image)
        let sidebar = bare.geometry.sidebar.insetBy(dx: -24, dy: -24)
        var inside = 0, outside = 0
        for y in 0..<bare.image.height {
            for x in 0..<bare.image.width where before[(y * bare.image.width + x) * 4..<(y * bare.image.width + x) * 4 + 4]
                != after[(y * bare.image.width + x) * 4..<(y * bare.image.width + x) * 4 + 4] {
                if sidebar.contains(CGPoint(x: x, y: y)) { inside += 1 } else { outside += 1 }
            }
        }
        #expect(inside > 1000, "the rows and the toggle draw")
        #expect(outside == 0, "nothing else moves")
    }
}
