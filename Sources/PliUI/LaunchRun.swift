import Darwin
import Foundation
import PliProtocol
import PliTerminal

/// What `pli --smoke <folder> --launch` measures (SPEC 16.3): the app's own launch on synthetic sessions, splash and
/// full screen included. It reports the time from the process start to each step, to the interface taking keys and to
/// a typed line drawing, the footprint of the app and its helpers during the splash and 5 s after it, and the CPU
/// time over the seconds after that. With `PLI_NO_SPLASH` set it measures the same launch without the splash, 5 s
/// after the main window enters full screen, for a baseline.
@MainActor
final class LaunchRun {
    enum Event: Hashable {
        case splashShown, handoff, key, fullScreen, splashGone
        /// A quit run's window when the system refused full screen, as it does to an app that was not allowed to activate.
        case windowed
    }

    static let duringSplash = 3.0
    static let duringWarmth = 3.3
    static let duringHandoff = 3.9
    static let afterSplash = 5.0
    static let deadline = 60.0

    private unowned let smoke: SmokeRun
    private let manager: SessionManager
    private let canvas: CanvasView
    private let driver: FrameDriver?
    private var sessions: [SessionID] = []
    private var marks: [Event: Date] = [:]
    private let start: Date
    private var typed: Date?
    private var finished = false
    private let hasSplash: Bool

    init(smoke: SmokeRun, manager: SessionManager, canvas: CanvasView, driver: FrameDriver?, hasSplash: Bool) {
        self.smoke = smoke
        self.manager = manager
        self.canvas = canvas
        self.hasSplash = hasSplash
        self.driver = driver
        start = Self.processStart() ?? Date()
    }

    /// The process's own start time, so the launch is counted from the system's exec and not from our first line.
    static func processStart() -> Date? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0, size > 0 else { return nil }
        let time = info.kp_proc.p_un.__p_starttime
        return Date(timeIntervalSince1970: Double(time.tv_sec) + Double(time.tv_usec) / 1_000_000)
    }

    func begin(sessions count: Int) {
        sessions = (0..<count).map { _ in manager.openLeaf(.shell) }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.deadline) { [weak self] in
            MainActor.assumeIsolated { self?.fail("the launch did not finish within \(Int(Self.deadline)) s") }
        }
    }

    func event(_ event: Event) {
        guard !finished, marks[event] == nil else { return }
        let now = Date()
        marks[event] = now
        smoke.note("\(Self.name(event)) \(Self.milliseconds(now.timeIntervalSince(start))) after the process started")
        switch event {
        case .splashShown:
            wake(after: Self.duringSplash) { [self] in
                report("during the splash, \(Self.duringSplash) s in", usage: Self.sample(smoke, sessions))
            }
            wake(after: Self.duringHandoff) { [self] in
                report("as the main window enters full screen, \(Self.duringHandoff) s in", usage: Self.sample(smoke, sessions))
            }
            wake(after: Self.duringWarmth) { [self] in
                report("as the fill warms, \(Self.duringWarmth) s in", usage: Self.sample(smoke, sessions))
            }
        case .fullScreen, .windowed:
            typeALine()
            if !hasSplash { settleAndMeasure() }
        case .splashGone:
            if let problem = Self.problem(afterSplash: Set(marks.keys)) { return fail(problem) }
            settleAndMeasure()
        case .handoff, .key:
            break
        }
    }

    func fail(_ problem: String) {
        guard !finished else { return }
        finished = true
        smoke.finish(1, problem)
    }

    private func typeALine() {
        guard let first = sessions.first else { return }
        let line = SmokeRun.line
        typed = Date()
        driver?.onPresent = { [weak self] id in self?.presented(id, expecting: "smoke-42") }
        for character in line {
            canvas.input.key(KeyEvent(key: .unidentified, text: String(character)), to: first)
        }
        canvas.input.key(KeyEvent(key: .enter), to: first)
    }

    private func presented(_ id: SessionID, expecting text: String) {
        guard id == sessions.first, let typed, let terminal = manager.terminal(for: id) else { return }
        let lines = ((try? terminal.screenText()) ?? "").split(separator: "\n")
        guard lines.contains(where: { $0 == text }) else { return }
        self.typed = nil
        driver?.onPresent = nil
        smoke.note("the typed line's output drew \(Self.milliseconds(Date().timeIntervalSince(typed))) after it was typed, as the interface took keys")
    }

    private func settleAndMeasure() {
        let label = hasSplash ? "after the splash" : "after the main window entered full screen"
        wake(after: Self.afterSplash) { [self] in
            let before = Self.sample(smoke, sessions)
            report("\(Int(Self.afterSplash)) s \(label)", usage: before)
            smoke.note("peak footprint of pli since launch \(SmokeRun.megabytes(SmokeRun.usage(getpid())?.peakFootprint))")
            let rest = smoke.plan.rest
            // A quit run asks as the rest begins, so the rest measures the card.
            smoke.quitProbe?.ask()
            wake(after: Double(rest.components.seconds)) { [self] in
                let after = Self.sample(smoke, sessions)
                cpu(over: rest, before: before, after: after)
                guard let probe = smoke.quitProbe else { return done() }
                if let problem = Self.problem(atEnd: Set(marks.keys)) { return fail(problem) }
                probe.finish(ending: smoke.plan.quitEnding)
            }
        }
    }

    private func wake(after seconds: Double, _ body: @escaping @MainActor () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { MainActor.assumeIsolated(body) }
    }

    struct Sample {
        var app: SmokeRun.Usage?
        var helpers: [SessionID: SmokeRun.Usage?]
    }

    static func sample(_ smoke: SmokeRun, _ sessions: [SessionID]) -> Sample {
        Sample(
            app: SmokeRun.usage(getpid()),
            helpers: Dictionary(uniqueKeysWithValues: sessions.map { id in (id, smoke.helperPID(id).flatMap(SmokeRun.usage)) }))
    }

    private func report(_ label: String, usage: Sample) {
        let helpers = usage.helpers.values.compactMap { $0?.footprint }
        let total = (usage.app?.footprint ?? 0) + helpers.reduce(0, +)
        smoke.note("footprint \(label): pli \(SmokeRun.megabytes(usage.app?.footprint)) (peak so far \(SmokeRun.megabytes(usage.app?.peakFootprint))), \(helpers.count) helpers \(SmokeRun.megabytes(helpers.reduce(0, +))), summed \(SmokeRun.megabytes(total))")
    }

    private func cpu(over rest: Duration, before: Sample, after: Sample) {
        smoke.note("\(rest) after that: CPU pli \(SmokeRun.cpu(before.app, after.app))")
        for (index, id) in sessions.enumerated() {
            smoke.note("helper \(index + 1): CPU \(SmokeRun.cpu(before.helpers[id] ?? nil, after.helpers[id] ?? nil))")
        }
        smoke.note("the display link runs: \(driver?.isRunning == true), a refresh is due: \(driver?.wantsRefresh == true)")
    }

    /// What a launch that ends with the splash must have reached: the main window key. Full screen follows the key
    /// by a moment, so it is held to account at the end of the run.
    static func problem(afterSplash events: Set<Event>) -> String? {
        events.contains(.key) ? nil : "the main window was not key when the splash ended"
    }

    static func problem(atEnd events: Set<Event>) -> String? {
        if let problem = problem(afterSplash: events) { return problem }
        return events.contains(.fullScreen) || events.contains(.windowed) ? nil : "the main window never entered full screen"
    }

    private func done() {
        guard !finished else { return }
        if let problem = Self.problem(atEnd: Set(marks.keys)) { return fail(problem) }
        finished = true
        for id in sessions { manager.close(id) }
        smoke.finish(0, nil)
    }

    private static func name(_ event: Event) -> String {
        switch event {
        case .splashShown: "the splash showed"
        case .handoff: "the main window was ordered front"
        case .key: "the main window became key"
        case .fullScreen: "the main window entered full screen, and the interface takes keys"
        case .windowed: "the system kept the main window out of full screen, and the interface takes keys"
        case .splashGone: "the splash ended"
        }
    }

    static func milliseconds(_ seconds: TimeInterval) -> String {
        String(format: "%.0f ms", seconds * 1000)
    }
}
