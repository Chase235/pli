import AppKit
import CoreImage
import PliDesign
import PliTerminal
@testable import PliUI
import Testing

private func layers(_ root: CALayer) -> [CALayer] {
    [root] + (root.sublayers ?? []).flatMap(layers)
}

@MainActor private func layers(of view: NSView) -> [CALayer] {
    (view.layer.map(layers) ?? []) + view.subviews.flatMap { layers(of: $0) }
}

/// The presenter, the card and the decision wired as the app wires them, with the system's calls stood in.
@MainActor
private final class Stage {
    let window: NSWindow
    let host: WindowHost
    let canvas = NSView(frame: .zero)
    let registry = CommandRegistry()
    let defaults = TestDefaults()
    let system = StubSystemAppearance(.graphite)
    let appearance: AppearanceModel
    var reason = QuitReason.owner
    private(set) var replies: [Bool] = []
    private(set) var answers: [NSApplication.TerminateReply] = []
    private(set) var restored = 0
    private(set) var closedOthers = 0
    private(set) var revealed = 0
    private(set) var ran: [CommandID] = []
    private(set) var presenter: QuitPresenter!
    private(set) var gate: QuitConfirmation!

    init(size: CGSize = CGSize(width: 1800, height: 1131)) {
        _ = NSApplication.shared
        window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        host = WindowHost(canvas: canvas)
        window.contentView = host
        host.frame = NSRect(origin: .zero, size: size)
        appearance = AppearanceModel(system: system)
        presenter = QuitPresenter(
            host: host, commands: registry, appearance: appearance, restoreFocus: { [unowned self] in restored += 1 },
            closeOthers: { [unowned self] in closedOthers += 1 }, reveal: { [unowned self] in revealed += 1 })
        gate = QuitConfirmation(
            QuitEnvironment(
                reason: { [unowned self] in reason }, reply: { [unowned self] in replies.append($0) },
                terminate: { [unowned self] in answers.append(gate.shouldTerminate()) }),
            canAsk: { true }, show: { [unowned self] in presenter.open() }, hide: { [unowned self] in presenter.close() })
        presenter.onQuit = { [unowned self] in gate.confirm() }
        presenter.onCancel = { [unowned self] in gate.cancel() }
        registry.register(Command(.quit, title: "Quit pli", shortcut: KeyEquivalent("q"), group: .quit) { [unowned self] in gate.quit() })
        for id in [CommandID.newFrame, .closeFrame, .commandPalette, .settings, .biggerFont] {
            registry.register(Command(id, title: id.rawValue, group: .paletteOnly) { [unowned self] in ran.append(id) })
        }
    }

    var panel: QuitPanelView { presenter.overlay!.panel }
    var overlay: QuitOverlay { presenter.overlay! }

    /// A Cmd-Q, which runs the registry's command as the menu does.
    func cmdQ() { registry.perform(.quit) }

    func key(_ code: UInt16, flags: NSEvent.ModifierFlags = []) {
        let event = NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: window.windowNumber,
            context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code)!
        panel.keyDown(with: event)
    }

    func click(_ control: QuitControl) {
        let rect = QuitGeometry().rect(of: control)
        let point = panel.convert(CGPoint(x: rect.midX, y: rect.midY), to: nil)
        mouse(.leftMouseDown, at: point, on: panel)
        mouse(.leftMouseUp, at: point, on: panel)
    }

    func mouse(_ type: NSEvent.EventType, at point: CGPoint, on view: NSView) {
        let event = NSEvent.mouseEvent(
            with: type, location: point, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
            eventNumber: 0, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1)!
        switch type {
        case .leftMouseDown: view.mouseDown(with: event)
        case .leftMouseUp: view.mouseUp(with: event)
        case .rightMouseDown: view.rightMouseDown(with: event)
        default: break
        }
    }

    func close() {
        presenter.close()
        window.close()
    }
}

@MainActor @Suite struct QuitGeometryTests {
    let g = QuitGeometry()

    @Test func theCardIsFourHundredEightyByOneHundredFiftyFour() {
        #expect(g.size == CGSize(width: 480, height: 154))
        #expect(g.size.height == g.quit.maxY + 24)
    }

    @Test func theTitleTheLineAndTheButtonsRunDownTheCardWithSettingsPadding() {
        #expect(g.title == CGRect(x: 24, y: 24, width: 432, height: 24))
        #expect(g.line == CGRect(x: 24, y: g.title.maxY + 8, width: 432, height: 18))
        #expect(g.quit.minY == g.line.maxY + 28)
        #expect(g.cancel.minY == g.quit.minY)
    }

    @Test func theButtonsAreSettingsDoneAtTheRightEdgeEightApart() {
        #expect(g.quit.size == CGSize(width: 64, height: 28) && g.cancel.size == g.quit.size)
        #expect(g.quit.maxX == 456, "the right edge of the content, as Done sits")
        #expect(g.cancel.maxX == g.quit.minX - 8)
        #expect(g.quit.size == SettingsGeometry().done.size)
    }

    @Test func aPointFindsTheButtonUnderIt() {
        #expect(g.control(at: CGPoint(x: g.quit.midX, y: g.quit.midY)) == .quit)
        #expect(g.control(at: CGPoint(x: g.cancel.midX, y: g.cancel.midY)) == .cancel)
        #expect(g.control(at: CGPoint(x: g.title.midX, y: g.title.midY)) == nil)
        #expect(g.control(at: CGPoint(x: g.cancel.minX - 4, y: g.cancel.midY)) == nil, "the gap is nobody's")
    }

    @Test func theLineFitsTheCardOnOneLineInSFProThirteen() {
        let width = SidebarText.width(QuitConfirmText.line, font: Fonts.name)
        #expect(width == QuitConfirmText.lineWidth, "measured \(width)")
        #expect(width <= g.line.width)
        #expect(g.line.width - width < 8, "the card is no wider than the line asks")
        #expect(SidebarText.lines(QuitConfirmText.line, font: Fonts.name, width: g.line.width) == 1)
    }

    @Test func eachButtonsLabelFitsInsideIt() {
        for title in [QuitConfirmText.cancel, QuitConfirmText.quit] {
            #expect(SidebarText.width(title, font: Fonts.name) + 16 <= g.quit.width, "\(title)")
        }
    }
}

@MainActor @Suite struct QuitLayerTests {
    private func render(_ appearance: Appearance, focused: QuitControl = .quit, showsFocus: Bool = false) throws -> LayerRender {
        let geometry = QuitGeometry()
        let card = CardLayer()
        card.appearance = appearance
        card.setLevel(.overlay)
        card.frame = CGRect(x: 20, y: 20, width: geometry.size.width, height: geometry.size.height)
        let layer = QuitLayer()
        card.content.addSublayer(layer)
        layer.update(QuitDrawing(palette: appearance, focused: focused, showsFocus: showsFocus, scale: 2))
        let size = CGSize(width: geometry.size.width + 40, height: geometry.size.height + 40)
        return try LayerRender(card, size: size, scale: 2, ground: appearance.tokens[.bg])
    }

    private func close(_ a: RGB, _ b: SRGB, within tolerance: Int = 3) -> Bool {
        abs(Int(a.red) - Int(b.red)) <= tolerance && abs(Int(a.green) - Int(b.green)) <= tolerance && abs(Int(a.blue) - Int(b.blue)) <= tolerance
    }

    @Test(arguments: Appearance.allCases)
    func quitIsFilledInTheInkAndCancelIsTheCardsOwnFill(_ appearance: Appearance) throws {
        let image = try render(appearance)
        let g = QuitGeometry()
        let colors = appearance.colors
        let quit = CGPoint(x: 20 + g.quit.minX + 6, y: 20 + g.quit.midY)
        let cancel = CGPoint(x: 20 + g.cancel.minX + 6, y: 20 + g.cancel.midY)
        #expect(close(image[quit.x, quit.y], colors[appearance.primaryFill]), "Quit fills with \(appearance.primaryFill)")
        #expect(close(image[cancel.x, cancel.y], colors[appearance.depth.overlayFill]), "Cancel is not filled")
    }

    @Test(arguments: Appearance.allCases)
    func theQuitLabelIsDrawnInTheCardsFillOnTheInk(_ appearance: Appearance) throws {
        let image = try render(appearance)
        let g = QuitGeometry()
        let colors = appearance.colors
        var darkest = 255.0, lightest = 0.0
        var x = g.quit.minX + 8
        while x < g.quit.maxX - 8 {
            var y = g.quit.minY + 6
            while y < g.quit.maxY - 6 {
                let p = image[20 + x, 20 + y]
                let value = Double(p.red) + Double(p.green) + Double(p.blue)
                darkest = min(darkest, value / 3)
                lightest = max(lightest, value / 3)
                y += 0.5
            }
            x += 0.5
        }
        let fill = colors[appearance.primaryFill], label = colors[appearance.primaryLabel]
        let fillValue = Double(Int(fill.red) + Int(fill.green) + Int(fill.blue)) / 3
        let labelValue = Double(Int(label.red) + Int(label.green) + Int(label.blue)) / 3
        #expect(abs(darkest - min(fillValue, labelValue)) < 40 && abs(lightest - max(fillValue, labelValue)) < 40, "the label reaches the card's fill: \(darkest) to \(lightest)")
    }

    @Test(arguments: Appearance.allCases)
    func theFocusRingShowsOnlyWhenTheCardHoldsTheKeys(_ appearance: Appearance) throws {
        let off = try render(appearance, showsFocus: false)
        let on = try render(appearance, showsFocus: true)
        let g = QuitGeometry()
        // 2 pt outside the button's edge, where the ring's 1.5 pt stroke runs.
        let probe = CGPoint(x: 20 + g.quit.midX, y: 20 + g.quit.minY - 2)
        #expect(close(on[probe.x, probe.y], appearance.colors[.text], within: 40), "the ring is in text")
        #expect(!close(off[probe.x, probe.y], appearance.colors[.text], within: 40))
    }

    @Test func nothingInTheCardAnimatesOrFilters() {
        let layer = QuitLayer()
        layer.update(QuitDrawing(palette: .graphite, focused: .quit, showsFocus: true, scale: 2))
        for found in layers(layer) {
            #expect(found.animationKeys() == nil && found.filters == nil && found.backgroundFilters == nil && !found.shouldRasterize)
        }
    }
}

@MainActor @Suite struct QuitPresenterTests {
    @Test func closedItHoldsNoOverlayNoScrimAndNoFilter() {
        let stage = Stage()
        #expect(!stage.presenter.isOpen && stage.presenter.overlay == nil)
        #expect(stage.host.subviews == [stage.canvas])
        for layer in layers(of: stage.host) { #expect(layer.backgroundFilters?.isEmpty ?? true) }
        stage.close()
    }

    @Test func cmdQShowsTheCardAndDoesNotQuit() {
        let stage = Stage()
        stage.cmdQ()
        #expect(stage.presenter.isOpen)
        #expect(stage.answers == [.terminateLater], "AppKit is told to wait")
        #expect(stage.replies.isEmpty, "and is not answered")
        stage.close()
    }

    @Test func theCardOpensWithFocusOnQuitInTheCardsWindowAndComesForward() {
        let stage = Stage()
        stage.cmdQ()
        #expect(stage.window.firstResponder === stage.panel)
        #expect(stage.panel.focused == .quit && stage.panel.showsFocus)
        #expect(stage.revealed == 1)
        stage.close()
    }

    @Test(arguments: Appearance.allCases)
    func theScrimIsSettingsOwnBlurAndTintInEachPalette(_ appearance: Appearance) throws {
        let stage = Stage()
        stage.appearance.show(appearance)
        stage.cmdQ()
        let layer = try #require(stage.overlay.layer)
        let filter = try #require(layer.backgroundFilters?.first as? CIFilter)
        #expect(filter.name == "CIGaussianBlur")
        #expect(filter.value(forKey: kCIInputRadiusKey) as? CGFloat == appearance.scrim.blur)
        #expect(layer.backgroundColor?.alpha == appearance.scrim.tint)
        #expect(stage.overlay.frame == stage.host.bounds, "it covers the whole window, sidebar and canvas")
        stage.close()
    }

    @Test func theCardIsCenteredAtTheOverlayDepth() {
        let stage = Stage()
        stage.cmdQ()
        #expect(stage.panel.frame.size == QuitGeometry().size)
        #expect(stage.panel.frame.midX == stage.host.bounds.midX)
        #expect(abs(stage.panel.frame.midY - stage.host.bounds.midY) <= 1)
        #expect(stage.panel.cardView.card.level == .overlay)
        stage.close()
    }

    @Test func theCardFollowsAnAppearanceChange() throws {
        let stage = Stage()
        stage.cmdQ()
        stage.appearance.show(.day)
        #expect(stage.panel.palette == .day)
        #expect(stage.overlay.layer?.backgroundColor?.alpha == Appearance.day.scrim.tint)
        stage.close()
    }

    @Test func escapeCancelsAndTheCanvasGetsItsFocusBack() {
        let stage = Stage()
        stage.cmdQ()
        stage.key(53)
        #expect(!stage.presenter.isOpen)
        #expect(stage.replies == [false])
        #expect(stage.restored == 1)
        stage.close()
    }

    @Test func aClickOnTheScrimCancels() throws {
        let stage = Stage()
        stage.cmdQ()
        let corner = stage.overlay.convert(CGPoint(x: 5, y: 5), to: nil)
        stage.mouse(.leftMouseDown, at: corner, on: stage.overlay)
        #expect(!stage.presenter.isOpen)
        #expect(stage.replies == [false])
        stage.close()
    }

    @Test func aClickInsideTheCardOutsideItsButtonsLeavesItUp() {
        let stage = Stage()
        stage.cmdQ()
        let inside = stage.overlay.convert(CGPoint(x: stage.panel.frame.midX, y: stage.panel.frame.minY + 30), to: nil)
        stage.mouse(.leftMouseDown, at: inside, on: stage.overlay)
        #expect(stage.presenter.isOpen && stage.replies.isEmpty)
        stage.close()
    }

    @Test(arguments: [UInt16(36), UInt16(76)])
    func returnAndEnterQuit(_ code: UInt16) {
        let stage = Stage()
        stage.cmdQ()
        stage.key(code)
        #expect(stage.replies == [true])
        stage.close()
    }

    @Test func aSecondCmdQQuits() {
        let stage = Stage()
        stage.cmdQ()
        stage.cmdQ()
        #expect(stage.replies == [true])
        #expect(stage.answers == [.terminateLater], "the system is not asked a second time")
        stage.close()
    }

    @Test func returnQuitsEvenWithFocusOnCancelAndSpaceChoosesTheFocusedButton() {
        let stage = Stage()
        stage.cmdQ()
        stage.key(48)
        #expect(stage.panel.focused == .cancel)
        stage.key(36)
        #expect(stage.replies == [true], "Return is the default button's key")
        stage.close()

        let second = Stage()
        second.cmdQ()
        second.key(48)
        second.key(49)
        #expect(second.replies == [false], "Space presses the focused button, which is Cancel")
        second.close()

        let third = Stage()
        third.cmdQ()
        third.key(49)
        #expect(third.replies == [true], "focus began on Quit")
        third.close()
    }

    @Test func tabAndTheArrowKeysMoveFocusBetweenTheTwoButtons() {
        let stage = Stage()
        stage.cmdQ()
        #expect(stage.panel.focused == .quit)
        stage.key(123)
        #expect(stage.panel.focused == .cancel)
        stage.key(124)
        #expect(stage.panel.focused == .quit)
        stage.key(48)
        #expect(stage.panel.focused == .cancel)
        stage.key(48, flags: [.shift])
        #expect(stage.panel.focused == .quit)
        stage.key(126)
        #expect(stage.panel.focused == .cancel)
        stage.key(125)
        #expect(stage.panel.focused == .quit)
        #expect(stage.replies.isEmpty)
        stage.close()
    }

    @Test func clicksOnTheButtonsChooseThem() {
        let quit = Stage()
        quit.cmdQ()
        quit.click(.quit)
        #expect(quit.replies == [true])
        quit.close()
        let cancel = Stage()
        cancel.cmdQ()
        cancel.click(.cancel)
        #expect(cancel.replies == [false] && !cancel.presenter.isOpen)
        cancel.close()
    }

    @Test func aPressThatLeavesTheButtonChoosesNothing() {
        let stage = Stage()
        stage.cmdQ()
        let g = QuitGeometry()
        let down = stage.panel.convert(CGPoint(x: g.quit.midX, y: g.quit.midY), to: nil)
        let away = stage.panel.convert(CGPoint(x: g.title.midX, y: g.title.midY), to: nil)
        stage.mouse(.leftMouseDown, at: down, on: stage.panel)
        stage.mouse(.leftMouseUp, at: away, on: stage.panel)
        #expect(stage.replies.isEmpty && stage.presenter.isOpen)
        stage.close()
    }

    @Test func aKeyWithCommandHeldIsLeftToTheMenu() {
        let stage = Stage()
        stage.cmdQ()
        stage.key(36, flags: [.command])
        stage.key(53, flags: [.command])
        #expect(stage.replies.isEmpty && stage.presenter.isOpen)
        stage.close()
    }

    @Test(arguments: [QuitReason.logOut, .restart, .shutDown, .system(0x71756961)])
    func aQuitTheSystemSendsNeverShowsTheCard(_ reason: QuitReason) {
        let stage = Stage()
        stage.reason = reason
        stage.cmdQ()
        #expect(!stage.presenter.isOpen)
        #expect(stage.answers == [.terminateNow])
        #expect(stage.host.subviews == [stage.canvas])
        stage.close()
    }

    @Test func otherOverlaysCloseFirstAndThenTheCardShows() {
        let stage = Stage()
        stage.cmdQ()
        #expect(stage.closedOthers == 1)
        stage.close()
    }

    @Test func noCommandRunsWhileTheCardShowsExceptQuit() {
        let stage = Stage()
        stage.cmdQ()
        for id in [CommandID.newFrame, .closeFrame, .commandPalette, .settings, .biggerFont] {
            #expect(!stage.registry.perform(id), "\(id) is held")
        }
        #expect(stage.ran.isEmpty, "the canvas heard \(stage.ran)")
        #expect(stage.presenter.isOpen, "and the card stays")
        stage.close()
    }

    @Test func afterCancelCommandsRunAgain() {
        let stage = Stage()
        stage.cmdQ()
        stage.key(53)
        #expect(stage.registry.perform(.newFrame))
        #expect(stage.ran == [.newFrame])
        stage.close()
    }

    @Test func theCanvasTakesNoKeysAndNoPointerWhileItShows() {
        let stage = Stage()
        stage.cmdQ()
        #expect(stage.window.firstResponder === stage.panel)
        #expect(stage.window.firstResponder !== stage.canvas)
        for point in [CGPoint(x: 5, y: 5), CGPoint(x: 900, y: 500), CGPoint(x: 1790, y: 1120)] {
            let hit = stage.host.hitTest(point)
            #expect(hit !== stage.canvas && hit != nil && !(hit?.isDescendant(of: stage.canvas) ?? false), "\(point)")
        }
        stage.close()
    }

    @Test func aRightClickOnTheScrimCancelsAsALeftClickDoes() {
        let stage = Stage()
        stage.cmdQ()
        let corner = stage.overlay.convert(CGPoint(x: 5, y: 5), to: nil)
        stage.mouse(.rightMouseDown, at: corner, on: stage.overlay)
        #expect(!stage.presenter.isOpen && stage.replies == [false])
        stage.close()
    }

    @Test func afterCancelTheScrimAndTheCardAreGoneFromTheTree() throws {
        let stage = Stage()
        stage.cmdQ()
        let overlay = stage.overlay
        let tree = try #require(stage.host.layer)
        #expect(layers(of: stage.host).contains { $0.backgroundFilters?.isEmpty == false })
        stage.key(53)
        #expect(overlay.superview == nil)
        #expect(stage.host.subviews == [stage.canvas])
        for found in layers(tree) + layers(of: stage.host) {
            #expect(found.backgroundFilters?.isEmpty ?? true)
            #expect(found.filters?.isEmpty ?? true)
        }
        #expect(overlay.layer?.backgroundFilters == nil)
        #expect(stage.presenter.overlay == nil)
        stage.close()
    }

    @Test func whileItShowsNothingRuns() throws {
        let stage = Stage()
        stage.cmdQ()
        let tree = try #require(stage.host.layer)
        for layer in layers(tree) { #expect(layer.animationKeys() == nil, "\(layer) animates") }
        stage.panel.refresh()
        stage.key(48)
        #expect(layers(tree).allSatisfy { $0.animationKeys() == nil })
        for layer in layers(tree) { #expect(!layer.shouldRasterize) }
        stage.close()
    }

    @Test func theCardIsOneGroupWithItsTwoButtonsForVoiceOver() {
        let stage = Stage()
        stage.cmdQ()
        #expect(stage.panel.accessibilityRole() == .group)
        #expect(stage.panel.accessibilityLabel() == "Quit pli?")
        #expect(stage.panel.accessibilityHelp() == QuitConfirmText.line)
        let buttons = (stage.panel.accessibilityChildren() ?? []).compactMap { $0 as? NSAccessibilityElement }
        #expect(buttons.map { $0.accessibilityLabel() } == ["Cancel", "Quit"])
        #expect(buttons.allSatisfy { $0.accessibilityRole() == .button })
        _ = buttons.last?.accessibilityPerformPress()
        #expect(stage.replies == [true])
        stage.close()
    }

    @Test func pressingCancelThroughVoiceOverCancels() {
        let stage = Stage()
        stage.cmdQ()
        let buttons = (stage.panel.accessibilityChildren() ?? []).compactMap { $0 as? NSAccessibilityElement }
        _ = buttons.first?.accessibilityPerformPress()
        #expect(stage.replies == [false] && !stage.presenter.isOpen)
        stage.close()
    }

    @Test func theCardDrawsTheWordsTheSpecQuotes() {
        let stage = Stage()
        stage.cmdQ()
        let strings = layers(of: stage.panel).compactMap { ($0 as? CATextLayer)?.text }
        #expect(strings.contains("Quit pli?"))
        #expect(strings.contains("Your sessions keep running, and pli picks them up when it opens again."))
        #expect(strings.contains("Cancel") && strings.contains("Quit"))
        stage.close()
    }
}
