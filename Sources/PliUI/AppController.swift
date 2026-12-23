import AppKit
import ImageIO
import os
import PliDesign
import PliGit
import PliProtocol
import PliRender
import PliState
import PliTerminal
import UniformTypeIdentifiers

/// What the canvas shows in place of frames while a room of one content kind is on screen: a view the canvas hosts, told
/// when its room arrives and when it leaves.
@MainActor
protocol RoomContentPresenter: AnyObject {
    var contentView: NSView { get }
    func shown()
    func hidden()
}

/// The app delegate: one window that enters native full screen at launch, the session manager, and the commands it
/// owns. Quitting leaves every session running in its helper.
@MainActor
public final class AppController: NSObject, NSApplicationDelegate, NSWindowDelegate {
    /// Every command, which the menu bar and the palette read. Each part of the app registers its own.
    public let commands = CommandRegistry()
    let manager: SessionManager
    /// The state marks every surface follows, one per session, kept in step with the helpers' agent states.
    public let marks: SessionMarks
    let defaults: UserDefaults
    let appearance: AppearanceModel
    private var appearanceObservation: Observation?
    private let capturePath: String?
    private var window: NSWindow?
    private(set) var canvas: CanvasView?
    private(set) var host: WindowHost?
    private var palette: CommandPalette?
    private var settings: SettingsPresenter?
    private var quitPresenter: QuitPresenter?
    private var usageCard: UsagePresenter?
    private(set) var quitConfirmation: QuitConfirmation!
    /// Whether the main window has been shown, so a quit during the splash has no window to ask in.
    private var mainWindowShown = false
    private var bell: AttentionBell?
    private var remoteControl: RemoteControl?
    private var driver: FrameDriver?
    private var screensAsleep = false
    private var enteredFullScreenOnce = false
    private var holdingForLaunch = false
    private var movingFullScreen = false
    /// A first launch claimed setup, which starts once the window settles after the splash.
    private var setupPending = false
    /// What setup reads from the Mac. The app's launch sets it; without it a fresh state never starts setup by itself.
    public var setup: SetupHost?
    private let splashSettings: SplashSettings?
    private(set) var splash: SplashController?
    /// Builds the main window, so a test can stand in a window that records what it is asked.
    var windowFactory: ((NSView) -> NSWindow)?
    private var terminationSource: (any DispatchSourceSignal)?
    private var captured = false
    private var commandsObservation: Observation?
    private var remoteObservation: Observation?
    private var menuRebuild: DispatchWorkItem?
    /// One monitor per room, each reading its own login (SPEC 11.12 and 11.13).
    private(set) var usage: [Room: UsageMonitor] = [:]
    /// The room the gauges last showed, whose monitor hears when it leaves.
    private var gaugesRoom: Room?
    private var contentCommands: [(content: RoomContent, commands: [Command])] = []
    private var presenters: [RoomContent: any RoomContentPresenter] = [:]
    /// The sidebar headers of rooms that hold no frames, which every navigator draws.
    let roomHeaders = RoomHeaders()
    /// The content whose presenter holds the canvas now.
    private var presented: RoomContent?
    private var usageObservation: Observation?
    private var appRequests: AppRequests?
    private var newFramePicker: NewFramePicker?
    private let resolver = ToolResolver()
    /// Cmd-T and Cmd-Shift-T ask where first (SPEC 6.2).
    private lazy var newFrames = NewFrameFlow(
        picker: { [weak self] in self?.makeNewFramePicker() }, folders: SystemFolderPanel(), home: manager.environment.home,
        room: { [weak manager] in manager?.room },
        favorites: { [weak manager] in manager?.favorites ?? [] }, setFavorites: { [weak manager] in manager?.setFavorites($0) },
        active: { [weak manager] in manager?.activePlace }, dark: { [weak appearance] in appearance?.appearance.isDark ?? true },
        window: { [weak self] in self?.window },
        repository: { [resolver] path in await NewFrameFlow.repository(of: path, resolver: resolver) },
        open: { [weak manager] kind, place in manager?.requestLeaf(kind, in: place) })
    private let smoke: SmokeRun?
    private let log = Logger(subsystem: "com.chasegobble.pli", category: "app")

    public override convenience init() {
        let environment = ProcessInfo.processInfo.environment
        self.init(
            environment: .live(), defaults: .standard, capturePath: environment["PLI_CAPTURE_PATH"],
            splash: environment["PLI_NO_SPLASH"] == nil ? SplashSettings() : nil)
    }

    /// `splash` is the one switch for the launch splash (SPEC 12.5): the app passes settings, and tests, smoke runs
    /// and captures pass nil and launch straight into the main window.
    init(
        environment: SessionEnvironment, defaults: UserDefaults, capturePath: String?, smoke: SmokeRun? = nil,
        system: (any SystemAppearanceSource)? = nil, splash: SplashSettings? = nil, quit: QuitEnvironment = .live
    ) {
        splashSettings = splash
        manager = SessionManager(environment: environment)
        self.defaults = defaults
        appearance = AppearanceModel(system: system ?? ApplicationAppearance())
        marks = SessionMarks(model: manager.sessionsModel, appearance: appearance)
        self.capturePath = capturePath
        self.smoke = smoke
        super.init()
        quitConfirmation = QuitConfirmation(
            quit, canAsk: { [weak self] in self?.mainWindowShown == true && self?.quitPresenter != nil },
            show: { [weak self] in self?.quitPresenter?.open() }, hide: { [weak self] in self?.quitPresenter?.close() })
        registerCommands()
        manager.onSidebarVisibilityChange = { [weak self] hidden in self?.registerSidebarToggle(hidden: hidden) }
        manager.onRoomChange = { [weak self] room in
            // Only a room the saved state or the owner chose is kept, never the placeholder before the state loads.
            if RoomCatalog.content(of: room) == .frames { self?.defaults.set(room.id, forKey: Self.framesRoomKey) }
            self?.show(room)
        }
        manager.onReplyFinished = { [weak self] room in self?.usage[room]?.refresh() }
        if let id = defaults.string(forKey: Self.framesRoomKey) { manager.remember(framesRoom: Room(id)) }
        show(manager.room)
    }

    /// The defaults key for the room of frames last on screen, which `pli open` uses after a launch into a room
    /// without frames.
    static let framesRoomKey = "framesRoom"

    /// The room decides the palette, and the gauges read its login (SPEC 11.13). The gauges open the usage card only in
    /// a room of frames, as Show Usage does.
    private func show(_ room: Room) {
        appearance.show(RoomCatalog.appearance(of: room))
        registerContentCommands()
        if let spec = RoomCatalog.spec(room) {
            canvas?.sidebar.gauges.titles = spec.dials.titles
            canvas?.sidebar.gauges.warns = spec.dials.warns
        }
        canvas?.sidebar.usageButton.isEnabled = RoomCatalog.content(of: room) == .frames
        presentRoomContent()
        if let left = gaugesRoom, left != room { usage[left]?.hidden() }
        gaugesRoom = room
        guard let monitor = usage[room] else { return }
        monitor.shown()
        canvas?.sidebar.showUsage(monitor.state)
        usageObservation = monitor.observe { [weak self] state in
            self?.canvas?.sidebar.showUsage(state)
        }
    }

    /// Hosts `presenter`'s view in place of frames whenever a room holding `content` shows.
    func setPresenter(_ presenter: any RoomContentPresenter, for content: RoomContent) {
        presenters[content] = presenter
        presentRoomContent()
    }

    /// Whether the main window is on screen and done with its launch's move into full screen.
    private var windowSettled: Bool { mainWindowShown && !holdingForLaunch && !movingFullScreen }

    /// The shown room's presenter takes the canvas once there is one, and the one before it leaves. A presenter arrives
    /// only once the window is settled, so its arrival plays where the owner sees it rather than behind the splash or
    /// under the window's move into full screen; one leaving never waits.
    private func presentRoomContent() {
        defer { startPendingSetup() }
        guard let canvas else { return }
        let content = RoomCatalog.content(of: manager.room)
        let next = presenters[content] == nil || !windowSettled ? nil : content
        guard next != presented else { return }
        if let presented { presenters[presented]?.hidden() }
        presented = next
        let presenter = next.flatMap { presenters[$0] }
        canvas.showRoomContent(presenter?.contentView)
        guard let presenter else { return }
        presenter.shown()
        // The gauges draw the arriving room's own reading, which plays whatever its arrival asked of them.
        if let monitor = usage[manager.room] { canvas.sidebar.showUsage(monitor.state) }
    }


    /// A room whose dials follow what it shows changed it: the gauges take its titles again, and its dials ask now and
    /// draw both together when the answer comes.
    func dialsChanged(in room: Room) {
        if room == manager.room, let spec = RoomCatalog.spec(room) { canvas?.sidebar.gauges.titles = spec.dials.titles }
        usage[room]?.refresh()
    }

    /// The controller for these command line arguments: the app, or with `--smoke <folder>` one smoke run.
    public static func launching(arguments: [String]) throws -> AppController {
        guard let folder = try SmokeRun.folder(in: arguments) else { return AppController() }
        let smoke = try SmokeRun(folder: folder, plan: SmokeRun.plan(in: arguments))
        guard smoke.plan.launch else {
            return AppController(environment: smoke.environment, defaults: .standard, capturePath: nil, smoke: smoke)
        }
        let defaults = UserDefaults(suiteName: "com.chasegobble.pli.smoke") ?? .standard
        return AppController(environment: smoke.environment, defaults: defaults, capturePath: nil, smoke: smoke, splash: ProcessInfo.processInfo.environment["PLI_NO_SPLASH"] == nil ? SplashSettings() : nil)
    }

    /// How the sidebar shows rooms, when a build gives one other than the switch. Read once, when the window is built.
    var makeNavigator: ((SidebarView) -> RoomNavigator)?
    /// What the sidebar's drawer shows, when a build gives one. Read once, when the window is built.
    var makeDrawer: (() -> SidebarDrawerContent?)?

    /// A smoke run shows no window and no Dock icon.
    public var isSmokeRun: Bool { smoke != nil && smoke?.plan.launch == false }

    /// The owner's own app: no smoke run of any kind and no capture. Only it starts usage counts.
    public var isLive: Bool { smoke == nil && capturePath == nil }

    public func applicationDidFinishLaunching(_ notification: Notification) {
        launch()
        watchForSleepAndTermination()
    }

    /// Everything the launch builds, apart from the observers of the system, which a test leaves out.
    func launch() {
        do {
            driver = FrameDriver(renderer: try Renderer())
        } catch {
            log.error("Metal is unavailable, so no leaf can draw: \(String(describing: error), privacy: .public)")
        }
        let canvas = CanvasView(manager: manager, driver: driver, appearance: appearance)
        self.canvas = canvas
        if let smoke, !smoke.plan.launch {
            window = smoke.makeWindow(canvas)
            if let host = smoke.host {
                startSettings(host: host, canvas: canvas)
                smoke.beforeRest = { [weak self] in self?.settings?.open() }
            }
            smoke.begin(manager: manager, canvas: canvas, driver: driver)
            return
        }
        canvas.pointSize = storedPointSize
        canvas.optionAsAlt = OptionKey.stored(defaults).alt
        applyIcon(AppIcon.stored(defaults))
        let host = WindowHost(canvas: canvas)
        self.host = host
        let window = windowFactory?(host) ?? makeWindow(host)
        window.delegate = self
        self.window = window
        startPalette(host: host, canvas: canvas)
        startSettings(host: host, canvas: canvas)
        startUsageCard(host: host, canvas: canvas)
        startQuitConfirmation(host: host, canvas: canvas)
        bell = AttentionBell(model: manager.sessionsModel)
        appearanceObservation = appearance.observe { [weak window] appearance in
            window?.backgroundColor = appearance.tokens.nsColor(.bg)
        }
        // The window enters full screen as soon as it is key, so the first grids wait for that size.
        canvas.beginTransition()
        holdingForLaunch = true
        canvas.relayout()
        manager.start()
        if let smoke, smoke.plan.launch {
            let run = LaunchRun(smoke: smoke, manager: manager, canvas: canvas, driver: driver, hasSplash: splashSettings != nil)
            smoke.launchRun = run
            if smoke.plan.quitConfirm {
                smoke.quitProbe = QuitProbe(
                    smoke: smoke,
                    window: QuitProbe.Window(
                        window: { [weak self] in self?.window }, isShowing: { [weak self] in self?.quitPresenter?.isOpen == true },
                        isAsking: { [weak self] in self?.quitConfirmation.isAsking == true }))
            }
            run.begin(sessions: smoke.plan.sessions)
        }
        if capturePath != nil { driver?.onPresent = { [weak self] id in self?.captureOnce(id) } }
        commandsObservation = commands.observe { [weak self] _ in self?.scheduleMenuRebuild() }
        canvas.sidebar.connect(host: manager, lifts: canvas, commands: commands)
        canvas.sidebar.usageButton.isEnabled = RoomCatalog.content(of: manager.room) == .frames
        presentRoomContent()
        if smoke == nil, capturePath == nil {
            startUsage()
            appRequests = AppRequests(handler: self)
            setupPending = setup != nil && SetupTrigger.claim(fresh: manager.startedFresh, defaults: defaults)
        }
        if let settings = splashSettings, let image = settings.image() {
            showSplash(image: image, settings: settings)
        } else {
            showMainWindow()
        }
    }

    /// Each room's gauges read its own login, so a hidden room's reading is ready when it shows (SPEC 11.12).
    private func startUsage() {
        let home = manager.environment.home
        for spec in RoomCatalog.rooms {
            let room = spec.room
            let monitor = UsageMonitor(
                fetch: spec.dials.fetch(home), spacing: spec.dials.spacing, period: spec.dials.period, whileShown: spec.dials.whileShown)
            monitor.start()
            usage[room] = monitor
        }
        show(manager.room)
    }

    /// The main window is built and held out of sight while the splash plays, and shows when it hands over.
    private func showSplash(image: CGImage, settings: SplashSettings) {
        let controller = SplashController(
            image: image, screen: settings.screen(), reducesMotion: settings.reducesMotion(), timer: settings.timer)
        controller.onHandoff = { [weak self] in self?.showMainWindow() }
        controller.present = settings.present
        controller.onEnd = { [weak self] in
            self?.splash = nil
            self?.smoke?.launchRun?.event(.splashGone)
        }
        splash = controller
        NSApp.activate()
        controller.show()
        smoke?.launchRun?.event(.splashShown)
    }

    private func showMainWindow() {
        guard let window else { return }
        mainWindowShown = true
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        smoke?.launchRun?.event(.handoff)
        presentRoomContent()
    }

    public func applicationWillTerminate(_ notification: Notification) {
        smoke?.quitProbe?.ended()
        smoke?.finish(smoke?.quitExpected == true ? 0 : 1, smoke?.quitExpected == true ? nil : "pli was asked to quit")
        manager.flushSave()
        manager.disconnect()
        driver?.stop()
    }

    /// An update about to relaunch pli quits with no card: the owner chose Install and Relaunch already (SPEC 18).
    public func quitForUpdate() { quitConfirmation?.skipNextAsk() }

    /// A quit the owner starts stops at the confirmation (SPEC 11.10), and the system's own quits go through.
    public func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        quitConfirmation.shouldTerminate()
    }

    public func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func makeWindow(_ content: NSView) -> NSWindow {
        let frame = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let window = NSWindow(
            contentRect: frame, styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: false)
        window.title = "pli"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.backgroundColor = appearance.tokens.nsColor(.bg)
        window.collectionBehavior = [.fullScreenPrimary]
        window.tabbingMode = .disallowed
        window.isRestorable = false
        window.isReleasedWhenClosed = false
        window.contentView = content
        let settings = SettingsGeometry().minimumHost, usage = UsageCardGeometry().minimumHost
        window.contentMinSize = CGSize(width: max(settings.width, usage.width), height: max(settings.height, usage.height))
        window.delegate = self
        return window
    }

    private func watchForSleepAndTermination() {
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(self, selector: #selector(screensDidSleep(_:)), name: NSWorkspace.screensDidSleepNotification, object: nil)
        center.addObserver(self, selector: #selector(screensDidWake(_:)), name: NSWorkspace.screensDidWakeNotification, object: nil)
        signal(SIGTERM, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        // A SIGTERM is nobody's keystroke, so nothing is left waiting on an answer.
        source.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.terminationSignalReceived() } }
        source.resume()
        terminationSource = source
    }

    /// `SIGTERM`: no card, and the close-down runs inside its grace before pli ends.
    func terminationSignalReceived() { quitConfirmation.quitWithoutAsking() }

    @objc private func screensDidSleep(_ notification: Notification) {
        screensAsleep = true
        updateDrawing()
    }

    @objc private func screensDidWake(_ notification: Notification) {
        screensAsleep = false
        updateDrawing()
    }

    /// The first time the window is key it enters full screen, a turn later: AppKit ignores a toggle on a window
    /// that is not yet on screen and key, as happens when the app was not activated at launch.
    public func windowDidBecomeKey(_ notification: Notification) {
        smoke?.launchRun?.event(.key)
        updateDrawing()
        canvas?.focusActiveLeaf()
        canvas?.windowKeyChanged(true)
        guard !enteredFullScreenOnce, let window else { return }
        enteredFullScreenOnce = true
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                if !window.styleMask.contains(.fullScreen) { window.toggleFullScreen(nil) }
                self.endLaunchHold()
            }
        }
    }

    func endLaunchHold() {
        guard holdingForLaunch else { return }
        holdingForLaunch = false
        canvas?.endTransition()
        presentRoomContent()
    }

    public func windowWillEnterFullScreen(_ notification: Notification) { beginFullScreenMove() }
    public func windowWillExitFullScreen(_ notification: Notification) { beginFullScreenMove() }

    public func windowDidEnterFullScreen(_ notification: Notification) {
        log.notice("entered full screen at \(String(describing: self.window?.frame.size), privacy: .public)")
        endFullScreenMove()
        smoke?.launchRun?.event(.fullScreen)
    }

    public func windowDidExitFullScreen(_ notification: Notification) { endFullScreenMove() }

    public func windowDidFailToEnterFullScreen(_ window: NSWindow) {
        log.error("the window could not enter full screen")
        endFullScreenMove()
        // A quit run drives the card, which needs a key window and no more, so it goes on in the window it has.
        if smoke?.plan.quitConfirm == true { return smoke?.launchRun?.event(.windowed) ?? () }
        smoke?.launchRun?.fail("the window could not enter full screen")
    }

    public func windowDidFailToExitFullScreen(_ window: NSWindow) { endFullScreenMove() }

    private func beginFullScreenMove() {
        guard !movingFullScreen else { return }
        movingFullScreen = true
        canvas?.beginTransition()
    }

    private func endFullScreenMove() {
        if movingFullScreen {
            movingFullScreen = false
            canvas?.endTransition()
        }
        canvas?.relayout()
        presentRoomContent()
    }

    public func windowDidResignKey(_ notification: Notification) {
        updateDrawing()
        canvas?.windowKeyChanged(false)
    }
    public func windowDidChangeOcclusionState(_ notification: Notification) { updateDrawing() }

    private func updateDrawing() {
        guard let window else { return }
        driver?.setCanDraw(window.isKeyWindow && window.occlusionState.contains(.visible) && !screensAsleep)
    }

    /// SPEC 14's commands come from ``CommandCatalog``. The ones this controller owns get their actions here, and
    /// the rest are listed disabled until their owner registers one under the same ID. In a room that holds no frames,
    /// the commands that act on frames read disabled.
    private func registerCommands() {
        let manager = self.manager
        let onFrames = Self.holdsFrames(manager)
        let actions: [CommandID: @MainActor () -> Void] = [
            .quit: { [weak self] in
                guard let self, !commands.keyIsRepeat else { return }
                quitConfirmation.quit()
            },
            .quitAndEndSessions: { [weak self] in self?.quitAndEndSessions() },
            .newFrame: { [weak self] in self?.newFrames.start(.shell) },
            .newClaudeFrame: { [weak self] in self?.newFrames.start(.claude) },
            .nextWaitingFrame: { manager.jumpToWaiting() },
            .previousFrame: { manager.jumpBack() },
            .commandPalette: { [weak self] in self?.palette?.toggle() },
            .settings: { [weak self] in self?.settings?.toggle() },
            .usage: { [weak self] in self?.usageCard?.toggle() },
            .setUp: { [weak self] in self?.startSetup() },
            .remoteControl: { [weak self] in self?.connectActiveFrameToRemoteControl() },
            .biggerFont: { [weak self] in
                guard let self else { return }
                setPointSize((canvas?.pointSize ?? Self.gridSize) + 1)
            },
            .smallerFont: { [weak self] in
                guard let self else { return }
                setPointSize((canvas?.pointSize ?? Self.gridSize) - 1)
            },
            .actualFontSize: { [weak self] in self?.setPointSize(Self.gridSize) },
        ]
        let enabled: [CommandID: @MainActor () -> Bool] = [
            .commandPalette: { [weak self] in self?.palette != nil },
            .settings: { [weak self] in self?.settings != nil },
            .usage: { [weak self] in self?.usageCard != nil && self?.usage.isEmpty == false && onFrames() },
            .newFrame: onFrames,
            .newClaudeFrame: onFrames,
            .biggerFont: onFrames,
            .smallerFont: onFrames,
            .actualFontSize: onFrames,
            .remoteControl: { [weak self] in
                guard let self, onFrames(), let id = manager.canvas.active else { return false }
                return remoteControl?.canConnect(id) ?? false
            },
            .copy: { NSApp.target(forAction: #selector(NSText.copy(_:)), to: nil, from: nil) != nil },
            .paste: { NSApp.target(forAction: #selector(NSText.paste(_:)), to: nil, from: nil) != nil },
        ]
        for spec in CommandCatalog.all {
            let id = spec.id
            if let action = actions[id] {
                commands.register(Command(spec, isEnabled: enabled[id] ?? { true }, action: action))
            } else if id == .toggleSidebar {
                registerSidebarToggle(hidden: manager.sidebarHidden)
            } else if Self.isFrameCommand(id) {
                registerFrameCommand(id, onFrames: onFrames)
            } else if id == .copy || id == .paste {
                // Copy and Paste go to whatever holds focus, as they do in every Mac app.
                let selector = id == .copy ? #selector(NSText.copy(_:)) : #selector(NSText.paste(_:))
                commands.register(Command(spec, isEnabled: enabled[id] ?? { true }) { NSApp.sendAction(selector, to: nil, from: nil) })
            } else {
                commands.register(.waiting(spec))
            }
        }
    }

    /// Hide Sidebar says Show Sidebar while it is hidden, in the View menu and the palette alike. The registry takes the
    /// new title in the command's place, so both read it again.
    private func registerSidebarToggle(hidden: Bool) {
        guard var spec = CommandCatalog.spec(.toggleSidebar) else { return }
        let manager = self.manager
        if hidden { spec = CommandSpec(spec.id, "Show Sidebar", spec.shortcut, spec.group) }
        commands.register(Command(spec) { manager.setSidebarHidden(!manager.sidebarHidden) })
    }

    private static func holdsFrames(_ manager: SessionManager) -> @MainActor () -> Bool {
        { RoomCatalog.content(of: manager.room) == .frames }
    }

    /// Installs the commands a kind of room content brings. Each runs, holds its keys and shows in the menus only while
    /// a room holding `content` shows, and elsewhere leaves the menus and the palette with no keys. A frame number on
    /// one of those keys gives it up meanwhile, since the menu bar stops at the first item with a matching key even
    /// when that item is off.
    func setCommands(_ commands: [Command], for content: RoomContent) {
        contentCommands.removeAll { $0.content == content }
        contentCommands.append((content, commands))
        registerContentCommands()
    }

    private func registerContentCommands() {
        guard !contentCommands.isEmpty else { return }
        let manager = self.manager
        let shown = RoomCatalog.content(of: manager.room)
        var taken: Set<KeyEquivalent> = []
        for (content, list) in contentCommands {
            for var command in list {
                let enabled = command.isEnabled
                command.isEnabled = { RoomCatalog.content(of: manager.room) == content && enabled() }
                command.isShown = { RoomCatalog.content(of: manager.room) == content }
                if content == shown {
                    taken.formUnion([command.shortcut].compactMap(\.self) + command.aliases)
                } else {
                    command.shortcut = nil
                    command.aliases = []
                }
                commands.register(command)
            }
        }
        for number in 1...9 {
            let id = CommandID.selectFrame(number)
            let key = CommandCatalog.spec(id)?.shortcut
            registerFrameCommand(id, onFrames: Self.holdsFrames(manager), keyed: key.map { !taken.contains($0) } ?? true)
        }
    }

    private static func frameNumber(_ id: CommandID) -> Int? {
        (1...9).first { CommandID.selectFrame($0) == id }
    }

    /// Cmd-W and Cmd-1 to Cmd-9, which act on the shown room's canvas (SPEC 14).
    private static func isFrameCommand(_ id: CommandID) -> Bool {
        id == .closeFrame || frameNumber(id) != nil
    }

    private func registerFrameCommand(_ id: CommandID, onFrames: @escaping @MainActor () -> Bool, keyed: Bool = true) {
        guard let base = CommandCatalog.spec(id) else { return }
        let manager = self.manager
        if let number = Self.frameNumber(id) {
            var command = Command(base, isEnabled: { manager.canvas.session(number: number) != nil }) {
                if !manager.activate(number: number) { NSSound.beep() }
            }
            if !keyed { command.shortcut = nil }
            commands.register(command)
        } else {
            commands.register(Command(base, isEnabled: { onFrames() && manager.canvas.active != nil }) { [weak self] in self?.closeActiveFrame() })
        }
    }

    /// The palette, the Dock bounce and Remote Control, which need the window.
    /// Made the first time Cmd-T or Cmd-Shift-T runs, once the window is there to hold it.
    private func makeNewFramePicker() -> NewFramePicker? {
        if let newFramePicker { return newFramePicker }
        guard let host else { return nil }
        let made = NewFramePicker(
            host: host, commands: commands, appearance: appearance, restoreFocus: { [weak self] in self?.canvas?.focusActiveLeaf() })
        newFramePicker = made
        return made
    }

    private func startPalette(host: WindowHost, canvas: CanvasView) {
        let manager = self.manager
        palette = CommandPalette(
            host: host, commands: commands, sessions: manager.sessionsModel, appearance: appearance,
            uses: { manager.paletteUse }, remember: { manager.setPaletteUse($0) },
            activate: { manager.activate($0) }, restoreFocus: { [weak canvas] in canvas?.focusActiveLeaf() })
        let remote = RemoteControl(
            agent: { manager.record(for: $0)?.agent }, summary: { manager.sessionsModel[$0] },
            isClaude: { id in
                if case .claude? = manager.record(for: id)?.kind { true } else { false }
            },
            send: { [weak canvas] id, line in
                guard let input = canvas?.input else { return }
                input.text(line, to: id)
                input.key(KeyEvent(key: .enter), to: id)
            })
        remoteControl = remote
        remoteObservation = manager.sessionsModel.observe { _ in remote.sessionsChanged() }
    }

    /// Settings (SPEC 11.5): the wordmark, Cmd-comma and the palette all open it through the one command.
    private func startSettings(host: WindowHost, canvas: CanvasView) {
        let model = SettingsModel(
            defaults: defaults, commands: commands, pointSize: { [weak canvas] in canvas?.pointSize ?? Self.gridSize },
            framesShowingText: { [weak canvas] in canvas?.framesShowingText ?? 0 }, applyIcon: { [weak self] in self?.applyIcon($0) },
            applyOption: { [weak canvas] in canvas?.optionAsAlt = $0.alt })
        settings = SettingsPresenter(
            host: host, commands: commands, appearance: appearance, model: model, restoreFocus: { [weak canvas] in canvas?.focusActiveLeaf() })
        canvas.sidebar.navigator = makeNavigator?(canvas.sidebar) ?? SwitchNavigator(headers: roomHeaders)
        if let drawer = makeDrawer?() { canvas.sidebar.install(drawer: drawer) }
    }

    /// The usage card (SPEC 11.14) reads the room on screen: its monitor, and Claude Code's stats in its login's folder.
    private func startUsageCard(host: WindowHost, canvas: CanvasView) {
        let home = manager.environment.home
        usageCard = UsagePresenter(
            host: host, commands: commands, appearance: appearance,
            source: { [weak self] in
                guard let self, let monitor = usage[manager.room] else { return nil }
                let room = manager.room
                return UsagePresenter.Source(
                    room: room, roomName: manager.roomName(room), monitor: monitor, configFolder: RoomCatalog.configDirectory(of: room, home: home) ?? home + "/.claude")
            },
            restoreFocus: { [weak canvas] in canvas?.focusActiveLeaf() })
        canvas.sidebar.usageButton.onActivate = { [weak self] in self?.commands.perform(.usage) }
    }

    /// Quit asks first (SPEC 11.10). The card comes forward over settings or the palette, which close, and the owner's
    /// answer goes back to the decision that is waiting on it.
    private func startQuitConfirmation(host: WindowHost, canvas: CanvasView) {
        let presenter = QuitPresenter(
            host: host, commands: commands, appearance: appearance, restoreFocus: { [weak canvas] in canvas?.focusActiveLeaf() },
            closeOthers: { [weak self] in
                self?.settings?.close()
                self?.usageCard?.close()
                self?.palette?.close()
                self?.canvas?.sidebar.controller?.cancelRename()
            },
            reveal: { [weak self] in self?.revealForQuit() })
        presenter.onQuit = { [weak self] in self?.quitConfirmation.confirm() }
        presenter.onCancel = { [weak self] in self?.quitConfirmation.cancel() }
        quitPresenter = presenter
    }

    /// A quit from the Dock can come while the window is minimized or the app is hidden, and the card is never asked
    /// for out of sight.
    private func revealForQuit() {
        NSApp.unhide(nil)
        NSApp.activate()
        if window?.isMiniaturized == true { window?.deminiaturize(nil) }
        window?.makeKeyAndOrderFront(nil)
    }

    /// The Dock shows the chosen icon at once while pli runs.
    private func applyIcon(_ icon: AppIcon) {
        // The Dock tile plug-in draws the choice while pli is closed, and hears this to redraw (SPEC 11.6).
        DistributedNotificationCenter.default().postNotificationName(
            Notification.Name("com.chasegobble.pli.appIconChanged"), object: nil, userInfo: nil, deliverImmediately: true)
        guard let image = AppIconImages.dock(icon) else { return }
        NSApp.applicationIconImage = image
    }

    private func connectActiveFrameToRemoteControl() {
        guard let id = manager.canvas.active else { return }
        remoteControl?.connect(id)
    }

    /// Ends every session and quits, after asking once, as SPEC 14 words it. The ordinary quit leaves them running.
    private func quitAndEndSessions() {
        let ids = manager.canvas.leaves
        guard !ids.isEmpty, let window else { return quitConfirmation.quitWithoutAsking() }
        let alert = NSAlert()
        alert.messageText = ids.count == 1 ? "End the one session and quit?" : "End all \(ids.count) sessions and quit?"
        alert.informativeText = "Quitting any other way leaves every session running."
        alert.addButton(withTitle: "End and Quit")
        alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: window) { response in
            MainActor.assumeIsolated {
                guard response == .alertFirstButtonReturn else { return }
                for id in ids { self.manager.close(id) }
                self.quitConfirmation.quitWithoutAsking()
            }
        }
    }

    /// One rebuild per turn of the run loop, however many commands an owner registers at once.
    private func scheduleMenuRebuild() {
        guard menuRebuild == nil else { return }
        let rebuild = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.menuRebuild = nil
                NSApp.mainMenu = MainMenu.make(commands: self.commands)
            }
        }
        menuRebuild = rebuild
        DispatchQueue.main.async(execute: rebuild)
    }

    /// Asks first, in one line naming the program, when the frame is busy, as SPEC 6.4 asks.
    private func closeActiveFrame() {
        guard let id = manager.canvas.active else { return }
        guard let program = manager.confirmationNeeded(toClose: id), let window else {
            manager.close(id)
            return
        }
        let alert = NSAlert()
        alert.messageText = "\(program) is still running in frame 1. Close it?"
        alert.addButton(withTitle: "Close")
        alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: window) { [weak self] response in
            MainActor.assumeIsolated {
                if response == .alertFirstButtonReturn { self?.manager.close(id) }
            }
        }
    }

    private static let gridSize = Double(Typography.grid)
    private static let gridSizes = Double(Typography.gridSizes.lowerBound)...Double(Typography.gridSizes.upperBound)

    private var storedPointSize: Double {
        let stored = defaults.double(forKey: "FontSize")
        return Self.gridSizes.contains(stored) ? stored : Self.gridSize
    }

    private func setPointSize(_ size: Double) {
        let clamped = min(max(size, Self.gridSizes.lowerBound), Self.gridSizes.upperBound)
        guard let canvas, clamped != canvas.pointSize else { return }
        canvas.pointSize = clamped
        defaults.set(clamped, forKey: "FontSize")
    }

    /// A review aid: with PLI_CAPTURE_PATH set, the active leaf's first frame with content is written there once.
    private func captureOnce(_ id: SessionID) {
        guard !captured, let capturePath, id == manager.canvas.active, manager.terminal(for: id) != nil, let driver else { return }
        do {
            guard let image = try driver.capture(id) else { return }
            let url = URL(fileURLWithPath: capturePath)
            guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
                return log.error("no capture file at \(capturePath, privacy: .public)")
            }
            CGImageDestinationAddImage(destination, image, nil)
            captured = CGImageDestinationFinalize(destination)
        } catch {
            log.error("a capture failed: \(String(describing: error), privacy: .public)")
        }
    }
}

extension AppController {
    private static let setupLog = Logger(subsystem: "com.chasegobble.pli", category: "setup")

    private func startPendingSetup() {
        guard setupPending, windowSettled else { return }
        setupPending = false
        startSetup()
    }

    /// Set Up pli, and a first launch's own run: Personal comes on screen and the Setup frame opens there, Claude Code
    /// with the guide when a login shell finds `claude`, else the install panel. An earlier panel goes first.
    func startSetup() {
        manager.closeSetupPanels()
        if manager.room != .personal { canvas?.sidebar.controller?.setChoice(.personal) }
        let home = manager.environment.home
        let host = setup ?? .live
        Task { [weak self] in
            let searchPath = await host.searchPath()
            guard let self else { return }
            guard let folder = SetupLaunch.claudeFolder(searchPath: searchPath, home: home, isExecutable: host.isExecutable) else {
                manager.openSetup(arguments: nil)
                return
            }
            guard let arguments = setupArguments(template: host.template()) else { return }
            manager.openSetup(arguments: arguments, pathFolder: searchPath.contains(folder) ? nil : folder)
        }
    }

    /// The guide is written out fresh each run with this build's path to `pli`. A build with no bundled CLI names it bare.
    private func setupArguments(template: String?) -> [String]? {
        guard let template else {
            Self.setupLog.error("setup.md is not in this build")
            return nil
        }
        let command = SetupGuide.command(cli: manager.environment.cli ?? "pli")
        do {
            let guide = try SetupGuide.write(
                SetupGuide.compose(template, command: command, sections: SetupGuide.sections), to: manager.environment.stateDirectory)
            return SetupLaunch.arguments(guide: guide.path, command: command)
        } catch {
            Self.setupLog.error("the setup guide could not be written: \(String(describing: error), privacy: .public)")
            return nil
        }
    }
}

/// The app lives as long as the process, so the requests it answers hold it strongly.
extension AppController: AppRequestHandler {
    var home: String { manager.environment.home }
    var shownRoom: Room { manager.room }

    func roomName(_ room: Room) -> String { manager.roomName(room) }

    /// With no room named, from a room that holds no frames, the room of frames the owner was last in comes on screen.
    func open(_ place: SessionPlace, kind: NewLeaf?, room: Room?) -> OpenOutcome {
        var target = room ?? manager.room
        if room == nil, RoomCatalog.content(of: manager.room) != .frames {
            target = manager.framesRoom
            canvas?.sidebar.controller?.setChoice(target)
        }
        return manager.openRequested(place, kind: kind, room: target)
    }

    func pin(_ places: [SessionPlace]) -> [SessionPlace] { manager.pin(places) }

    func unpin(_ worktrees: [String]) -> [String] { manager.unpin(worktrees) }

    /// Kept as the switch's own field keeps a typed name.
    func rename(_ room: Room, to name: String) -> String {
        let kept = String(name.prefix(SidebarController.roomNameLimit)).trimmingCharacters(in: .whitespaces)
        manager.renameRoom(room, to: kept)
        canvas?.sidebar.controller?.reload()
        return manager.roomName(room)
    }

    func grokBots() -> [GrokBot] { GrokRoute.bots(manager.environment.stateDirectory) }

    /// The file changes whether or not the room is there, so bots named before the key is kept show at the next launch.
    func keepGrokBot(_ entry: GrokBotFile.Entry) -> Result<[GrokBot], GrokBotFile.Refusal> {
        GrokBotFile.keep(entry, in: manager.environment.stateDirectory).map { entries in
            GrokRoute.botsChanged()
            return GrokBotFile.bots(from: entries)
        }
    }
}
