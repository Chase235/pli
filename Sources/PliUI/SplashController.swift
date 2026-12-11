import AppKit
import PliDesign
import QuartzCore

/// The splash's window: borderless and clear, so the scene's own shadow and corners are all that show. It takes the
/// keys and clicks that skip it, and it takes no other input.
@MainActor
final class SplashWindow: NSWindow {
    var onSkip: (@MainActor () -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown:
            // Quit and the other menu commands still act; the key goes no further than this.
            if event.modifierFlags.contains(.command) { super.sendEvent(event) }
            onSkip?()
        default:
            super.sendEvent(event)
        }
    }
}

/// What the app gives the splash. A test or a smoke run stands each in by hand.
@MainActor
struct SplashSettings {
    var image: () -> CGImage? = { SplashImage.load() }
    var screen: () -> NSScreen? = { SplashController.screenUnderPointer() }
    var reducesMotion: () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    var timer: LiftTracker.Timer = LiftTracker.dispatchTimer
    var present: @MainActor (NSWindow) -> Void = SplashController.orderFront
}

/// The launch splash of SPEC 12.5. It shows the scene for 4.0 s, hands over to the main window when the fill has warmed and
/// is gone when the fade ends. Core Animation plays every motion. One one-shot wake at 4.0 s ends the splash if the
/// animation never reports, and any earlier end cancels it. Nothing of the splash outlives `finish`.
@MainActor
final class SplashController {
    /// Runs once, when the main window should show and enter full screen.
    var onHandoff: (@MainActor () -> Void)?
    /// Runs once, after the window, the layers and the image are released.
    var onEnd: (@MainActor () -> Void)?

    /// Puts the window on screen and makes it key. A test puts nothing on the screen.
    var present: @MainActor (NSWindow) -> Void = SplashController.orderFront

    private(set) var scene: SplashScene?
    private(set) var window: SplashWindow?
    private let reducesMotion: Bool
    private let timer: LiftTracker.Timer
    private var cancelWake: (@MainActor () -> Void)?
    private var handedOver = false

    init(
        image: CGImage?, screen: NSScreen?, reducesMotion: Bool, timer: @escaping LiftTracker.Timer = LiftTracker.dispatchTimer
    ) {
        self.reducesMotion = reducesMotion
        self.timer = timer
        let scene = SplashScene(image: image)
        self.scene = scene
        let window = SplashWindow(
            contentRect: Self.frame(on: screen), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
        window.animationBehavior = .none
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.isMovable = false
        window.hidesOnDeactivate = false
        let content = NSView(frame: NSRect(origin: .zero, size: Splash.windowSize))
        content.layer = scene.root
        content.wantsLayer = true
        window.contentView = content
        window.onSkip = { [weak self] in self?.skip() }
        self.window = window
    }

    var isShowing: Bool { window != nil }

    /// The screen that holds the pointer, or the main one.
    static func screenUnderPointer() -> NSScreen? {
        let pointer = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(pointer, $0.frame, false) } ?? NSScreen.main
    }

    static func frame(on screen: NSScreen?) -> NSRect {
        let area = screen?.frame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let size = Splash.windowSize
        return NSRect(x: (area.midX - size.width / 2).rounded(), y: (area.midY - size.height / 2).rounded(), width: size.width, height: size.height)
    }

    static func orderFront(_ window: NSWindow) {
        window.orderFrontRegardless()
        window.makeKey()
    }

    func show() {
        guard let window, let scene else { return }
        present(window)
        let begin = scene.root.convertTime(CACurrentMediaTime(), from: nil)
        scene.play(
            reducesMotion: reducesMotion, begin: begin, warmed: { [weak self] in self?.handoff() },
            faded: { [weak self] in self?.finish() })
        cancelWake = timer(Splash.Time.goneAt) { [weak self] in self?.finish() }
    }

    func skip() {
        finish()
    }

    func handoff() {
        guard !handedOver else { return }
        handedOver = true
        onHandoff?()
    }

    func finish() {
        guard window != nil else { return }
        cancelWake?()
        cancelWake = nil
        handoff()
        window?.onSkip = nil
        window?.orderOut(nil)
        window?.contentView = nil
        window?.close()
        window = nil
        scene = nil
        let end = onEnd
        onHandoff = nil
        onEnd = nil
        end?()
    }
}
