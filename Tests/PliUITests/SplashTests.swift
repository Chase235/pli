import AppKit
import PliDesign
import PliProtocol
@testable import PliUI
import QuartzCore
import Testing

private func layers(_ root: CALayer) -> [CALayer] {
    [root] + (root.sublayers ?? []).flatMap(layers)
}

@MainActor private func image() throws -> CGImage {
    SplashImage.searchFolders = [URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appending(path: "Resources")]
    return try #require(SplashImage.load())
}

/// A stand-in for the main window that records what it is asked, so no test takes the owner's screen.
@MainActor private final class StageWindow: NSWindow {
    private(set) var ordered = false
    private(set) var fullScreenToggles = 0
    private var key = false
    /// True while the app is not the active one: the window is ordered but the system does not make it key.
    var appIsInactive = false

    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 900, height: 600), styleMask: [.borderless], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
    }

    override var canBecomeKey: Bool { true }
    override var isKeyWindow: Bool { key }

    override func makeKeyAndOrderFront(_ sender: Any?) {
        ordered = true
        if !appIsInactive { takeKeys() }
    }

    func takeKeys() {
        key = true
        delegate?.windowDidBecomeKey?(Notification(name: NSWindow.didBecomeKeyNotification, object: self))
    }

    override func toggleFullScreen(_ sender: Any?) {
        fullScreenToggles += 1
    }
}

/// The one-shot wakes the splash asks for, run by hand.
@MainActor private final class Wakes {
    private(set) var intervals: [TimeInterval] = []
    private(set) var cancelled = 0
    private var bodies: [@MainActor () -> Void] = []

    var timer: LiftTracker.Timer {
        { [self] interval, body in
            intervals.append(interval)
            bodies.append(body)
            return { [self] in cancelled += 1 }
        }
    }

    func fire() {
        let pending = bodies
        bodies = []
        for body in pending { body() }
    }
}

@MainActor private func controller(_ wakes: Wakes, reducesMotion: Bool = false) throws -> SplashController {
    let controller = SplashController(image: try image(), screen: nil, reducesMotion: reducesMotion, timer: wakes.timer)
    controller.present = { _ in }
    return controller
}

@MainActor private func keyDown(_ window: NSWindow) throws -> NSEvent {
    try #require(NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
        characters: "a", charactersIgnoringModifiers: "a", isARepeat: false, keyCode: 0))
}

@MainActor private func click(_ window: NSWindow) throws -> NSEvent {
    try #require(NSEvent.mouseEvent(
        with: .leftMouseDown, location: NSPoint(x: 300, y: 200), modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
        context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
}

@MainActor @Suite struct SplashSceneTests {
    @Test func theImageFillsAWindowOfItsOwnSizeWithRoundedContinuousCorners() throws {
        let scene = SplashScene(image: try image())
        #expect(scene.root.bounds.size == Splash.windowSize)
        #expect(scene.picture.frame.size == Splash.size)
        #expect(scene.picture.frame.origin == CGPoint(x: Splash.shadowMargin, y: Splash.shadowMargin))
        #expect(scene.picture.cornerRadius == Splash.cornerRadius && scene.picture.cornerCurve == .continuous)
        #expect(scene.picture.masksToBounds)
        #expect(scene.picture.contents != nil)
    }

    @Test func theImageFileIsTheWindowAtTwoPixelsToAPoint() throws {
        let file = try image()
        #expect(file.width == Int(Splash.size.width) * 2 && file.height == Int(Splash.size.height) * 2)
    }

    @Test func theLogoSitsAtTheImagesCenterTwoPointsToAUnit() throws {
        let scene = SplashScene(image: try image())
        let logo = scene.logo
        #expect(logo.scale == 2)
        #expect(abs(logo.frame.width - Logo.size.width * 2) < 1e-9 && abs(logo.frame.height - Logo.size.height * 2) < 1e-9)
        #expect(abs(logo.frame.midX - scene.imageRect.midX) < 1e-9, "its box centers across the image")
        let bodyMid = logo.frame.maxY - Logo.baseline, center = scene.imageRect.midY
        #expect(abs(bodyMid - center) < 1e-9, "the letters' body, cap line to baseline, centers down it")
    }

    @Test func theLayersRunFromTheShadowsUpToTheLogo() throws {
        let scene = SplashScene(image: try image())
        #expect(scene.root.sublayers ?? [] == scene.plates + [scene.picture, scene.logo])
        #expect(scene.plates.count == Splash.shadow.count)
        let logo = scene.logo
        #expect(logo.canvas.sublayers ?? [] == [logo.ink, logo.fill] + logo.marks)
        #expect(logo.ink.mask === logo.ahead && logo.fill.mask === logo.behind)
    }

    @Test func theLogoTakesTheSplashsColors() throws {
        let logo = SplashScene(image: try image()).logo
        #expect(logo.ink.fillColor == Splash.Loader.track.cgColor(alpha: Splash.Loader.trackAlpha))
        #expect(logo.fill.fillColor == Splash.Loader.fill.cgColor())
        #expect(logo.marks.map(\.fillColor) == Splash.Loader.hues.map { $0.cgColor() })
    }

    @Test func everyShadowCastsFromAPathAndNothingIsRasterizedOrFiltered() throws {
        let scene = SplashScene(image: try image())
        for layer in layers(scene.root) {
            #expect(!layer.shouldRasterize && layer.filters == nil && layer.backgroundFilters == nil && layer.compositingFilter == nil)
            if layer.shadowOpacity > 0 { #expect(layer.shadowPath != nil, "a shadow needs an explicit shape") }
        }
        for (plate, spec) in zip(scene.plates, Splash.shadow) {
            #expect(plate.shadowRadius == spec.shadowRadius && plate.shadowOffset == CGSize(width: 0, height: -spec.offsetY))
            #expect(plate.shadowOpacity == Float(spec.alpha))
        }
    }

    @Test func nothingMovesUntilTheSceneIsPlayed() throws {
        let scene = SplashScene(image: try image())
        #expect(layers(scene.root).allSatisfy { ($0.animationKeys() ?? []).isEmpty })
        #expect(scene.logo.running.isEmpty)
    }

    @Test func theSweepIsAnimatedFromTheTimelinesKeyframes() throws {
        let scene = SplashScene(image: try image())
        scene.play(reducesMotion: false, begin: 0, warmed: {}, faded: {})
        let keys = Splash.keyframes(.fill)
        for layer in [scene.logo.behind, scene.logo.ahead] {
            let sweep = try #require(layer.animation(forKey: "pli.logo.sweep") as? CAKeyframeAnimation)
            #expect(sweep.keyPath == "path" && sweep.duration == Splash.Time.fullEnd)
            let times = (sweep.keyTimes ?? []).map { $0.doubleValue * sweep.duration }
            #expect(zip(times, keys.times).allSatisfy { abs($0 - $1) < 1e-9 })
            #expect(sweep.values?.count == keys.values.count && sweep.timingFunctions?.count == keys.curves.count)
            #expect(sweep.fillMode == .both && !sweep.isRemovedOnCompletion)
        }
        let passed = try #require(scene.logo.behind.animation(forKey: "pli.logo.sweep") as? CAKeyframeAnimation)
        let paths = (passed.values ?? []).map { $0 as! CGPath }
        let unit = Splash.Loader.scale
        let reach = paths.map { $0.boundingBoxOfPath.width / unit - 1 - Logo.slant * (Logo.descender + 2) }
        #expect(abs(reach[0]) < 1e-6 && abs(reach[1]) < 1e-6, "nothing is filled before the slow eighth")
        let span = Logo.sweepEnd - Logo.sweepStart
        #expect(abs(reach[2] - span / 8) < 1e-6, "the first eighth of the sweep")
        #expect(abs(reach[3] - span) < 1e-6)
    }

    @Test func theFrameShowsEachScreenAtItsBeat() throws {
        let scene = SplashScene(image: try image())
        scene.play(reducesMotion: false, begin: 0, warmed: {}, faded: {})
        let run = Logo.Run.splash
        for layer in [scene.logo.ink, scene.logo.fill] {
            let key = layer === scene.logo.ink ? "pli.logo.ink" : "pli.logo.fill"
            let screens = try #require(layer.animation(forKey: key) as? CAKeyframeAnimation)
            #expect(screens.keyPath == "path" && screens.calculationMode == .discrete)
            #expect(screens.values?.count == run.beats.count && screens.keyTimes?.count == run.beats.count + 1)
            #expect(screens.duration == Splash.Time.fullEnd)
        }
        #expect(scene.logo.ink.path == scene.logo.fill.path, "the track and the fill are one drawing")
    }

    @Test func theShapesLandLastAndAsTheSweepFills() throws {
        let scene = SplashScene(image: try image())
        scene.play(reducesMotion: false, begin: 0, warmed: {}, faded: {})
        let run = Logo.Run.splash
        for (mark, start) in zip(scene.logo.marks, run.landings) {
            let fade = try #require(mark.animation(forKey: "pli.logo.fade") as? CAKeyframeAnimation)
            let land = try #require(mark.animation(forKey: "pli.logo.land") as? CAKeyframeAnimation)
            #expect(fade.duration == start + run.landing && land.duration == fade.duration)
            #expect((fade.values as? [NSNumber])?.map(\.doubleValue) == [0, 0, 1])
            #expect((land.values as? [NSNumber])?.last?.doubleValue == 1)
            #expect(mark.opacity == 1, "and they stay")
        }
    }

    @Test func theFillWarmsAndItsEndHandsOverAtThreePointFour() throws {
        let scene = SplashScene(image: try image())
        scene.play(reducesMotion: false, begin: 0, warmed: {}, faded: {})
        let warmth = try #require(scene.logo.fill.animation(forKey: "pli.splash.warmth") as? CAKeyframeAnimation)
        #expect(warmth.keyPath == "fillColor" && warmth.duration == Splash.Time.warmEnd)
        let colors = try #require(warmth.values as? [CGColor])
        #expect(colors.first == Splash.Loader.fill.cgColor() && colors.last == Splash.Loader.warmFill.cgColor())
        #expect(warmth.delegate != nil)
    }

    @Test func theWholeSplashFadesInByPointTwoAndOutByFour() throws {
        let scene = SplashScene(image: try image())
        scene.play(reducesMotion: false, begin: 0, warmed: {}, faded: {})
        let fade = try #require(scene.root.animation(forKey: "pli.splash.fade") as? CAKeyframeAnimation)
        let keys = Splash.keyframes(.opacity)
        #expect(fade.keyPath == "opacity" && fade.duration == Splash.Time.goneAt)
        #expect((fade.values as? [NSNumber])?.map(\.doubleValue) == [0, 1, 1, 1, 1, 0])
        #expect(zip((fade.keyTimes ?? []).map { $0.doubleValue * fade.duration }, keys.times).allSatisfy { abs($0 - $1) < 1e-9 })
    }

    @Test func everyMotionIsAnAnimationCoreAnimationRuns() throws {
        let scene = SplashScene(image: try image())
        scene.play(reducesMotion: false, begin: 0, warmed: {}, faded: {})
        let all = layers(scene.root).flatMap { layer in (layer.animationKeys() ?? []).compactMap { layer.animation(forKey: $0) } }
        #expect(!all.isEmpty && all.allSatisfy { $0 is CAKeyframeAnimation })
        #expect(all.allSatisfy { $0.duration > 0 && $0.duration <= Splash.Time.goneAt })
    }

    @Test func underReduceMotionTheLogoShowsItsLastFrameFromTheFirstAndNothingMoves() throws {
        let scene = SplashScene(image: try image())
        scene.play(reducesMotion: true, begin: 0, warmed: {}, faded: {})
        #expect(scene.root.animation(forKey: "pli.splash.fade") == nil, "the splash shows whole and is cut away")
        #expect(scene.root.opacity == 1)
        #expect(scene.logo.running == ["pli.splash.warmth"], "only the held warmth, which times the handover")
        let warmth = try #require(scene.logo.fill.animation(forKey: "pli.splash.warmth") as? CAKeyframeAnimation)
        #expect(warmth.duration == Splash.Time.warmEnd)
        let colors = try #require(warmth.values as? [CGColor])
        #expect(colors.allSatisfy { $0 == Splash.Loader.warmFill.cgColor() })
        #expect(scene.logo.marks.allSatisfy { $0.opacity == 1 })
        #expect(scene.logo.ink.path == WordmarkLayerTestPaths.done(scale: 2))
    }

    /// The window's pixels at `time`, at 2x, read at points of the image counted from its top left.
    private func frame(_ time: Double, reducesMotion: Bool = false) throws -> (CGPoint) -> (r: Int, g: Int, b: Int) {
        let image = try SplashCapture.render(at: time, scale: 2, reducesMotion: reducesMotion, image: try image())
        let columns = image.width, rows = image.height
        var data = [UInt8](repeating: 0, count: columns * rows * 4)
        let context = try #require(CGContext(
            data: &data, width: columns, height: rows, bitsPerComponent: 8, bytesPerRow: columns * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: columns, height: rows))
        let bytes = data
        return { point in
            let x = Int((Splash.shadowMargin + point.x) * 2), y = Int((Splash.shadowMargin + point.y) * 2)
            let at = (y * columns + x) * 4
            return (Int(bytes[at + 2]), Int(bytes[at + 1]), Int(bytes[at]))
        }
    }

    /// A point of the drawing, laid out upright, in the image.
    private func onImage(_ upright: CGPoint) -> CGPoint {
        let leaned = Logo.shear(upright), origin = Splash.Loader.origin, unit = Splash.Loader.scale
        return CGPoint(x: origin.x + leaned.x * unit, y: origin.y + leaned.y * unit)
    }

    private func isFill(_ pixel: (r: Int, g: Int, b: Int), _ color: SRGB) -> Bool {
        abs(pixel.r - Int(color.red)) < 8 && abs(pixel.g - Int(color.green)) < 8 && abs(pixel.b - Int(color.blue)) < 8
    }

    @Test func theCapturedFramesFollowTheRun() throws {
        let frameBody = CGPoint(x: Logo.Frame.x + Logo.Frame.width - 3, y: Logo.Frame.height - 3)
        let stem = CGPoint(x: 29, y: 14)
        let eighth = try frame(Splash.Time.firstEighthEnd), full = try frame(Splash.Time.fullEnd), warm = try frame(Splash.Time.warmEnd)
        #expect(!isFill(eighth(onImage(stem)), Splash.Loader.fill), "the l waits for the fast part")
        #expect(isFill(full(onImage(stem)), Splash.Loader.fill) && isFill(full(onImage(frameBody)), Splash.Loader.fill))
        #expect(isFill(warm(onImage(frameBody)), Splash.Loader.warmFill))
        let output = Logo.output[0]
        let hole = full(onImage(CGPoint(x: Logo.Frame.x + output.x + output.width / 2, y: output.midline)))
        #expect(!isFill(hole, Splash.Loader.fill), "the output is cut from the fill and shows the photograph")
        for (index, hue) in Splash.Loader.hues.enumerated() {
            let size = Logo.Shapes.size
            let width = index == 2 ? Logo.Shapes.triangleWidth : size
            let center = CGPoint(x: Logo.Frame.x + Logo.Shapes.x[index] + width / 2, y: Logo.Shapes.midline + (index == 2 ? size / 6 : 0))
            let pixel = full(onImage(center))
            #expect(abs(pixel.r - Int(hue.red)) < 12 && abs(pixel.g - Int(hue.green)) < 12 && abs(pixel.b - Int(hue.blue)) < 12, "shape \(index) in \(hue)")
        }
    }

    @Test func underReduceMotionTheFirstFrameIsTheLast() throws {
        let first = try frame(0.05, reducesMotion: true)
        let body = CGPoint(x: Logo.Frame.x + Logo.Frame.width - 3, y: Logo.Frame.height - 3)
        #expect(isFill(first(onImage(body)), Splash.Loader.warmFill))
        #expect(isFill(first(onImage(CGPoint(x: 29, y: 14))), Splash.Loader.warmFill))
    }
}

/// The run's last drawing at a scale, as the layer builds it.
@MainActor enum WordmarkLayerTestPaths {
    static func done(scale: CGFloat) -> CGPath? {
        var transform = CGAffineTransform(scaleX: scale, y: scale)
        return WordmarkLayer.drawing(.done).copy(using: &transform)
    }
}

@MainActor @Suite struct SplashControllerTests {
    @Test func theWindowIsClearBorderlessAboveOthersAndCenteredOnItsScreen() throws {
        let wakes = Wakes()
        let splash = try controller(wakes)
        let window = try #require(splash.window)
        #expect(window.styleMask == [.borderless] && !window.isOpaque && window.backgroundColor == .clear && !window.hasShadow)
        #expect(window.level == .floating && window.canBecomeKey)
        #expect(window.frame.size == Splash.windowSize)
        let screen = NSRect(x: 0, y: 0, width: 1440, height: 900)
        let frame = SplashController.frame(on: nil)
        #expect(frame.midX == screen.midX && frame.midY == screen.midY)
        #expect(window.collectionBehavior.contains(.canJoinAllSpaces) && window.collectionBehavior.contains(.fullScreenAuxiliary))
    }

    @Test func showingArmsOneWakeAtFourSecondsAndNothingElse() throws {
        let wakes = Wakes()
        let splash = try controller(wakes)
        splash.show()
        #expect(wakes.intervals == [4.0])
        #expect(splash.isShowing)
    }

    @Test func theWakeHandsOverThenEndsTheSplashOnce() throws {
        let wakes = Wakes()
        let splash = try controller(wakes)
        var events: [String] = []
        splash.onHandoff = { events.append("handoff") }
        splash.onEnd = { events.append("end") }
        splash.show()
        wakes.fire()
        #expect(events == ["handoff", "end"])
        #expect(!splash.isShowing)
        splash.finish()
        wakes.fire()
        #expect(events == ["handoff", "end"], "nothing runs twice")
    }

    @Test func theWarmthsEndHandsOverEarlyAndTheSplashStaysUp() throws {
        let wakes = Wakes()
        let splash = try controller(wakes)
        var events: [String] = []
        splash.onHandoff = { events.append("handoff") }
        splash.onEnd = { events.append("end") }
        splash.show()
        splash.handoff()
        splash.handoff()
        #expect(events == ["handoff"] && splash.isShowing)
        splash.finish()
        #expect(events == ["handoff", "end"])
    }

    @Test func aKeyEndsItAtOnceAndGoesNoFurther() throws {
        let wakes = Wakes()
        let splash = try controller(wakes)
        var events: [String] = []
        splash.onHandoff = { events.append("handoff") }
        splash.onEnd = { events.append("end") }
        splash.show()
        let window = try #require(splash.window)
        window.sendEvent(try keyDown(window))
        #expect(events == ["handoff", "end"])
        #expect(wakes.cancelled == 1, "the wake is cancelled")
    }

    @Test func aClickEndsItAtOnce() throws {
        let wakes = Wakes()
        let splash = try controller(wakes)
        var ended = false
        splash.onEnd = { ended = true }
        splash.show()
        let window = try #require(splash.window)
        window.sendEvent(try click(window))
        #expect(ended && !splash.isShowing)
    }

    @Test func underReduceMotionTheTimelineIsTheSameAndTheCutsAreAtTheSameMoments() throws {
        let wakes = Wakes()
        let splash = try controller(wakes, reducesMotion: true)
        splash.show()
        #expect(wakes.intervals == [4.0])
        let scene = try #require(splash.scene)
        #expect(scene.root.animation(forKey: "pli.splash.fade") == nil)
    }

    @Test func afterTheSplashTheWindowTheLayersAndTheImageAreReleased() async throws {
        let wakes = Wakes()
        weak var window: NSWindow?
        weak var root: CALayer?
        weak var picture: CALayer?
        weak var image: CGImage?
        weak var fill: CALayer?
        do {
            let splash = try controller(wakes)
            splash.show()
            let scene = try #require(splash.scene)
            window = splash.window
            root = scene.root
            picture = scene.picture
            fill = scene.logo.fill
            image = scene.picture.contents as! CGImage?
            #expect(window != nil && root != nil && picture != nil && fill != nil && image != nil, "they exist while the splash shows")
            splash.finish()
        }
        for _ in 0..<5 {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(window == nil, "the window is released")
        #expect(root == nil && picture == nil && fill == nil, "the layers are released")
        #expect(image == nil, "the image is released")
    }
}

@MainActor @Suite struct SplashLaunchTests {
    @MainActor private struct Rig {
        let controller: AppController
        let stage = StageWindow()
        let wakes = Wakes()
        let test: TestRuntime
        let defaults = TestDefaults()

        init(splash: Bool) throws {
            test = try TestRuntime()
            let environment = SessionEnvironment(
                runtime: test.runtime, stateDirectory: test.support, helpersDirectory: test.support.appendingPathComponent("helpers"),
                helperSource: nil, build: "pli test", processEnvironment: ["PATH": "/usr/bin:/bin", "HOME": "/tmp"],
                home: "/tmp", locale: "en_US", saveDelay: .milliseconds(20))
            let settings: SplashSettings? = splash ? SplashSettings(
                image: { try? image() }, screen: { nil }, reducesMotion: { false }, timer: wakes.timer, present: { _ in }) : nil
            controller = AppController(
                environment: environment, defaults: defaults.defaults, capturePath: nil, system: StubSystemAppearance(.graphite), splash: settings)
            let stage = self.stage
            controller.windowFactory = { view in
                stage.contentView = view
                return stage
            }
        }
    }

    @Test func withoutTheSwitchTheMainWindowShowsAtOnceAndNoSplashExists() async throws {
        let rig = try Rig(splash: false)
        rig.controller.launch()
        #expect(rig.controller.splash == nil)
        #expect(rig.stage.ordered && rig.stage.isKeyWindow)
        #expect(await eventually { rig.stage.fullScreenToggles == 1 })
    }

    @Test func behindTheSplashTheMainWindowIsBuiltAndHeldOutOfSight() async throws {
        let rig = try Rig(splash: true)
        rig.controller.launch()
        #expect(rig.controller.splash?.isShowing == true)
        #expect(!rig.stage.ordered && !rig.stage.isKeyWindow)
        #expect(rig.stage.contentView != nil)
        try await Task.sleep(for: .milliseconds(50))
        #expect(rig.stage.fullScreenToggles == 0, "no full screen until the splash hands over")
    }

    @Test func whenTheSplashGoesTheMainWindowIsKeyAndEntersFullScreen() async throws {
        let rig = try Rig(splash: true)
        rig.controller.launch()
        rig.wakes.fire()
        #expect(rig.controller.splash == nil)
        #expect(rig.stage.ordered && rig.stage.isKeyWindow)
        #expect(await eventually { rig.stage.fullScreenToggles == 1 })
    }

    @Test func ifTheAppIsInactiveAtHandoverTheWindowEntersFullScreenWhenItNextBecomesKey() async throws {
        let rig = try Rig(splash: true)
        rig.stage.appIsInactive = true
        rig.controller.launch()
        rig.wakes.fire()
        #expect(rig.controller.splash == nil)
        #expect(rig.stage.ordered && !rig.stage.isKeyWindow)
        try await Task.sleep(for: .milliseconds(50))
        #expect(rig.stage.fullScreenToggles == 0, "the owner's other app keeps the keys")
        rig.stage.takeKeys()
        #expect(await eventually { rig.stage.fullScreenToggles == 1 })
    }

    @Test func aKeyDuringTheSplashGoesStraightToTheInterface() async throws {
        let rig = try Rig(splash: true)
        rig.controller.launch()
        let splashWindow = try #require(rig.controller.splash?.window)
        splashWindow.sendEvent(try keyDown(splashWindow))
        #expect(rig.controller.splash == nil)
        #expect(rig.stage.isKeyWindow)
        #expect(await eventually { rig.stage.fullScreenToggles == 1 })
    }

    @Test func aMissingImageSkipsTheSplashInsteadOfShowingAnEmptyWindow() async throws {
        let rig = try Rig(splash: false)
        let settings = SplashSettings(image: { nil }, screen: { nil }, reducesMotion: { false }, timer: rig.wakes.timer, present: { _ in })
        let controller = AppController(
            environment: SessionEnvironment(
                runtime: rig.test.runtime, stateDirectory: rig.test.support, helpersDirectory: rig.test.support.appendingPathComponent("h"),
                helperSource: nil, build: "pli test", processEnvironment: ["PATH": "/usr/bin:/bin", "HOME": "/tmp"],
                home: "/tmp", locale: "en_US", saveDelay: .milliseconds(20)),
            defaults: rig.defaults.defaults, capturePath: nil, system: StubSystemAppearance(.graphite), splash: settings)
        controller.windowFactory = { view in
            rig.stage.contentView = view
            return rig.stage
        }
        controller.launch()
        #expect(controller.splash == nil && rig.stage.ordered)
    }
}
