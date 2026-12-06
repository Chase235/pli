import AppKit
import PliDesign
import PliLayout
import PliTerminal
@testable import PliUI
import Testing

/// The plate under the wordmark at the sidebar's foot (SPEC 11.4): geometry from the formula, the card's corners,
/// the opposite palette, the optical center, the list's clearance and the whole plate as the settings button.
@MainActor @Suite struct WordmarkPlateTests {
    nonisolated static let sizes = [CGSize(width: 260, height: 900), CGSize(width: 373, height: 1420), CGSize(width: 150, height: 600)]

    // PliState names the persisted choice of list SidebarView too, so a file that imports both qualifies the view.
    private func sidebar(_ size: CGSize = CGSize(width: 260, height: 900)) -> PliUI.SidebarView {
        let view = PliUI.SidebarView(frame: NSRect(origin: .zero, size: size))
        view.layoutSubtreeIfNeeded()
        view.cardView.card.layoutIfNeeded()
        return view
    }

    private func local(_ view: PliUI.SidebarView) -> CGPoint {
        CGPoint(x: view.plate.frame.minX + view.wordmark.frame.minX, y: view.plate.frame.minY + view.wordmark.frame.minY)
    }

    // MARK: Geometry

    @Test func theFormulaAtWholeScalesKeepsTheBoundaryOnThePixelGrid() {
        let card = CGSize(width: 260, height: 900)
        for scale: CGFloat in [1, 2, 3] {
            let rect = WordmarkPlate.rect(in: card, scale: scale)
            #expect(rect.minX == 0 && rect.width == card.width && rect.maxY == card.height)
            #expect(abs(rect.minY * scale - (rect.minY * scale).rounded()) < 1e-9, "the top edge lies on a device pixel at \(scale)x")
            #expect(abs(rect.height - Metrics.Plate.height) <= 0.5 / scale + 1e-9, "within half a pixel of the formula at \(scale)x")
        }
    }

    @Test func aCardShorterThanThePlateIsCoveredWhole() {
        let rect = WordmarkPlate.rect(in: CGSize(width: 200, height: 120), scale: 2)
        #expect(rect == CGRect(x: 0, y: 0, width: 200, height: 120))
    }

    @Test(arguments: sizes)
    func thePlateIsTheFootOfTheCardsLayerStackAtTheFormulasHeight(_ size: CGSize) {
        let view = sidebar(size)
        let plate = view.plate
        let scale = view.window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        #expect(plate.superlayer === view.cardView.card.steadyContent, "part of the card's stack, not a card inside it")
        #expect(plate.frame.minX == 0 && plate.frame.width == size.width)
        #expect(abs(plate.frame.maxY - size.height) < 1e-9, "it runs to the card's bottom edge")
        let expected = min(size.height, Metrics.Plate.height)
        #expect(abs(plate.frame.height - expected) <= 0.5 / scale + 1e-9)
        #expect(view.plateRect == plate.frame)
    }

    @Test(arguments: sizes)
    func theListEndsTwentyFourPointsAboveThePlatesTopEdge(_ size: CGSize) {
        let view = sidebar(size)
        let padding = Metrics.Sidebar.padding
        let area = view.listArea
        #expect(area.minX == padding && area.minY == padding && area.maxX == size.width - padding)
        let expected = max(padding, view.plate.frame.minY - Metrics.Wordmark.clearance)
        #expect(abs(area.maxY - expected) < 1e-9)
        #expect(view.listClip.maxY == area.maxY)
    }

    // MARK: The card's corners

    @Test(arguments: sizes)
    func theBleedFollowsTheCardsOutlineAndItsTopEdgeIsStraight(_ size: CGSize) throws {
        let view = sidebar(size)
        let plate = view.plate
        let path = try #require(plate.foot.path)
        let width = plate.frame.width, height = plate.frame.height
        let box = path.boundingBoxOfPath
        #expect(abs(box.minX) < 1e-6 && abs(box.minY) < 1e-6 && abs(box.maxX - width) < 1e-6 && abs(box.maxY - height) < 1e-6)
        #expect(path.contains(CGPoint(x: 0.25, y: 0.25)) && path.contains(CGPoint(x: width - 0.25, y: 0.25)), "the top corners are square")
        #expect(!path.contains(CGPoint(x: 0.25, y: height - 0.25)) && !path.contains(CGPoint(x: width - 0.25, y: height - 0.25)))
        #expect(path.contains(CGPoint(x: width / 2, y: height - 0.25)))
        let outline = CardShape.path(in: CGRect(origin: .zero, size: size), radius: Metrics.cardRadius)
        var disagreements = 0
        var x: CGFloat = 0.1
        while x < width {
            var y: CGFloat = 0.1
            while y < height {
                if path.contains(CGPoint(x: x, y: y)) != outline.contains(CGPoint(x: x + plate.frame.minX, y: y + plate.frame.minY)) {
                    disagreements += 1
                }
                y += 1.3
            }
            x += 1.7
        }
        #expect(disagreements == 0, "the plate is the card's outline cut at the plate's top edge")
    }

    @Test(arguments: Appearance.allCases)
    func theBleedIsClippedByTheCardInARender(_ appearance: Appearance) throws {
        let size = CGSize(width: 260, height: 420)
        let view = sidebar(size)
        view.palette = appearance
        let card = view.cardView.card
        let scene = CALayer()
        scene.frame = CGRect(x: 0, y: 0, width: 280, height: 440)
        card.removeFromSuperlayer()
        scene.addSublayer(card)
        card.frame = CGRect(x: 10, y: 10, width: size.width, height: size.height)
        let render = try LayerRender(scene, size: scene.bounds.size, scale: 2, ground: appearance.colors.bg.cgColor())
        render.save("plate-bleed-\(appearance)")
        let plate = appearance.opposite.colors.surface
        let top = 10 + view.plate.frame.minY
        func rgb(_ color: SRGB) -> RGB { RGB(red: color.red, green: color.green, blue: color.blue) }
        #expect(render[40, top + 12] == rgb(plate), "inside the plate, clear of the wordmark")
        #expect(render[10.5, top + 12] == rgb(plate), "the plate covers the card's hairline at its side")
        #expect(render[10 + size.width / 2 + 60, 10 + size.height - 0.25] == rgb(plate), "it reaches the card's bottom edge")
        #expect(render[40, top - 6] == rgb(appearance.colors.surface), "the card's own surface above it")
        #expect(render[10.25, 10 + size.height - 0.25] != rgb(plate), "a corner pixel is outside the continuous curve")
        #expect(render[10 + size.width - 0.25, 10 + size.height - 0.25] != rgb(plate))
        #expect(render[40, top - 0.25] != rgb(plate) && render[40, top + 0.25] == rgb(plate), "a straight edge on the pixel grid")
    }

    // MARK: Palette

    @Test(arguments: Appearance.allCases)
    func thePlateAndTheWordmarkTakeTheOppositePalette(_ appearance: Appearance) {
        let view = sidebar()
        view.palette = appearance
        let opposite = appearance.opposite.tokens
        #expect(view.plate.foot.fillColor == opposite[.surface])
        #expect(view.wordmark.fillColor == opposite[.text])
        #expect(view.wordmark.appearance == appearance.opposite)
        #expect(view.plate.animationKeys() == nil && view.plate.foot.animationKeys() == nil && view.wordmark.animationKeys() == nil)
        #expect(view.plate.foot.action(forKey: "fillColor") == nil)
    }

    @Test func theDefaultPaletteStartsOnDaysPlate() {
        let view = sidebar()
        #expect(view.palette == .graphite)
        #expect(view.plate.foot.fillColor == AppearanceTokens.day[.surface])
    }

    @Test func aNewPaletteSwitchesThePlateAtOnceAndKeepsAHover() {
        let view = sidebar()
        view.plate.isHighlighted = true
        view.palette = .day
        #expect(view.plate.foot.fillColor == AppearanceTokens.graphite[.surface])
        #expect(view.wordmark.fillColor == AppearanceTokens.graphite[.accentText])
        view.palette = .graphite
        #expect(view.plate.foot.fillColor == AppearanceTokens.day[.surface])
        #expect(view.wordmark.fillColor == AppearanceTokens.day[.accentText])
        #expect(view.plate.animationKeys() == nil)
    }

    // MARK: Optical center

    @Test(arguments: sizes)
    func theWordmarksOpticalCenterSitsAtThePlatesCenter(_ size: CGSize) {
        let view = sidebar(size)
        let origin = local(view)
        let center = Metrics.Plate.opticalCenter
        #expect(abs(origin.x + center.x - view.plate.frame.midX) < 1e-6)
        #expect(abs(origin.y + center.y - view.plate.frame.midY) < 1e-6)
        #expect(abs(view.wordmark.bounds.width - Metrics.Wordmark.size.width) < 0.005, "it never scales")
        #expect(abs(view.wordmark.bounds.height - Metrics.Wordmark.size.height) < 0.005)
    }

    @Test func thePaddingAboveAndBelowDiffersByTwiceTheOpticalOffset() {
        let view = sidebar()
        let box = CGRect(origin: local(view), size: view.wordmark.bounds.size)
        let above = box.minY - view.plate.frame.minY, below = view.plate.frame.maxY - box.maxY
        let offset = Metrics.Plate.opticalOffset
        #expect(abs((below - above) - 2 * offset.height) < 0.005, "Metrics rounds the drawing's size to the hundredth")
        #expect(abs((above + below) - (view.plate.frame.height - box.height)) < 1e-6)
        let left = box.minX - view.plate.frame.minX, right = view.plate.frame.maxX - box.maxX
        #expect(abs((right - left) - 2 * offset.width) < 0.005)
    }

    /// The recorded center is measured, not typed in: the centroid of the filled area of the drawing's three paths,
    /// holes subtracted, from the same data the layer draws.
    @Test func theRecordedOpticalCenterIsTheCentroidOfTheFilledArea() throws {
        var area = 0.0, sumX = 0.0, sumY = 0.0
        for data in WordmarkLayer.pathData {
            var polygons: [[CGPoint]] = []
            var current = CGPoint.zero
            for element in try SVGPathData.parse(data) {
                switch element {
                case .move(let point):
                    polygons.append([point])
                    current = point
                case .line(let point):
                    polygons[polygons.count - 1].append(point)
                    current = point
                case .curve(let a, let b, let end):
                    let steps = 400
                    for step in 1...steps {
                        let t = CGFloat(step) / CGFloat(steps), u = 1 - t
                        polygons[polygons.count - 1].append(CGPoint(
                            x: u * u * u * current.x + 3 * u * u * t * a.x + 3 * u * t * t * b.x + t * t * t * end.x,
                            y: u * u * u * current.y + 3 * u * u * t * a.y + 3 * u * t * t * b.y + t * t * t * end.y))
                    }
                    current = end
                case .close:
                    break
                }
            }
            for polygon in polygons {
                for (from, to) in zip(polygon, polygon.dropFirst() + [polygon[0]]) {
                    let cross = Double(from.x * to.y - to.x * from.y)
                    area += cross / 2
                    sumX += Double(from.x + to.x) * cross
                    sumY += Double(from.y + to.y) * cross
                }
            }
        }
        let center = CGPoint(x: sumX / (6 * area), y: sumY / (6 * area))
        #expect(abs(center.x - Metrics.Plate.opticalCenter.x) < 0.001, "measured \(center.x)")
        #expect(abs(center.y - Metrics.Plate.opticalCenter.y) < 0.001, "measured \(center.y)")
    }

    @Test func theGoldenRatioIsTheLayoutEnginesOwn() {
        #expect(abs(Double(Metrics.Plate.ratio) - GoldenRatio.phi) < 1e-12)
    }

    // MARK: The button

    /// An enter, exit or move at `point`, in the plate's own coordinates (the plate's center when none is given).
    private func event(_ type: NSEvent.EventType, in stage: SidebarStage, at point: CGPoint? = nil) -> NSEvent {
        let button = stage.view.wordmarkButton
        let local = point ?? CGPoint(x: button.bounds.midX, y: button.bounds.midY)
        let location = button.convert(local, to: nil)
        if type == .mouseMoved {
            return NSEvent.mouseEvent(
                with: .mouseMoved, location: location, modifierFlags: [], timestamp: 0, windowNumber: stage.window.windowNumber,
                context: nil, eventNumber: 0, clickCount: 0, pressure: 0)!
        }
        return NSEvent.enterExitEvent(
            with: type, location: location, modifierFlags: [], timestamp: 0, windowNumber: stage.window.windowNumber, context: nil,
            eventNumber: 0, trackingNumber: 0, userData: nil)!
    }

    @Test(arguments: sizes)
    func theWholePlateIsTheSettingsButton(_ size: CGSize) throws {
        let stage = SidebarStage([], size: size)
        defer { stage.close() }
        let view = stage.view
        let button = view.wordmarkButton
        #expect(button.frame == view.plate.frame)
        #expect(button.frame.width >= Metrics.Settings.hit && button.frame.height >= Metrics.Settings.hit)
        func hit(_ point: CGPoint) -> NSView? { view.hitTest(view.convert(point, to: view.superview)) }
        let plate = view.plate.frame
        for point in [
            CGPoint(x: plate.midX, y: plate.midY), CGPoint(x: plate.minX + 1, y: plate.minY + 1),
            CGPoint(x: plate.maxX - 1, y: plate.minY + 1), CGPoint(x: plate.minX + 24, y: plate.maxY - 1),
            CGPoint(x: plate.maxX - 24, y: plate.maxY - 1),
        ] {
            #expect(hit(point) === button, "\(point) is on the plate")
        }
        #expect(hit(CGPoint(x: plate.midX, y: plate.minY - 1)) !== button, "one point above the plate is the list's")
    }

    @Test(arguments: sizes)
    func theCornersTheCardCutsAwayAreNotTheButton(_ size: CGSize) throws {
        let stage = SidebarStage([], size: size)
        defer { stage.close() }
        let view = stage.view
        let button = view.wordmarkButton
        let plate = view.plate.frame
        func hit(_ point: CGPoint) -> NSView? { view.hitTest(view.convert(point, to: view.superview)) }
        #expect(hit(CGPoint(x: plate.minX + 1, y: plate.maxY - 1)) !== button, "the bottom left corner is outside the card's curve")
        #expect(hit(CGPoint(x: plate.maxX - 1, y: plate.maxY - 1)) !== button, "and so is the bottom right")
        let path = try #require(view.plate.foot.path)
        var disagreements = 0
        var x: CGFloat = 0.3
        while x < plate.width {
            var y: CGFloat = 0.3
            while y < plate.height {
                let expected = path.contains(CGPoint(x: x, y: y))
                if (hit(CGPoint(x: plate.minX + x, y: plate.minY + y)) === button) != expected { disagreements += 1 }
                y += 1.1
            }
            x += 1.9
        }
        #expect(disagreements == 0, "the button is the plate's drawn shape, not its rectangle")
    }

    @Test(arguments: sizes)
    func theCursorRectsFollowTheDrawnShape(_ size: CGSize) throws {
        let stage = SidebarStage([], size: size)
        defer { stage.close() }
        let view = stage.view
        let rects = view.wordmarkButton.cursorRects
        let path = try #require(view.plate.foot.path)
        let plate = view.plate.frame
        func covered(_ point: CGPoint) -> Bool { rects.contains { $0.contains(point) } }
        #expect(!covered(CGPoint(x: 1, y: plate.height - 1)) && !covered(CGPoint(x: plate.width - 1, y: plate.height - 1)))
        var strays = 0, gaps = 0
        var x: CGFloat = 0.3
        while x < plate.width {
            var y: CGFloat = 0.3
            while y < plate.height - 1 {
                let point = CGPoint(x: x, y: y)
                if covered(point), !path.contains(point) { strays += 1 }
                let clear = [-0.3, 0, 0.3].allSatisfy { path.contains(CGPoint(x: x + $0, y: y + 1)) }
                if path.contains(point), clear, !covered(point) { gaps += 1 }
                y += 0.7
            }
            x += 1.3
        }
        #expect(strays == 0, "no cursor rect reaches outside the plate's shape")
        #expect(gaps == 0, "every point more than a quarter point inside the curve is covered")
    }

    @Test(arguments: Appearance.allCases)
    func aPointerInTheCutCornerDoesNotHoverTheWordmark(_ appearance: Appearance) {
        let stage = SidebarStage([])
        defer { stage.close() }
        let view = stage.view
        view.palette = appearance
        let button = view.wordmarkButton
        let corner = CGPoint(x: 1, y: button.bounds.height - 1)
        button.mouseEntered(with: event(.mouseEntered, in: stage, at: corner))
        #expect(!button.isHovered)
        #expect(view.wordmark.fillColor == appearance.opposite.tokens[.text])
        button.mouseMoved(with: event(.mouseMoved, in: stage, at: CGPoint(x: button.bounds.midX, y: button.bounds.midY)))
        #expect(button.isHovered)
        #expect(view.wordmark.fillColor == appearance.opposite.tokens[.accentText])
        button.mouseMoved(with: event(.mouseMoved, in: stage, at: corner))
        #expect(!button.isHovered, "moving out into the corner ends the hover")
        #expect(view.wordmark.fillColor == appearance.opposite.tokens[.text])
    }

    @Test func aClickInTheCutCornerDoesNothing() {
        let stage = SidebarStage([])
        defer { stage.close() }
        let button = stage.view.wordmarkButton
        var opened = 0
        button.onActivate = { opened += 1 }
        let corner = button.convert(CGPoint(x: 1, y: button.bounds.height - 1), to: nil)
        func click(_ type: NSEvent.EventType, at location: CGPoint) -> NSEvent {
            NSEvent.mouseEvent(
                with: type, location: location, modifierFlags: [], timestamp: 0, windowNumber: stage.window.windowNumber, context: nil,
                eventNumber: 0, clickCount: 1, pressure: 1)!
        }
        button.mouseDown(with: click(.leftMouseDown, at: corner))
        button.mouseUp(with: click(.leftMouseUp, at: corner))
        #expect(opened == 0)
        let center = button.convert(CGPoint(x: button.bounds.midX, y: button.bounds.midY), to: nil)
        button.mouseDown(with: click(.leftMouseDown, at: center))
        button.mouseUp(with: click(.leftMouseUp, at: center))
        #expect(opened == 1)
    }

    @Test func theCursorRectCoversThePlate() {
        let stage = SidebarStage([])
        defer { stage.close() }
        let button = stage.view.wordmarkButton
        button.resetCursorRects()
        #expect(button.bounds.size == stage.view.plate.frame.size)
    }

    @Test(arguments: Appearance.allCases)
    func hoverMovesTheWordmarkToTheOppositeAccentTextAndLeavesThePlateAlone(_ appearance: Appearance) {
        let stage = SidebarStage([])
        defer { stage.close() }
        let view = stage.view
        view.palette = appearance
        let opposite = appearance.opposite.tokens
        view.wordmarkButton.mouseEntered(with: event(.mouseEntered, in: stage))
        #expect(view.wordmark.fillColor == opposite[.accentText])
        #expect(view.plate.foot.fillColor == opposite[.surface])
        #expect(view.wordmark.animationKeys() == nil)
        view.wordmarkButton.mouseExited(with: event(.mouseExited, in: stage))
        #expect(view.wordmark.fillColor == opposite[.text])
    }

    @Test(arguments: Appearance.allCases)
    func focusDrawsPliRingInsideThePlateInThePlatesText(_ appearance: Appearance) {
        let stage = SidebarStage([])
        defer { stage.close() }
        let view = stage.view
        view.palette = appearance
        let button = view.wordmarkButton
        button.allowsFocus = true
        #expect(stage.window.makeFirstResponder(button))
        let ring = button.ring
        #expect(ring.borderWidth == Metrics.Sidebar.focusRing)
        #expect(ring.borderColor == appearance.opposite.tokens[.text], "the plate's own text, so it reads on the plate")
        #expect(ring.frame == button.bounds.insetBy(dx: Metrics.Sidebar.rowInset, dy: Metrics.Sidebar.rowInset))
        #expect(ring.cornerRadius == Metrics.Sidebar.rowRadius)
        #expect(button.layer?.borderWidth == 0, "nothing runs along the card's own corners")
        #expect(view.wordmark.fillColor == appearance.opposite.tokens[.accentText])
        _ = button.resignFirstResponder()
        #expect(ring.borderWidth == 0)
    }

    @Test func thePlateGoesWithTheSidebar() {
        let stage = SidebarStage([])
        defer { stage.close() }
        let view = stage.view
        #expect(view.wordmarkButton.isDescendant(of: view), "hiding the sidebar hides the button")
        var layer: CALayer? = view.plate
        while let parent = layer?.superlayer, parent !== view.cardView.card { layer = parent }
        #expect(layer?.superlayer === view.cardView.card, "and the plate is in the card's own tree")
    }
}
