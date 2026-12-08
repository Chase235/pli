import AppKit
import Darwin
import ImageIO
import PliDesign
import PliProtocol
import PliRender
import PliState
import PliTerminal
import UniformTypeIdentifiers
import os

enum SmokeError: Error, CustomStringConvertible {
    case usage
    case folder(String)

    var description: String {
        switch self {
        case .usage: "usage: pli --smoke <absolute folder for the captures> [--sessions 1...10] [--rest 1...600 seconds] [--rooms] [--display 14in|odyssey] [--settings] [--squeeze] [--launch [--quit-confirm [--quit-with-return | --quit-as-logout]]]"
        case .folder(let problem): problem
        }
    }
}

/// `pli --smoke <folder>`: one login /bin/sh session through the bundled helper, in folders of its own under the
/// user's temporary directory, so it never touches the owner's state or sessions. The window is laid out but never
/// shown, so this drives the frames. The first frame that shows the prompt goes to `first-frame.png`, a line typed
/// through Key events to `typed.png` once its output draws. After 5 s at rest, as SPEC 16.3 measures, it reads the
/// footprint and CPU time of pli and its helper, and the session closes before pli exits.
@MainActor
final class SmokeRun {
    enum Phase {
        case prompt
        case typed(ContinuousClock.Instant)
        /// Waiting for the refresh after the last frame, which settles the surfaces, before the rest begins.
        case settling
        /// Sessions past the first three open one at a time, each after the last shows its prompt, so the ones the
        /// canvas pushes off have drawn and leave it the way they do in use.
        case opening
        case resting
        case finished
    }

    static let window = CGSize(width: 1800, height: 1131)
    /// A window that holds one frame, which the squeeze run takes the canvas down to and back from.
    static let narrowWindow = CGSize(width: 700, height: 900)
    static let line = "echo smoke-$((6*7))"
    static let deadline = Duration.seconds(30)

    /// How many sessions the run holds and for how long it measures them at rest.
    struct Plan: Equatable {
        var sessions = 1
        var rest = Duration.seconds(5)
        /// Opens settings before the rest begins, so the rest measures the open card.
        var settings = false
        /// Narrows the window to hold one frame and widens it again before the rest, then checks that every session
        /// is back on the canvas and that the saved canvas never lost one.
        var squeeze = false
        /// Runs the app's own launch, splash and full screen included, instead of a window that is never shown.
        var launch = false
        /// With the launch, Cmd-Q opens the quit card for the rest and Escape closes it, and a last Cmd-Q or Return
        /// quits, all through the app's own event loop (SPEC 11.10).
        var quitConfirm = false
        /// How a quit run ends the app once it has seen the card open and close.
        var quitEnding = QuitEnding.secondCmdQ
        /// Opens the later half of the sessions in the other room, walks the rooms back and forth before the rest to time the
        /// switch, then rests in the room it started in (SPEC 16.3).
        var rooms = false
        var display = Display.fourteen
    }

    /// The geometry the run stands for. The window is never shown, so this sets its size and nothing else.
    enum Display: Equatable {
        case fourteen
        case odyssey

        @MainActor var window: CGSize { self == .fourteen ? SmokeRun.window : CGSize(width: 2560, height: 1440) }
    }

    enum QuitEnding: Equatable {
        /// A second Cmd-Q while the card shows.
        case secondCmdQ
        /// Return while the card shows.
        case returnKey
        /// The quit Apple event with a log out as its reason, which goes straight through with no card.
        case logOut
    }

    let folder: URL
    let scratch: URL
    let environment: SessionEnvironment
    let plan: Plan
    let launched = ContinuousClock.now
    private var phase = Phase.prompt
    private var sessions: [SessionID] = []
    /// Steps in a row with nothing to draw. Every leaf's own wake, such as a resize's reveal, has fired by 120 of them.
    private var idleSteps = 0
    private static let settledSteps = 120
    /// The leaves the run's window holds at once (SPEC 5), so the opening of more sessions is staged past it.
    private static let onCanvasAtOnce = 3
    private enum Squeeze { case waiting, narrowed, widened, done }
    private var squeeze = Squeeze.waiting
    private var walkedRooms = false
    private var timer: Timer?
    private var firstFrame: Duration?
    private var report: [String] = []
    weak var manager: SessionManager?
    private weak var canvas: CanvasView?
    private var driver: FrameDriver?
    /// The host the window holds when the plan opens settings, which needs one to put its card over.
    private(set) var host: WindowHost?
    /// Runs as the rest begins.
    var beforeRest: (() -> Void)?
    /// The measurements of a launch run (SPEC 16.3).
    var launchRun: LaunchRun?
    /// The quit run's drive of the card, which a launch run with `--quit-confirm` sets.
    var quitProbe: QuitProbe?
    /// Set when the run is about to ask the app to quit, so the quit that follows is the run's end and not a failure.
    var quitExpected = false

    /// The folder after `--smoke`, or nil when pli was not asked for a smoke run.
    static func folder(in arguments: [String]) throws(SmokeError) -> String? {
        guard let index = arguments.firstIndex(of: "--smoke") else { return nil }
        guard index + 1 < arguments.count, arguments[index + 1].hasPrefix("/") else { throw .usage }
        return arguments[index + 1]
    }

    static func plan(in arguments: [String]) throws(SmokeError) -> Plan {
        var plan = Plan()
        func value(of flag: String, within range: ClosedRange<Int>) throws(SmokeError) -> Int? {
            guard let index = arguments.firstIndex(of: flag) else { return nil }
            guard index + 1 < arguments.count, let number = Int(arguments[index + 1]), range.contains(number) else { throw .usage }
            return number
        }
        if let sessions = try value(of: "--sessions", within: 1...10) { plan.sessions = sessions }
        if let rest = try value(of: "--rest", within: 1...600) { plan.rest = .seconds(rest) }
        plan.rooms = arguments.contains("--rooms")
        if let index = arguments.firstIndex(of: "--display") {
            guard index + 1 < arguments.count, let display = ["14in": Display.fourteen, "odyssey": .odyssey][arguments[index + 1]] else { throw .usage }
            plan.display = display
        }
        plan.settings = arguments.contains("--settings")
        plan.squeeze = arguments.contains("--squeeze")
        plan.launch = arguments.contains("--launch")
        plan.quitConfirm = arguments.contains("--quit-confirm")
        let withReturn = arguments.contains("--quit-with-return"), asLogout = arguments.contains("--quit-as-logout")
        if (plan.quitConfirm || withReturn || asLogout) && !plan.launch { throw .usage }
        if (withReturn || asLogout) && !plan.quitConfirm || withReturn && asLogout { throw .usage }
        plan.quitEnding = withReturn ? .returnKey : asLogout ? .logOut : .secondCmdQ
        return plan
    }

    init(folder: String, plan: Plan = Plan(), bundle: Bundle = .main) throws(SmokeError) {
        self.plan = plan
        self.folder = URL(fileURLWithPath: folder, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: self.folder, withIntermediateDirectories: true)
        } catch {
            throw .folder("cannot create \(folder): \(error)")
        }
        // Socket paths must fit in 103 bytes, so the runtime folder sits in the short per-user temporary folder.
        let size = confstr(_CS_DARWIN_USER_TEMP_DIR, nil, 0)
        var base = [CChar](repeating: 0, count: max(size, 1))
        confstr(_CS_DARWIN_USER_TEMP_DIR, &base, base.count)
        var template = Array((Self.text(base) + "pli-smoke-XXXXXX").utf8CString)
        guard mkdtemp(&template) != nil else { throw .folder("cannot create a private temporary folder") }
        scratch = URL(fileURLWithPath: Self.text(template), isDirectory: true)
        let home = scratch.appending(path: "home", directoryHint: .isDirectory)
        let support = scratch.appending(path: "support", directoryHint: .isDirectory)
        do {
            try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
            // The login shell's prompt names the host and the account unless the profile sets one.
            try Data("PS1='$ '\nexport PS1\n".utf8).write(to: home.appending(path: ".profile"))
        } catch {
            throw .folder("cannot prepare \(home.path): \(error)")
        }
        guard let runtime = try? RuntimeDirectory(temporaryDirectory: scratch.path) else {
            throw .folder("\(scratch.path) is not an absolute path")
        }
        let version = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? Release.version
        environment = SessionEnvironment(
            runtime: runtime, stateDirectory: support,
            helpersDirectory: support.appending(path: "helpers", directoryHint: .isDirectory),
            helperSource: SessionEnvironment.helperSource(bundle), build: "pli \(version) smoke",
            processEnvironment: [
                "PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "HOME": home.path, "SHELL": "/bin/sh", "LANG": "en_US.UTF-8",
            ],
            home: home.path, locale: "en_US")
    }

    func makeWindow(_ canvas: CanvasView) -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: plan.display.window), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.backgroundColor = canvas.appearanceModel.tokens.nsColor(.bg)
        if plan.settings {
            let host = WindowHost(canvas: canvas)
            host.frame = NSRect(origin: .zero, size: plan.display.window)
            self.host = host
            window.contentView = host
        } else {
            window.contentView = canvas
        }
        canvas.frame = NSRect(origin: .zero, size: plan.display.window)
        return window
    }

    func begin(manager: SessionManager, canvas: CanvasView, driver: FrameDriver?) {
        self.manager = manager
        self.canvas = canvas
        self.driver = driver
        guard let driver else { return finish(1, "Metal is unavailable, so no leaf can draw") }
        driver.setCanDraw(true)
        driver.onPresent = { [weak self] id in self?.presented(id) }
        canvas.relayout()
        manager.start()
        let count = min(plan.sessions, Self.onCanvasAtOnce)
        // A rooms run puts the later half in the other room, so each switch brings frames with text onto the canvas.
        let shown = plan.rooms ? (count + 1) / 2 : count
        sessions = (0..<shown).map { _ in manager.openLeaf(.shell) }
        if count > shown {
            let home = manager.room
            manager.setRoom(RoomCatalog.next(after: home))
            sessions += (shown..<count).map { _ in manager.openLeaf(.shell) }
            manager.setRoom(home)
        }
        canvas.windowKeyChanged(true)
        let timer = Timer(timeInterval: 1.0 / 120, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.step() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func presented(_ id: SessionID) {
        guard id == sessions.first, let manager, let canvas, let driver else { return }
        let lines = ((try? manager.terminal(for: id)?.screenText()) ?? "").split(separator: "\n")
        switch phase {
        case .prompt:
            if firstFrame == nil {
                firstFrame = .now - launched
                note("first frame \(Self.milliseconds(firstFrame)) after launch")
            }
            guard lines.last(where: { !$0.isEmpty }) == "$" else { return }
            let drew = ContinuousClock.now - launched
            guard write(id, driver, as: "first-frame.png") else { return }
            note("the first frame with the prompt drew \(Self.milliseconds(drew)) after launch")
            for character in Self.line {
                canvas.input.key(KeyEvent(key: .unidentified, text: String(character)), to: id)
            }
            canvas.input.key(KeyEvent(key: .enter), to: id)
            phase = .typed(.now)
        case .typed(let typed):
            guard lines.contains(where: { $0 == "smoke-42" }) else { return }
            let drew = ContinuousClock.now - typed
            guard write(id, driver, as: "typed.png") else { return }
            note("typed \"\(Self.line)\" as \(Self.line.count + 1) Key events; its output drew \(Self.milliseconds(drew)) later")
            note("frames on the CPU \(driver.frames.cpu), on the GPU \(driver.frames.gpu)")
            let helper = helperPID(id)
            note("footprint as the last frame drew: pli \(Self.megabytes(Self.usage(getpid())?.footprint)), its helper \(Self.megabytes(helper.flatMap(Self.usage)?.footprint))")
            phase = plan.sessions > sessions.count ? .opening : .settling
        case .opening, .settling, .resting, .finished:
            return
        }
    }

    private func rested(before: (app: Usage?, helpers: [pid_t: Usage?])) {
        guard let manager else { return finish(1, "the session manager went away") }
        let app = Self.usage(getpid())
        let onCanvas = manager.canvas.onCanvas.count
        note("peak footprint of pli since launch \(Self.megabytes(app?.peakFootprint))")
        note("\(plan.rest) at rest with \(sessions.count) session\(sessions.count == 1 ? "" : "s"), \(onCanvas) on canvas: footprint pli \(Self.megabytes(app?.footprint)), CPU pli \(Self.cpu(before.app, app))")
        for (index, helper) in before.helpers.keys.sorted().enumerated() {
            let now = Self.usage(helper)
            note("helper \(index + 1): footprint \(Self.megabytes(now?.footprint)), CPU \(Self.cpu(before.helpers[helper] ?? nil, now))")
        }
        let total = (app?.footprint ?? 0) + before.helpers.keys.reduce(UInt64(0)) { $0 + (Self.usage($1)?.footprint ?? 0) }
        note("total footprint, pli plus every helper: \(Self.megabytes(total))")
        note("the display link runs: \(driver?.isRunning == true), a refresh is due: \(driver?.wantsRefresh == true)")
        let closed = ContinuousClock.now
        let helpers = Array(before.helpers.keys)
        for id in sessions { manager.close(id) }
        guard helpers.count == sessions.count else { return finish(1, "a helper's info file was gone before Close") }
        while helpers.contains(where: Self.isRunning), ContinuousClock.now - closed < .seconds(5) { usleep(100) }
        guard !helpers.contains(where: Self.isRunning) else { return finish(1, "a helper outlived Close by 5 s") }
        note("every session closed and its helper exited \(Self.milliseconds(.now - closed)) after Close was asked for")
        finish(0, nil)
    }

    /// Whether every session on canvas shows its prompt. A session off canvas has no mirror to read.
    private func allPrompted() -> Bool {
        guard let manager else { return false }
        return sessions.filter { manager.canvas.onCanvas.contains($0) }.allSatisfy { id in
            let lines = ((try? manager.terminal(for: id)?.screenText()) ?? "").split(separator: "\n")
            return lines.last(where: { !$0.isEmpty }) == "$"
        }
    }

    private func step() {
        driver?.refresh()
        idleSteps = driver?.wantsRefresh == false ? idleSteps + 1 : 0
        if case .opening = phase, let manager, allPrompted(), idleSteps >= 2 {
            sessions.append(manager.openLeaf(.shell))
            if sessions.count == plan.sessions { phase = .settling }
            idleSteps = 0
            return
        }
        if case .settling = phase, idleSteps >= Self.settledSteps, allPrompted() {
            if squeezeNext() { return }
            // The walk's reattached frames redraw as their snapshots land, so the run settles again before it rests.
            if plan.rooms, !walkedRooms {
                walkedRooms = true
                exerciseRooms()
                idleSteps = 0
                return
            }
            phase = .resting
            timer?.invalidate()
            timer = nil
            beforeRest?()
            let helpers = sessions.compactMap(helperPID)
            let before = (Self.usage(getpid()), Dictionary(uniqueKeysWithValues: helpers.map { ($0, Self.usage($0)) }))
            let rest = plan.rest.components
            DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(Int(rest.seconds))) { [weak self] in
                MainActor.assumeIsolated { self?.rested(before: before) }
            }
            return
        }
        if .now - launched > Self.deadline {
            finish(1, "no frame with the prompt and the typed line within \(Self.deadline)")
        }
    }

    /// The squeeze, a step at a time as the canvas settles: narrow the window so the cap falls to one, widen it so the
    /// cap returns to ten, then check that every session shows and that the saved canvas held all of them throughout.
    /// True while it still has a step to take.
    private func squeezeNext() -> Bool {
        guard plan.squeeze, let manager, let canvas else { return false }
        let wanted = sessions.count
        let onCanvas = manager.canvas.onCanvas.count
        switch squeeze {
        case .waiting:
            canvas.setFrameSize(Self.narrowWindow)
            canvas.relayout()
            note("window \(Int(Self.narrowWindow.width)) x \(Int(Self.narrowWindow.height)): \(manager.canvas.onCanvas.count) of \(wanted) sessions on canvas")
            squeeze = .narrowed
        case .narrowed:
            manager.flushSave()
            let narrow = (try? StateStore(directory: environment.stateDirectory).load().state.canvas.count) ?? 0
            note("saved while narrow: the canvas holds \(narrow) of \(wanted) sessions")
            guard narrow == wanted else { finish(1, "the narrow window rewrote the saved canvas to \(narrow) of \(wanted) sessions"); return true }
            canvas.setFrameSize(plan.display.window)
            canvas.relayout()
            note("window \(Int(plan.display.window.width)) x \(Int(plan.display.window.height)): \(manager.canvas.onCanvas.count) of \(wanted) sessions on canvas")
            squeeze = .widened
        case .widened:
            note("settled: \(onCanvas) of \(wanted) sessions on canvas, \(manager.canvas.offCanvas.count) off")
            guard onCanvas == wanted else { finish(1, "only \(onCanvas) of \(wanted) sessions came back to the canvas"); return true }
            if let driver, let active = manager.canvas.active { _ = write(active, driver, as: "refilled.png") }
            squeeze = .done
            return false
        case .done:
            return false
        }
        idleSteps = 0
        return true
    }

    /// Walks the rooms back and forth, timing each switch and the first tick of draws after a return, then leaves the run
    /// in the room it started in. Every number is main-thread time, since the window is never shown.
    private func exerciseRooms() {
        guard plan.rooms, let manager, let driver else { return }
        let home = manager.room
        func settle() {
            for _ in 0..<200 where driver.wantsRefresh { driver.refresh() }
        }
        func time(_ name: StaticString, _ body: () -> Void) -> Duration {
            let signposter = OSSignposter(subsystem: "com.chasegobble.pli", category: "room")
            let state = signposter.beginInterval(name)
            let began = ContinuousClock.now
            body()
            let took = ContinuousClock.now - began
            signposter.endInterval(name, state)
            return took
        }
        var away: [Duration] = [], back: [Duration] = [], firstTick: [Duration] = []
        for _ in 0..<12 {
            away.append(time("switchAway") { manager.setRoom(RoomCatalog.next(after: home)) })
            settle()
            back.append(time("switchBack") { manager.setRoom(home) })
            firstTick.append(time("firstDrawAfterReturn") { driver.refresh() })
            settle()
        }
        // The first round trip makes fonts and layers for the first time, so it is told apart from the 11 that follow.
        func range(_ values: [Duration]) -> String {
            let sorted = values.dropFirst().sorted()
            return "first \(Self.milliseconds(values.first)), then median \(Self.milliseconds(sorted[sorted.count / 2])), longest \(Self.milliseconds(sorted.last))"
        }
        note("rest in \(RoomCatalog.name(of: home)) on the \(plan.display == .odyssey ? "Odyssey" : "14-inch") layout")
        note("room switch to \(RoomCatalog.name(of: RoomCatalog.next(after: home))), 12 round trips: \(range(away))")
        note("room switch back to \(RoomCatalog.name(of: home)), 12 round trips: \(range(back)); the first refresh after it: \(range(firstTick))")
    }

    private func write(_ id: SessionID, _ driver: FrameDriver, as name: String) -> Bool {
        let url = folder.appending(path: name)
        do {
            guard let image = try driver.capture(id),
                  let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)
            else { return false }
            CGImageDestinationAddImage(destination, image, nil)
            guard CGImageDestinationFinalize(destination) else { return false }
            note("wrote \(url.path), \(image.width) x \(image.height) pixels")
            return true
        } catch {
            finish(1, "the capture failed: \(error)")
            return false
        }
    }

    /// Ends what this run started, whatever happened, and leaves no process and no folder behind but the captures.
    func finish(_ code: Int32, _ problem: String?) {
        if case .finished = phase { return }
        phase = .finished
        timer?.invalidate()
        timer = nil
        if let problem { note("failed: \(problem)") }
        manager?.flushSave()
        manager?.disconnect()
        let pids = helperPIDs()
        for pid in pids { kill(pid, SIGTERM) }
        let deadline = ContinuousClock.now + .seconds(5)
        while pids.contains(where: Self.isRunning), ContinuousClock.now < deadline { usleep(10_000) }
        for pid in pids where Self.isRunning(pid) { kill(pid, SIGKILL) }
        try? FileManager.default.removeItem(at: scratch)
        print(report.map { "pli smoke: " + $0 }.joined(separator: "\n"))
        fflush(stdout)
        exit(code)
    }

    func note(_ line: String) {
        report.append(line)
    }

    func helperPID(_ id: SessionID) -> pid_t? {
        guard let data = FileManager.default.contents(atPath: environment.runtime.infoPath(for: id)),
              let info = try? JSONDecoder().decode(HelperInfo.self, from: data)
        else { return nil }
        return info.pid
    }

    func helperPIDs() -> [pid_t] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: environment.runtime.path)) ?? []
        return names.filter { $0.hasSuffix(".json") }.compactMap { name in
            guard let data = FileManager.default.contents(atPath: environment.runtime.path + "/" + name),
                  let info = try? JSONDecoder().decode(HelperInfo.self, from: data)
            else { return nil }
            return info.pid
        }
    }

    /// A process that has exited but is not yet reaped still answers `kill(pid, 0)`, so its state is read instead.
    static func isRunning(_ pid: pid_t) -> Bool {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0, size > 0 else { return false }
        return info.kp_proc.p_stat != SZOMB
    }

    struct Usage {
        var footprint: UInt64
        /// The kernel's own high-water mark, so a peak that lasts a few milliseconds is not missed.
        var peakFootprint: UInt64
        var cpuNanoseconds: UInt64
    }

    static func usage(_ pid: pid_t) -> Usage? {
        var usage = rusage_info_v4()
        let result = withUnsafeMutablePointer(to: &usage) { pointer in
            pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) }
        }
        guard result == 0 else { return nil }
        var timebase = mach_timebase_info_data_t()
        mach_timebase_info(&timebase)
        let ticks = usage.ri_user_time &+ usage.ri_system_time
        return Usage(footprint: usage.ri_phys_footprint, peakFootprint: usage.ri_lifetime_max_phys_footprint, cpuNanoseconds: ticks &* UInt64(timebase.numer) / UInt64(max(1, timebase.denom)))
    }

    static func cpu(_ before: Usage?, _ after: Usage?) -> String {
        guard let before, let after, after.cpuNanoseconds >= before.cpuNanoseconds else { return "unknown" }
        return String(format: "%.1f ms", Double(after.cpuNanoseconds - before.cpuNanoseconds) / 1_000_000)
    }

    private static func text(_ characters: [CChar]) -> String {
        String(decoding: characters.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    static func milliseconds(_ duration: Duration?) -> String {
        guard let duration else { return "unknown" }
        let (seconds, attoseconds) = duration.components
        return String(format: "%.1f ms", Double(seconds) * 1000 + Double(attoseconds) / 1e15)
    }

    static func megabytes(_ bytes: UInt64?) -> String {
        guard let bytes else { return "unknown" }
        return String(format: "%.1f MB", Double(bytes) / 1_000_000)
    }
}
