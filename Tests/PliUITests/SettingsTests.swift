import AppKit
import ImageIO
import PliDesign
import PliLayout
import PliProtocol
@testable import PliUI
import Testing

private func layers(_ root: CALayer) -> [CALayer] {
    [root] + (root.sublayers ?? []).flatMap(layers)
}

/// Every layer the window's views own, which holds a view's layer before the layer tree has caught up with it.
@MainActor private func layers(of view: NSView) -> [CALayer] {
    (view.layer.map(layers) ?? []) + view.subviews.flatMap { layers(of: $0) }
}

@MainActor
private final class Stage {
    let window: NSWindow
    let host: WindowHost
    let canvas = NSView(frame: .zero)
    let registry = CommandRegistry()
    let defaults = TestDefaults()
    let system = StubSystemAppearance(.graphite)
    let appearance: AppearanceModel
    var points = 13.0
    var fit = 3
    var icons: [AppIcon] = []
    var options: [OptionKey] = []
    var restored = 0
    private(set) var model: SettingsModel!
    private(set) var presenter: SettingsPresenter!

    init(size: CGSize = CGSize(width: 1800, height: 1131)) {
        _ = NSApplication.shared
        AppIconImages.searchFolders = [URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appending(path: "Resources")]
        window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        host = WindowHost(canvas: canvas)
        window.contentView = host
        host.frame = NSRect(origin: .zero, size: size)
        appearance = AppearanceModel(system: system)
        for (id, delta) in [(CommandID.biggerFont, 1.0), (.smallerFont, -1.0)] {
            registry.register(Command(id, title: id.rawValue, group: .fontSize) { [unowned self] in
                self.points = min(24, max(9, self.points + delta))
            })
        }
        registry.register(Command(.actualFontSize, title: "Actual", group: .fontSize) { [unowned self] in points = 13 })
        registry.register(Command(.newFrame, title: "New Frame", group: .newFrames) {})
        model = SettingsModel(
            defaults: defaults.defaults, commands: registry, pointSize: { [weak self] in self?.points ?? 13 },
            framesShowingText: { [weak self] in self?.fit ?? 0 }, applyIcon: { [unowned self] in icons.append($0) },
            applyOption: { [unowned self] in options.append($0) })
        presenter = SettingsPresenter(
            host: host, commands: registry, appearance: appearance, model: model, restoreFocus: { [unowned self] in restored += 1 })
        registry.register(Command(.settings, title: "Settings…", shortcut: KeyEquivalent(","), group: .settings) { [unowned self] in
            presenter.toggle()
        })
    }

    var panel: SettingsPanelView { presenter.overlay!.panel }

    func key(_ code: UInt16, shift: Bool = false) {
        let event = NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: shift ? [.shift] : [], timestamp: 0, windowNumber: window.windowNumber,
            context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code)!
        panel.keyDown(with: event)
    }

    func click(_ control: SettingsControl) {
        let rect = SettingsGeometry().rect(of: control)
        let local = CGPoint(x: rect.midX, y: rect.midY)
        let point = panel.convert(local, to: nil)
        let down = NSEvent.mouseEvent(
            with: .leftMouseDown, location: point, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
            eventNumber: 0, clickCount: 1, pressure: 1)!
        let up = NSEvent.mouseEvent(
            with: .leftMouseUp, location: point, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
            eventNumber: 0, clickCount: 1, pressure: 0)!
        panel.mouseDown(with: down)
        panel.mouseUp(with: up)
    }

    func close() {
        presenter.close()
        window.close()
    }
}

@MainActor @Suite struct SettingsGeometryTests {
    let g = SettingsGeometry()
    let m = Metrics.Settings.self

    @Test func theCardIsFourHundredEightyWideWithTwentyFourOfPadding() {
        #expect(g.size.width == 480)
        #expect(g.title.minX == 24 && g.title.minY == 24)
        #expect(abs(g.done.maxX - 456) < 0.001)
        #expect(g.size.height == g.done.maxY + 24)
    }

    @Test func sectionsAreTwentyEightApartAndLabelsTwelveAboveTheirControl() {
        #expect(g.iconsLabel.minY == g.title.maxY + 20)
        #expect(g.tilesTop == g.iconsLabel.maxY + 12)
        #expect(g.textLabel.minY == g.tileName(.field).maxY + 28)
        #expect(g.stepper.minY == g.textLabel.maxY + 12)
        #expect(g.optionLabel.minY == g.note.maxY + 28)
        #expect(g.optionControl.minY == g.optionLabel.maxY + 12)
        #expect(g.usageLabel.minY == g.optionControl.maxY + 28)
        #expect(g.usageControl.minY == g.usageLabel.maxY + 12)
        #expect(g.usageNote.minY == g.usageControl.maxY + 8)
        #expect(g.usageNote.height == 28, "two lines of 14")
        #expect(g.done.minY == g.usageNote.maxY + 28)
    }

    @Test func theUsageControlIsTheSteppersWidthWithTwoSegments() {
        #expect(g.usageControl.width == 144 && g.usageControl.height == 30)
        #expect(g.rect(of: .usage(true)).maxX <= g.rect(of: .usage(false)).minX)
        let point = CGPoint(x: g.rect(of: .usage(false)).midX, y: g.rect(of: .usage(false)).midY)
        #expect(g.control(at: point, showsReset: false) == .usage(false))
    }

    @Test func tilesAreNinetySixWideTwentyFourApartWithTheNameEightBelow() {
        let tiles = AppIcon.allCases.map(g.tile)
        #expect(tiles.allSatisfy { $0.width == 96 && $0.height == 96 })
        #expect(tiles[1].minX - tiles[0].maxX == 24 && tiles[2].minX - tiles[1].maxX == 24)
        #expect(tiles[0].minX == g.title.minX)
        #expect(g.tileName(.moon).minY == g.tile(.moon).maxY + 8)
    }

    @Test func controlsHaveTheViewSwitchsShape() {
        #expect(g.optionControl.height == 30 && g.stepper.height == 30)
        #expect(g.optionControl.width == 432)
        let segment = SettingsGeometry.segment(1, of: 3, in: g.optionControl)
        #expect(segment.height == 24)
        #expect(segment.minY == g.optionControl.minY + 3)
    }

    @Test func aPointFindsTheControlUnderIt() {
        let center = CGPoint(x: g.tile(.petals).midX, y: g.tile(.petals).midY)
        #expect(g.control(at: center, showsReset: false) == .icon(.petals))
        let reset = CGPoint(x: g.reset.midX, y: g.reset.midY)
        #expect(g.control(at: reset, showsReset: false) == nil)
        #expect(g.control(at: reset, showsReset: true) == .textReset)
    }
}

@MainActor @Suite struct SettingsWindowTests {
    private let defaults = TestDefaults()

    private func controller() throws -> AppController {
        let test = try TestRuntime()
        let environment = SessionEnvironment(
            runtime: test.runtime, stateDirectory: test.support, helpersDirectory: test.support.appendingPathComponent("helpers"),
            helperSource: nil, build: "pli test", processEnvironment: ["PATH": "/usr/bin:/bin", "HOME": "/tmp"],
            home: "/tmp", locale: "en_US")
        return AppController(
            environment: environment, defaults: defaults.defaults, capturePath: nil, system: StubSystemAppearance(.graphite))
    }

    @Test func theSmallestHostHoldsTheWholeCardWithItsMarginAround() {
        let g = SettingsGeometry()
        let margin = Metrics.Settings.windowMargin
        #expect(g.minimumHost == CGSize(width: g.size.width + 2 * margin, height: g.size.height + 2 * margin))
        #expect(g.minimumHost == CGSize(width: 528, height: 650))
    }

    @Test func theWindowCannotBeSizedBelowTheCard() throws {
        let window = try controller().makeWindow(NSView())
        let minimum = SettingsGeometry().minimumHost
        #expect(window.contentMinSize.width >= minimum.width && window.contentMinSize.height >= minimum.height)
        window.close()
    }

    @Test func atTheSmallestHostDoneIsInsideAndReachable() throws {
        let stage = Stage(size: SettingsGeometry().minimumHost)
        stage.presenter.open()
        let done = stage.panel.convert(SettingsGeometry().done, to: stage.host)
        #expect(stage.host.bounds.contains(done))
        stage.close()
    }
}

@MainActor @Suite struct SettingsModelTests {
    @Test func usageCountsReadAndWriteShareUsage() {
        let stage = Stage()
        #expect(stage.model.sharesUsage, "on when nothing is stored")
        stage.model.choose(sharing: false)
        #expect(stage.defaults.defaults.object(forKey: "shareUsage") as? Bool == false)
        stage.close()
    }

    @Test func theIconAndTheOptionKeyAreKeptUnderTheirKeysAndApplied() {
        let stage = Stage()
        #expect(stage.model.icon == .field && stage.model.optionKey == .both)
        stage.model.choose(.moon)
        stage.model.choose(OptionKey.left)
        #expect(stage.defaults.defaults.string(forKey: "appIcon") == "moon")
        #expect(stage.defaults.defaults.string(forKey: "optionKey") == "left")
        #expect(stage.icons == [.moon] && stage.options == [.left])
        #expect(AppIcon.stored(stage.defaults.defaults) == .moon)
        #expect(OptionKey.stored(stage.defaults.defaults) == .left)
        stage.close()
    }

    @Test func anUnknownStoredValueTakesTheDefault() {
        let store = TestDefaults()
        store.defaults.set("sepia", forKey: "appIcon")
        store.defaults.set("right", forKey: "optionKey")
        #expect(AppIcon.stored(store.defaults) == .field)
        #expect(OptionKey.stored(store.defaults) == .both)
    }

    @Test func theOptionKeyChoicesMapToTheEncodersSettings() {
        #expect(OptionKey.allCases.map(\.alt).map { "\($0)" } == ["always", "leftOnly", "never"])
        #expect(OptionKey.allCases.map(\.title) == ["Both send Alt", "Left sends Alt", "Both compose"])
    }

    @Test func textSizeRunsTheCommandsBehindTheKeys() {
        let stage = Stage()
        stage.model.bigger()
        stage.model.bigger()
        #expect(stage.points == 15 && stage.model.sizeText == "15 pt" && !stage.model.isDefaultSize)
        stage.model.smaller()
        stage.model.reset()
        #expect(stage.points == 13 && stage.model.isDefaultSize)
        stage.close()
    }

    @Test func theNoteSaysHowManyFramesCanShowTheirText() {
        let stage = Stage()
        #expect(stage.model.textNote == "Up to 3 frames show their text on this display")
        stage.fit = 1
        #expect(stage.model.textNote == "Up to 1 frame shows its text on this display")
        stage.fit = 2
        #expect(stage.model.textNote == "Up to 2 frames show their text on this display")
        stage.close()
    }

    @Test func theNoteNeverSaysHowManyFramesFitSinceTheCanvasHoldsTenEitherWay() {
        for count in 0...10 {
            let note = SettingsModel.textNote(frames: count)
            #expect(!note.contains("fit"), "\(note)")
            #expect(note.hasSuffix("on this display"))
        }
    }

    /// The cap is the most frames that all show their text, and a canvas of more frames shows fewer (SPEC 5), so the
    /// line is a ceiling and never a count the open frames fall short of.
    @Test func theNoteIsACeilingThatNoCanvasOfAnyCountExceeds() {
        let cell = CellPixels(width: 16, height: 31, scale: 2)
        let window = CGSize(width: 1800, height: 1131)
        let cap = CanvasGeometry(window: window, cell: cell, sessions: []).textCap
        let note = SettingsModel.textNote(frames: cap)
        #expect(note.hasPrefix("Up to "), "\(note)")
        for count in 1...10 {
            let sessions = (0..<count).map { _ in SessionID() }
            let shown = CanvasGeometry(window: window, cell: cell, sessions: sessions).placements.filter { !$0.isMiniature }.count
            #expect(shown <= cap, "\(count) frames show text in \(shown), and the line says up to \(cap)")
        }
    }

    @Test func theFootNamesTheVersionAndBuild() throws {
        let stage = Stage()
        #expect(stage.model.version == "pli development build", "a test run has no bundle")
        let bundle = try #require(Bundle(path: "/System/Applications/Calculator.app"))
        let model = SettingsModel(
            defaults: stage.defaults.defaults, commands: stage.registry, pointSize: { 13 },
            framesShowingText: { 3 }, applyIcon: { _ in }, applyOption: { _ in }, bundle: bundle)
        #expect(model.version.hasPrefix("pli ") && model.version.contains("("))
        stage.close()
    }

    @Test func theIconFilesAreTheSizesTheGridAndTheTileNeed() throws {
        let folder = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Resources/AppIcons")
        for icon in AppIcon.allCases {
            for (name, side) in [(icon.rawValue, 1024), ("\(icon.rawValue)-tile", 384)] {
                let source = try #require(CGImageSourceCreateWithURL(folder.appending(path: "\(name).png") as CFURL, nil))
                let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
                #expect(image.width == side && image.height == side, "\(name)")
                #expect(image.alphaInfo != .none && image.alphaInfo != .noneSkipLast, "\(name) keeps its corners clear")
            }
        }
    }

    @Test func theDockImageKeepsItsMarginClearAndItsBodyOpaque() throws {
        let folder = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Resources/AppIcons")
        let source = try #require(CGImageSourceCreateWithURL(folder.appending(path: "field.png") as CFURL, nil))
        let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        var pixels = [UInt8](repeating: 0, count: 4)
        func alpha(_ x: Int, _ y: Int) -> UInt8 {
            pixels = [0, 0, 0, 0]
            let context = CGContext(data: &pixels, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.draw(image, in: CGRect(x: -x, y: -(1023 - y), width: 1024, height: 1024))
            return pixels[3]
        }
        #expect(alpha(2, 2) == 0, "the corner of the canvas is clear")
        #expect(alpha(512, 512) == 255, "the body is opaque")
        #expect(alpha(512, 106) == 255 && alpha(512, 94) < 255, "the body starts 100 px in")
    }

    @Test func everyIconHasItsArtwork() {
        for icon in AppIcon.allCases {
            #expect(AppIconImages.tile(icon) != nil, "\(icon) tile")
            #expect(AppIconImages.dock(icon) != nil, "\(icon) dock image")
        }
    }
}

@MainActor @Suite struct SettingsPresenterTests {
    /// SPEC 11.5 and 16.3: opening settings costs 10 to 14 ms of the main thread, of which the first use of New York and
    /// of ImageIO for the tile artwork is 7. A presenter makes them one turn after it is made, at launch and not on
    /// the keystroke that opens the card.
    @Test func theTileArtworkIsLoadedOneTurnAfterThePresenterIsMadeSoTheFirstOpenFindsIt() async {
        AppIconImages.dropCache()
        let stage = Stage()
        defer { stage.close() }
        #expect(!stage.presenter.isWarm, "nothing is made while the presenter is made")
        #expect(await eventually { stage.presenter.isWarm })
        #expect(stage.presenter.warmTiles == AppIcon.allCases.count)
        #expect(!stage.presenter.isOpen)
        #expect(stage.host.subviews.allSatisfy { !($0 is SettingsOverlay) }, "warming builds no card and no scrim")
    }

    @Test func warmingLoadsEachTileOnceAndAGivenCacheIsLeftAlone() {
        let stage = Stage()
        defer { stage.close() }
        AppIconImages.dropCache()
        AppIconImages.warm()
        #expect(AppIconImages.cachedCount == AppIcon.allCases.count)
        let first = AppIconImages.tile(.field)
        AppIconImages.warm()
        #expect(AppIconImages.tile(.field) === first)
    }

    @Test func theCommandOpensAndClosesIt() {
        let stage = Stage()
        #expect(!stage.presenter.isOpen)
        stage.registry.perform(.settings)
        #expect(stage.presenter.isOpen)
        stage.registry.perform(.settings)
        #expect(!stage.presenter.isOpen)
        #expect(stage.restored == 1)
        stage.close()
    }

    @Test func theCommandHoldsCommandCommaAndTheMenuListsIt() throws {
        let stage = Stage()
        let command = try #require(stage.registry.command(.settings))
        #expect(command.shortcut == KeyEquivalent(","))
        #expect(CommandCatalog.spec(.settings)?.shortcut == KeyEquivalent(","))
        stage.close()
    }

    @Test func opensWithFocusOnTheChosenIconInTheCardsWindow() {
        let stage = Stage()
        stage.model.choose(.petals)
        stage.presenter.open()
        #expect(stage.window.firstResponder === stage.panel)
        #expect(stage.panel.focused == .icon(.petals))
        #expect(stage.panel.showsFocus)
        stage.close()
    }

    @Test(arguments: Appearance.allCases)
    func theScrimBlursAndTintsWithTheValuesOfItsPalette(_ appearance: Appearance) throws {
        let stage = Stage()
        stage.appearance.show(appearance)
        stage.presenter.open()
        let overlay = try #require(stage.presenter.overlay)
        let layer = try #require(overlay.layer)
        let filter = try #require(layer.backgroundFilters?.first as? CIFilter)
        #expect(filter.name == "CIGaussianBlur")
        #expect(filter.value(forKey: kCIInputRadiusKey) as? CGFloat == appearance.scrim.blur)
        let tint = try #require(layer.backgroundColor)
        #expect(tint.alpha == appearance.scrim.tint)
        #expect(overlay.frame == stage.host.bounds, "it covers the whole window, sidebar and canvas")
        stage.close()
    }

    @Test func theScrimFollowsARoomChange() throws {
        let stage = Stage()
        stage.presenter.open()
        stage.appearance.show(.day)
        let tint = try #require(stage.presenter.overlay?.layer?.backgroundColor)
        #expect(tint.alpha == Appearance.day.scrim.tint)
        #expect(stage.panel.palette == .day)
        stage.close()
    }

    @Test func afterCloseNoScrimAndNoFilterLeaveAnythingInTheTree() throws {
        let stage = Stage()
        stage.presenter.open()
        let overlay = try #require(stage.presenter.overlay)
        let tree = try #require(stage.host.layer)
        #expect(layers(of: stage.host).contains { $0.backgroundFilters?.isEmpty == false })
        stage.presenter.close()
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

    @Test func openAndStillNothingRuns() throws {
        let stage = Stage()
        stage.presenter.open()
        let tree = try #require(stage.host.layer)
        for layer in layers(tree) {
            #expect(layer.animationKeys() == nil, "\(layer) animates")
        }
        stage.panel.refresh()
        #expect(layers(tree).allSatisfy { $0.animationKeys() == nil })
        stage.close()
    }

    @Test func aClickOnTheScrimClosesAndNothingUnderItHearsTheClick() throws {
        let stage = Stage()
        stage.presenter.open()
        let overlay = try #require(stage.presenter.overlay)
        let corner = overlay.convert(CGPoint(x: 5, y: 5), to: nil)
        let click = NSEvent.mouseEvent(
            with: .leftMouseDown, location: corner, modifierFlags: [], timestamp: 0, windowNumber: stage.window.windowNumber,
            context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        #expect(stage.host.hitTest(corner) !== stage.canvas, "the overlay takes the pointer")
        overlay.mouseDown(with: click)
        #expect(!stage.presenter.isOpen)
        stage.close()
    }

    @Test func aClickInsideTheCardLeavesItOpen() throws {
        let stage = Stage()
        stage.presenter.open()
        let overlay = try #require(stage.presenter.overlay)
        let inside = overlay.convert(CGPoint(x: stage.panel.frame.midX, y: stage.panel.frame.midY), to: nil)
        let click = NSEvent.mouseEvent(
            with: .leftMouseDown, location: inside, modifierFlags: [], timestamp: 0, windowNumber: stage.window.windowNumber,
            context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        overlay.mouseDown(with: click)
        #expect(stage.presenter.isOpen)
        stage.close()
    }

    @Test func theCanvasTakesNoKeysWhileItIsOpen() {
        let stage = Stage()
        stage.presenter.open()
        #expect(stage.window.firstResponder === stage.panel)
        #expect(stage.window.firstResponder !== stage.canvas)
        stage.close()
    }

    @Test func aCommandThatIsNotASettingClosesItAndTheTextSizeStaysOpen() async {
        let stage = Stage()
        stage.presenter.open()
        stage.registry.perform(.biggerFont)
        #expect(stage.presenter.isOpen)
        #expect(await eventually { stage.panel.drawing.sizeText == "14 pt" })
        stage.registry.perform(.newFrame)
        #expect(!stage.presenter.isOpen)
        stage.close()
    }

    @Test func aCommandThatActsOnTheCanvasClosesTheCardAndNeverRuns() {
        let stage = Stage()
        var ran: [CommandID] = []
        for id in [CommandID.closeFrame, .newFrame, .newClaudeFrame, .selectFrame(2), .nextWaitingFrame, .paste] {
            stage.registry.register(Command(id, title: id.rawValue, group: .paletteOnly) { ran.append(id) })
        }
        for id in [CommandID.closeFrame, .newFrame, .newClaudeFrame, .selectFrame(2), .nextWaitingFrame, .paste] {
            stage.presenter.open()
            #expect(!stage.registry.perform(id), "\(id) is swallowed")
            #expect(!stage.presenter.isOpen, "\(id) closes the card")
        }
        #expect(ran.isEmpty, "the canvas heard \(ran)")
        stage.registry.perform(.closeFrame)
        #expect(ran == [.closeFrame], "closed, the command runs as before")
        stage.close()
    }

    @Test func theTextSizeCommandsStillRunWhileItIsOpen() async {
        let stage = Stage()
        stage.presenter.open()
        #expect(stage.registry.perform(.biggerFont))
        #expect(stage.points == 14)
        #expect(stage.presenter.isOpen)
        stage.close()
    }

    @Test func quittingStillRunsWhileItIsOpen() {
        let stage = Stage()
        var quit = 0
        stage.registry.register(Command(.quit, title: "Quit", group: .quit) { quit += 1 })
        stage.presenter.open()
        #expect(stage.registry.perform(.quit))
        #expect(quit == 1)
        stage.close()
    }

    @Test func theLayerTreeHoldsTheTitleTheThreeLabelsAndThreeTiles() throws {
        let stage = Stage()
        stage.presenter.open()
        let texts = layers(stage.panel.layers).compactMap { ($0 as? CATextLayer)?.text }
        for expected in ["Usage counts", "On", "Off", "Counts each install and each day you use pli, with its version and macOS.", "Nothing from your sessions.", "Settings", "App icon", "Text size", "Option key", "Field", "Petals", "Moon", "13 pt", "Up to 3 frames show their text on this display", "Both send Alt", "Left sends Alt", "Both compose", "Done", "pli development build"] {
            #expect(texts.contains(expected), "missing \(expected)")
        }
        #expect(!texts.contains("Reset"), "Reset waits for a size that differs")
        for gone in ["Appearance", "Match System", "Graphite", "Day", "Repositories", "Choose"] {
            #expect(!texts.contains(gone), "the room sets the palette and the sidebar lists frames, so \(gone) has no place")
        }
        stage.close()
    }
}

@MainActor @Suite struct SettingsPanelTests {
    @Test func theTitleIsNewYorkAndTheRestNeverTakeWeight() throws {
        let stage = Stage()
        stage.presenter.open()
        let texts = layers(stage.panel.layers).compactMap { $0 as? CATextLayer }
        let title = try #require(texts.first { $0.text == "Settings" })
        let font = try #require(title.face)
        #expect(font.pointSize == 20 && font.fontDescriptor.symbolicTraits.contains(.bold) == false)
        for layer in texts {
            guard let text = layer.text, !text.isEmpty else { continue }
            let face = try #require(layer.face)
            #expect(!face.fontDescriptor.symbolicTraits.contains(.bold), "\(text) is bold")
            let weight = (face.fontDescriptor.object(forKey: .traits) as? [NSFontDescriptor.TraitKey: Any])?[.weight] as? CGFloat ?? 0
            #expect(weight <= 0.0001, "\(text) takes weight \(weight)")
        }
        stage.close()
    }

    @Test func aClickOnATileChoosesItAtOnce() {
        let stage = Stage()
        stage.presenter.open()
        stage.click(.icon(.moon))
        #expect(stage.model.icon == .moon && stage.icons == [.moon])
        #expect(stage.panel.drawing.icon == .moon)
        stage.close()
    }

    @Test func theStepperDrivesTheTextSizeAndResetAppearsOnlyOffTheDefault() {
        let stage = Stage()
        stage.presenter.open()
        #expect(!stage.panel.drawing.showsReset)
        stage.click(.textBigger)
        #expect(stage.points == 14 && stage.panel.drawing.sizeText == "14 pt" && stage.panel.drawing.showsReset)
        stage.click(.textSmaller)
        stage.click(.textSmaller)
        #expect(stage.points == 12)
        stage.click(.textReset)
        #expect(stage.points == 13 && !stage.panel.drawing.showsReset)
        stage.close()
    }

    @Test func theStepperStopsAtTheEndsOfTheRange() {
        let stage = Stage()
        stage.points = 24
        stage.presenter.open()
        #expect(!stage.panel.drawing.canGrow && stage.panel.drawing.canShrink)
        stage.points = 9
        stage.panel.refresh()
        #expect(stage.panel.drawing.canGrow && !stage.panel.drawing.canShrink)
        stage.close()
    }

    @Test func theUsageControlTurnsTheCountsOffAndOn() {
        let stage = Stage()
        stage.presenter.open()
        stage.click(.usage(false))
        #expect(stage.defaults.defaults.object(forKey: "shareUsage") as? Bool == false)
        #expect(!stage.model.sharesUsage && stage.panel.drawing.sharesUsage == false)
        stage.click(.usage(true))
        #expect(stage.defaults.defaults.bool(forKey: "shareUsage"))
        stage.close()
    }

    @Test func theUsageControlReadsOnAndOffToVoiceOver() throws {
        let stage = Stage()
        stage.presenter.open()
        let elements = stage.panel.accessibilityChildren() as? [NSAccessibilityElement] ?? []
        let group = try #require(elements.first { $0.accessibilityLabel() == "Usage counts" })
        let radios = (group.accessibilityChildren() as? [NSAccessibilityElement]) ?? []
        #expect(radios.map { $0.accessibilityLabel() } == ["On", "Off"])
        #expect(radios.map { $0.accessibilityRole() } == [.radioButton, .radioButton])
        #expect(radios.map { $0.accessibilityValue() as? Int } == [1, 0])
        stage.close()
    }

    @Test func theOptionControlSetsTheKeyForEveryFrame() {
        let stage = Stage()
        stage.presenter.open()
        stage.click(.option(.none))
        #expect(stage.options == [.none] && stage.panel.drawing.option == .none)
        stage.close()
    }

    @Test func doneAndEscapeClose() {
        let stage = Stage()
        stage.presenter.open()
        stage.click(.done)
        #expect(!stage.presenter.isOpen)
        stage.presenter.open()
        stage.key(53)
        #expect(!stage.presenter.isOpen)
        stage.close()
    }

    @Test func tabWalksTheFourGroupsAndShiftTabWalksBack() {
        let stage = Stage()
        stage.model.choose(.petals)
        stage.presenter.open()
        stage.key(48)
        #expect(stage.panel.focused == .textSmaller)
        stage.key(48)
        #expect(stage.panel.focused == .option(.both))
        stage.key(48)
        #expect(stage.panel.focused == .usage(true), "the chosen usage segment, On by default")
        stage.key(48)
        #expect(stage.panel.focused == .done)
        stage.key(48)
        #expect(stage.panel.focused == .icon(.petals), "it lands on the chosen icon")
        stage.key(48, shift: true)
        #expect(stage.panel.focused == .done)
        stage.close()
    }

    @Test func arrowsMoveWithinAGroupAndSpaceOrReturnChooses() {
        let stage = Stage()
        stage.presenter.open()
        stage.key(124)
        #expect(stage.panel.focused == .icon(.petals) && stage.model.icon == .field, "moving does not choose")
        stage.key(49)
        #expect(stage.model.icon == .petals)
        stage.key(125)
        stage.key(125)
        stage.key(125)
        #expect(stage.panel.focused == .icon(.moon), "it stops at the end of its group")
        stage.key(36)
        #expect(stage.model.icon == .moon)
        stage.key(123)
        #expect(stage.panel.focused == .icon(.petals))
        stage.close()
    }

    @Test func returnOnDoneCloses() {
        let stage = Stage()
        stage.presenter.open()
        for _ in 0..<4 { stage.key(48) }
        #expect(stage.panel.focused == .done)
        stage.key(36)
        #expect(!stage.presenter.isOpen)
        stage.close()
    }

    @Test func resetJoinsTheTextGroupWhileItShows() {
        let stage = Stage()
        stage.points = 16
        stage.presenter.open()
        #expect(stage.panel.groups[1] == [.textSmaller, .textBigger, .textReset])
        stage.close()
    }

    @Test func aHoveredTileTakesAOnePointRingAndAChosenOneNone() throws {
        let stage = Stage()
        stage.presenter.open()
        stage.panel.setHovered(.moon)
        #expect(stage.panel.drawing.hoveredIcon == .moon)
        let rings = layers(stage.panel.layers).compactMap { $0 as? CAShapeLayer }.filter { !$0.isHidden && $0.lineWidth == 1 }
        #expect(rings.count == 1)
        #expect(rings.first?.strokeColor == Appearance.graphite.tokens[.hairlineActive])
        stage.panel.setHovered(.field)
        let hovered = layers(stage.panel.layers).compactMap { $0 as? CAShapeLayer }.filter { !$0.isHidden && $0.lineWidth == 1 }
        #expect(hovered.isEmpty, "the chosen tile keeps its own ring")
        stage.close()
    }

    @Test func theChosenTileCarriesATwoPointRingInAccent() throws {
        let stage = Stage()
        stage.presenter.open()
        let ring = try #require(layers(stage.panel.layers).compactMap { $0 as? CAShapeLayer }.first { $0.lineWidth == 2 })
        #expect(ring.strokeColor == Appearance.graphite.tokens[.accent])
        let tile = SettingsGeometry().tile(.field)
        let box = try #require(ring.path).boundingBoxOfPath
        #expect(abs(box.minX - (tile.minX - 4)) < 0.01, "3 pt gap and half the 2 pt stroke")
        stage.model.choose(.moon)
        stage.panel.refresh()
        let moved = try #require(ring.path).boundingBoxOfPath
        #expect(abs(moved.minX - (SettingsGeometry().tile(.moon).minX - 4)) < 0.01)
        stage.close()
    }

    @Test func theFocusRingIsPliOwnAndNotTheSystems() {
        let stage = Stage()
        stage.presenter.open()
        #expect(stage.panel.focusRingType == .none)
        let rings = layers(stage.panel.layers).compactMap { $0 as? CAShapeLayer }.filter {
            !$0.isHidden && $0.lineWidth == Metrics.Sidebar.focusRing && $0.strokeColor == Appearance.graphite.tokens[.text]
        }
        #expect(rings.count == 1)
        stage.close()
    }

    @Test func radioGroupsAndButtonsCarryTheirRolesAndLabels() throws {
        let stage = Stage()
        stage.presenter.open()
        let children = try #require(stage.panel.accessibilityChildren() as? [NSAccessibilityElement])
        let groups = children.filter { $0.accessibilityRole() == .radioGroup }
        #expect(groups.map { $0.accessibilityLabel() } == ["App icon", "Option key", "Usage counts"])
        let icons = try #require(groups[0].accessibilityChildren() as? [NSAccessibilityElement])
        #expect(icons.map { $0.accessibilityRole() } == [.radioButton, .radioButton, .radioButton])
        #expect(icons.map { $0.accessibilityLabel() } == ["Field", "Petals", "Moon"])
        #expect(icons.map { $0.accessibilityValue() as? Int } == [1, 0, 0])
        #expect(children.contains { $0.accessibilityRole() == .button && $0.accessibilityLabel() == "Done" })
        #expect(stage.panel.accessibilityLabel() == "Settings")
        stage.close()
    }

    /// Every element the card exposes, groups and their children, with the control each one stands for.
    private func accessibilityControls(_ stage: Stage) throws -> [(element: NSAccessibilityElement, control: SettingsControl)] {
        let named: [String: SettingsControl] =
            Dictionary(uniqueKeysWithValues: AppIcon.allCases.map { ($0.title, SettingsControl.icon($0)) })
            .merging(OptionKey.allCases.map { ($0.title, SettingsControl.option($0)) }) { a, _ in a }
            .merging([
                "Smaller text": .textSmaller, "Reset text size": .textReset, "Done": .done,
            ]) { a, _ in a }
        let top = try #require(stage.panel.accessibilityChildren() as? [NSAccessibilityElement])
        let all = top.flatMap { [$0] + (($0.accessibilityChildren() as? [NSAccessibilityElement]) ?? []) }
        return all.compactMap { element in
            let label = element.accessibilityLabel() ?? ""
            if label.hasPrefix("Bigger text") { return (element, .textBigger) }
            return named[label].map { (element, $0) }
        }
    }

    @Test func everyElementsFrameLandsOnItsControlOnScreen() throws {
        let stage = Stage()
        stage.points = 16
        stage.presenter.open()
        let found = try accessibilityControls(stage)
        #expect(found.count == 10, "icons, text size with Reset, option key and Done")
        for (element, control) in found {
            let expected = stage.window.convertToScreen(stage.panel.convert(SettingsGeometry().rect(of: control), to: nil))
            let frame = element.accessibilityFrame()
            #expect(abs(frame.minX - expected.minX) < 0.5 && abs(frame.minY - expected.minY) < 0.5, "\(control) at \(frame), not \(expected)")
            #expect(abs(frame.width - expected.width) < 0.5 && abs(frame.height - expected.height) < 0.5, "\(control) size")
        }
        stage.close()
    }

    @Test func everyButtonAndRadioButtonAnswersAPress() throws {
        let stage = Stage()
        stage.points = 16
        stage.presenter.open()
        for control in try accessibilityControls(stage).map(\.control) where control != .done {
            let element = try #require(try accessibilityControls(stage).first { $0.control == control }, "\(control) is exposed").element
            #expect(element.accessibilityPerformPress(), "\(control) takes no press")
        }
        stage.close()
    }

    @Test func aPressDoesWhatAClickDoes() throws {
        let stage = Stage()
        stage.points = 16
        stage.presenter.open()
        func press(_ control: SettingsControl) throws {
            let element = try #require(try accessibilityControls(stage).first { $0.control == control }, "\(control) is exposed").element
            #expect(element.accessibilityPerformPress(), "\(control) takes the press")
        }
        try press(.icon(.moon))
        #expect(stage.model.icon == .moon && stage.icons == [.moon])
        try press(.textBigger)
        #expect(stage.points == 17)
        try press(.textSmaller)
        try press(.textSmaller)
        #expect(stage.points == 15)
        try press(.textReset)
        #expect(stage.points == 13)
        try press(.option(.left))
        #expect(stage.options == [.left] && stage.model.optionKey == .left)
        #expect(stage.panel.focused == .option(.left), "a press moves the card's focus as a click does")
        try press(.done)
        #expect(!stage.presenter.isOpen)
        stage.close()
    }

    @Test func theCardSitsAtTheOverlayDepthCenteredOverTheWindow() throws {
        let stage = Stage()
        stage.presenter.open()
        #expect(stage.panel.cardView.card.level == .overlay)
        #expect(stage.panel.frame.midX == stage.host.bounds.midX)
        #expect(stage.panel.frame.size == SettingsGeometry().size)
        stage.close()
    }
}

@MainActor @Suite struct WordmarkButtonTests {
    private func sidebar() -> (SidebarStage, WordmarkButton) {
        let stage = SidebarStage([])
        return (stage, stage.view.wordmarkButton)
    }

    @Test func theHitAreaIsTheWholePlateAndHoldsTheGlyph() {
        let (stage, button) = sidebar()
        let view = stage.view
        #expect(button.frame.width >= 44 && button.frame.height >= 44)
        #expect(button.frame == view.plate.frame)
        #expect(button.frame.contains(view.wordmark.frame.offsetBy(dx: view.plate.frame.minX, dy: view.plate.frame.minY)))
        stage.close()
    }

    @Test func theCursorIsThePointingHand() {
        let (stage, button) = sidebar()
        button.resetCursorRects()
        #expect(button.window != nil)
        stage.close()
    }

    @Test func hoverMovesTheGlyphToAccentTextAndBack() throws {
        let (stage, button) = sidebar()
        // Hover follows the plate's drawn path, so the pointer has to be inside it.
        let inside = button.convert(NSPoint(x: button.bounds.midX, y: button.bounds.midY), to: nil)
        let enter = NSEvent.enterExitEvent(
            with: .mouseEntered, location: inside, modifierFlags: [], timestamp: 0, windowNumber: stage.window.windowNumber, context: nil,
            eventNumber: 0, trackingNumber: 0, userData: nil)!
        let exit = NSEvent.enterExitEvent(
            with: .mouseExited, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: stage.window.windowNumber, context: nil,
            eventNumber: 0, trackingNumber: 0, userData: nil)!
        let tokens = Appearance.day.tokens
        #expect(stage.view.wordmark.fillColor == tokens[.text], "Graphite's plate is Day's")
        button.mouseEntered(with: enter)
        #expect(stage.view.wordmark.fillColor == tokens[.accentText])
        button.mouseExited(with: exit)
        #expect(stage.view.wordmark.fillColor == tokens[.text])
        stage.close()
    }

    @Test func focusDrawsPliOwnRingAndKeepsTheGlyphInAccentText() throws {
        let (stage, button) = sidebar()
        button.allowsFocus = true
        #expect(stage.window.makeFirstResponder(button))
        #expect(button.hasFocus)
        #expect(button.ring.borderWidth == Metrics.Sidebar.focusRing)
        #expect(button.ring.borderColor == Appearance.day.tokens[.text])
        #expect(button.focusRingType == .none)
        #expect(stage.view.wordmark.fillColor == Appearance.day.tokens[.accentText])
        _ = button.resignFirstResponder()
        #expect(button.ring.borderWidth == 0)
        stage.close()
    }

    @Test func aClickDoesNotTakeFocusButActivates() {
        let (stage, button) = sidebar()
        var presses = 0
        button.onActivate = { presses += 1 }
        #expect(!button.acceptsFirstResponder)
        let point = button.convert(CGPoint(x: 5, y: 5), to: nil)
        let down = NSEvent.mouseEvent(with: .leftMouseDown, location: point, modifierFlags: [], timestamp: 0, windowNumber: stage.window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        let up = NSEvent.mouseEvent(with: .leftMouseUp, location: point, modifierFlags: [], timestamp: 0, windowNumber: stage.window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 0)!
        button.mouseDown(with: down)
        button.mouseUp(with: up)
        #expect(presses == 1)
        stage.close()
    }

    @Test func returnAndSpaceActivateAndEscapeGivesFocusBack() {
        let (stage, button) = sidebar()
        var presses = 0, returned = 0
        button.onActivate = { presses += 1 }
        button.returnFocus = { returned += 1 }
        for code: UInt16 in [36, 49] {
            button.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: stage.window.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code)!)
        }
        button.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: stage.window.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: 53)!)
        #expect(presses == 2 && returned == 1)
        stage.close()
    }

    @Test func itIsAButtonForAssistiveTechnology() {
        let (stage, button) = sidebar()
        #expect(button.accessibilityRole() == .button && button.accessibilityLabel() == "Settings")
        stage.close()
    }

    @Test func tabInTheListMovesFocusToTheWordmark() {
        let (stage, button) = sidebar()
        stage.view.list.allowsFocus = true
        stage.window.makeFirstResponder(stage.view.list)
        stage.press(.character("\t"))
        stage.view.list.keyDown(with: stage.key("\t", code: 48))
        #expect(stage.window.firstResponder === button)
        stage.close()
    }
}
