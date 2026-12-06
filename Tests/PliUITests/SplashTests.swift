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

    @Test func theBarSitsOnTheCrossingAndItsFillStartsAtItsLeftEdge() throws {
        let scene = SplashScene(image: try image())
        let center = CGPoint(x: scene.imageRect.minX + Splash.crossing.x, y: scene.imageRect.maxY - Splash.crossing.y)
        #expect(abs(center.y - scene.imageRect.midY - Splash.crossingAboveCenter) < 1e-9, "layers count up, so above the center is more")
        #expect(scene.track.frame.size == CGSize(width: Splash.Bar.width, height: Splash.Bar.height))
        #expect(abs(scene.track.frame.midX - center.x) < 1e-9 && abs(scene.track.frame.midY - center.y) < 1e-9)
        #expect(scene.track.cornerRadius == Splash.Bar.height / 2 && scene.fill.cornerRadius == Splash.Bar.height / 2)
        #expect(scene.fill.anchorPoint == CGPoint(x: 0, y: 0.5))
        #expect(abs(scene.fill.position.x - scene.track.frame.minX) < 1e-9)
        #expect(scene.fill.bounds.size == scene.track.bounds.size)
    }

    @Test func theLayersRunFromTheShadowsUpToTheFill() throws {
        let scene = SplashScene(image: try image())
        let order = scene.root.sublayers ?? []
        #expect(order == scene.plates + [scene.picture, scene.track] + scene.halos + [scene.fill])
        #expect(scene.plates.count == Splash.shadow.count && scene.halos.count == Splash.Glow.halos.count)
    }

    @Test func everyShadowAndHaloCastsFromAPathAndNothingIsRasterizedOrFiltered() throws {
        let scene = SplashScene(image: try image())
        for layer in layers(scene.root) {
            #expect(!layer.shouldRasterize && layer.mask == nil && layer.filters == nil && layer.backgroundFilters == nil && layer.compositingFilter == nil)
            if layer.shadowOpacity > 0 { #expect(layer.shadowPath != nil, "a shadow needs an explicit shape") }
        }
        for (plate, spec) in zip(scene.plates, Splash.shadow) {
            #expect(plate.shadowRadius == spec.shadowRadius && plate.shadowOffset == CGSize(width: 0, height: -spec.offsetY))
            #expect(plate.shadowOpacity == Float(spec.alpha))
        }
        for (halo, spec) in zip(scene.halos, Splash.Glow.halos) {
            #expect(halo.shadowRadius == spec.shadowRadius && halo.shadowOffset == .zero)
            #expect(halo.shadowColor == Splash.Glow.color.cgColor())
        }
    }

    @Test func nothingMovesUntilTheSceneIsPlayed() throws {
        let scene = SplashScene(image: try image())
        #expect(layers(scene.root).allSatisfy { ($0.animationKeys() ?? []).isEmpty })
    }

    @Test func theFillIsAnimatedFromTheTimelinesKeyframes() throws {
        let scene = SplashScene(image: try image())
        scene.play(reducesMotion: false, begin: 0, glowEnded: {}, faded: {})
        let fill = try #require(scene.fill.animation(forKey: "pli.splash.fill") as? CAKeyframeAnimation)
        let keys = Splash.keyframes(.fill)
        #expect(fill.keyPath == "bounds.size.width" && fill.duration == Splash.Time.fullEnd)
        let times = (fill.keyTimes ?? []).map { $0.doubleValue * fill.duration }
        #expect(zip(times, keys.times).allSatisfy { abs($0 - $1) < 1e-9 })
        let widths = (fill.values ?? []).compactMap { ($0 as? NSNumber)?.doubleValue }
        let expected = [0, 0, Splash.Bar.width / 8, Splash.Bar.width]
        #expect(widths.count == 4 && zip(widths, expected).allSatisfy { abs($0 - $1) < 1e-9 }, "the first eighth, then the rest")
        #expect(fill.timingFunctions?.count == keys.curves.count)
        #expect(fill.fillMode == .both && !fill.isRemovedOnCompletion)
    }

    @Test func theGlowAndTheWarmthShareOneAnimationThatEndsAtThreePointFour() throws {
        let scene = SplashScene(image: try image())
        scene.play(reducesMotion: false, begin: 0, glowEnded: {}, faded: {})
        let warmth = try #require(scene.fill.animation(forKey: "pli.splash.warmth") as? CAKeyframeAnimation)
        #expect(warmth.keyPath == "backgroundColor" && warmth.duration == Splash.Time.glowEnd)
        let colors = try #require(warmth.values as? [CGColor])
        #expect(colors.first == Splash.Bar.fill.cgColor() && colors.last == Splash.Bar.warmFill.cgColor())
        for halo in scene.halos {
            let opacity = try #require(halo.animation(forKey: "pli.splash.glow") as? CAKeyframeAnimation)
            let swell = try #require(halo.animation(forKey: "pli.splash.swell") as? CAKeyframeAnimation)
            #expect(opacity.keyPath == "opacity" && swell.keyPath == "transform.scale.y")
            #expect(opacity.duration == Splash.Time.glowEnd && swell.duration == Splash.Time.glowEnd)
            #expect((opacity.values as? [NSNumber])?.map(\.doubleValue) == [0, 0, 0, 0, 1])
            #expect((swell.values as? [NSNumber])?.last?.doubleValue == 1)
        }
    }

    @Test func theWholeSplashFadesInByPointTwoAndOutByFour() throws {
        let scene = SplashScene(image: try image())
        scene.play(reducesMotion: false, begin: 0, glowEnded: {}, faded: {})
        let fade = try #require(scene.root.animation(forKey: "pli.splash.fade") as? CAKeyframeAnimation)
        let keys = Splash.keyframes(.opacity)
        #expect(fade.keyPath == "opacity" && fade.duration == Splash.Time.goneAt)
        #expect((fade.values as? [NSNumber])?.map(\.doubleValue) == [0, 1, 1, 1, 1, 0])
        #expect(zip((fade.keyTimes ?? []).map { $0.doubleValue * fade.duration }, keys.times).allSatisfy { abs($0 - $1) < 1e-9 })
    }

    @Test func everyMotionIsAnAnimationCoreAnimationRuns() throws {
        let scene = SplashScene(image: try image())
        scene.play(reducesMotion: false, begin: 0, glowEnded: {}, faded: {})
        let all = layers(scene.root).flatMap { layer in (layer.animationKeys() ?? []).compactMap { layer.animation(forKey: $0) } }
        #expect(!all.isEmpty && all.allSatisfy { $0 is CAKeyframeAnimation })
        #expect(all.allSatisfy { $0.duration > 0 && $0.duration <= Splash.Time.goneAt })
    }

    @Test func underReduceMotionTheFadesAreCutsAndTheGlowAppearsWithoutGrowing() throws {
        let scene = SplashScene(image: try image())
        scene.play(reducesMotion: true, begin: 0, glowEnded: {}, faded: {})
        #expect(scene.root.animation(forKey: "pli.splash.fade") == nil, "the splash shows whole and is cut away")
        #expect(scene.root.opacity == 1)
        let fill = try #require(scene.fill.animation(forKey: "pli.splash.fill") as? CAKeyframeAnimation)
        #expect(fill.duration == Splash.Time.fullEnd, "the bar still fills")
        for halo in scene.halos {
            #expect(halo.animation(forKey: "pli.splash.swell") == nil, "the glow does not grow")
            let glow = try #require(halo.animation(forKey: "pli.splash.glow") as? CAKeyframeAnimation)
            let values = (glow.values as? [NSNumber])?.map(\.doubleValue)
            #expect(values == [0, 0, 1, 1])
            let times = (glow.keyTimes ?? []).map { $0.doubleValue * glow.duration }
            #expect(abs(times[2] - Splash.reducedGlowAt) < 1e-9 && times[1] > Splash.reducedGlowAt - 0.01)
        }
    }

    @Test func theCapturedFramesFollowTheTimeline() throws {
        let sample = { (time: Double) throws -> (bar: Int, glow: Int) in
            let frame = try SplashCapture.render(at: time, scale: 1, image: try image())
            let rows = Int(Splash.windowSize.height), columns = Int(Splash.windowSize.width)
            var data = [UInt8](repeating: 0, count: columns * rows * 4)
            let context = try #require(CGContext(
                data: &data, width: columns, height: rows, bitsPerComponent: 8, bytesPerRow: columns * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue))
            context.draw(frame, in: CGRect(x: 0, y: 0, width: columns, height: rows))
            let y = Int(Splash.shadowMargin + Splash.crossing.y)
            let lit = { (x: Int) in data[(y * columns + x) * 4 + 2] >= 240 && data[(y * columns + x) * 4 + 1] >= 205 }
            let left = Int(Splash.shadowMargin + Splash.crossing.x - Splash.Bar.width / 2)
            let filled = (left..<(left + Int(Splash.Bar.width))).filter(lit).count
            let halo = Int(data[((y - 18) * columns + columns / 2) * 4 + 2])
            return (filled, halo)
        }
        let early = try sample(1.0), eighth = try sample(2.2), full = try sample(3.0), glow = try sample(3.3)
        #expect(early.bar < eighth.bar && eighth.bar < full.bar)
        #expect(abs(Double(eighth.bar) - Splash.Bar.width / 8) < 8)
        #expect(Double(full.bar) > Splash.Bar.width - 8)
        #expect(glow.glow > full.glow, "the glow lights the image above the bar")
    }

    /// The owner's call: at a glance the glow is a warm bloom around the bar, and the ring still reads through it.
    @Test func theGlowBloomsAroundTheBarAndTheRingStillReads() throws {
        func frame(_ time: Double) throws -> (CGPoint) -> (r: Int, g: Int, b: Int) {
            let image = try SplashCapture.render(at: time, scale: 2, image: try image())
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
        let before = try frame(Splash.Time.fullEnd), after = try frame(Splash.Time.glowEnd)
        let bar = Splash.crossing
        for rise in [6.0, 14.0] {
            let point = CGPoint(x: bar.x - 30, y: bar.y - rise)
            let (was, now) = (before(point), after(point))
            #expect(now.r - was.r >= 60 && now.g - was.g >= 40, "\(rise) pt above the bar the bloom lifts the mist by a clear step")
            #expect(now.r - now.b >= 70, "and what it lifts to is warm")
        }
        let far = CGPoint(x: bar.x - 30, y: bar.y - 70)
        #expect(abs(after(far).r - before(far).r) < 25, "the bloom does not reach the sky")
        // The ring's left stroke, at its widest, keeps a step above the glow beside it.
        let ringLeft = Splash.center.x + Splash.innerCircleOffset.x - Splash.innerCircleDiameter / 2
        let row = Splash.center.y - Splash.innerCircleOffset.y
        let stroke = stride(from: -2.0, through: 2.0, by: 0.5).map { after(CGPoint(x: ringLeft + $0, y: row)).r }.max() ?? 0
        let beside = after(CGPoint(x: ringLeft + 8, y: row)).r
        #expect(stroke - beside >= 10, "the ring stays drawn through the glow")
        #expect(stroke >= 215)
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

    @Test func theGlowsEndHandsOverEarlyAndTheSplashStaysUp() throws {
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
            fill = scene.fill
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
