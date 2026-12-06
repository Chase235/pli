import Foundation
import PliDesign
import PliProtocol

/// Where a lift comes from. A pointer waits out the dwell before the first lift, and the keyboard lifts at once
/// (SPEC 12.2).
public enum LiftSource: Sendable, Hashable {
    case pointer
    case keyboard
}

/// Lifts a set of frames on the canvas, as hovering or focusing a folder row asks (SPEC 11.2): their fill goes to
/// `surfaceLifted`, their edge to `hairlineActive`, an inactive frame's content up to the lifted fade, and they rise
/// at the lifted depth. A lift never changes the layout, resizes a terminal or takes focus. The canvas implements
/// it, and the sidebar calls it.
@MainActor
public protocol LiftCoordinator: AnyObject {
    /// The sessions whose frames show lifted now. A session off canvas may be among them and shows nothing.
    var liftedSessions: Set<SessionID> { get }
    /// Lifts these sessions' frames and settles any others. From the pointer, the first lift waits out the dwell and a
    /// move to another folder once one is lifted switches at once. From the keyboard, it lifts at once. An empty set
    /// settles.
    func lift(_ sessions: Set<SessionID>, from source: LiftSource)
    /// Settles every lifted frame and drops a lift still waiting out its dwell, as leaving a row or the window
    /// resigning key does.
    func settle()
}

/// SPEC 12.2's timing for lifts. The dwell is a one-shot wake that exists only between a pointer's arrival and the
/// lift or its departure, so nothing runs while no lift waits.
@MainActor
final class LiftTracker {
    /// Asks for one wake after an interval and returns the call that cancels it. A test turns a clock by hand
    /// through this.
    typealias Timer = @MainActor (_ interval: TimeInterval, _ body: @escaping @MainActor () -> Void) -> @MainActor () -> Void

    /// The wake on the main queue, which is the one the app uses.
    static let dispatchTimer: Timer = { interval, body in
        let wake = DispatchWorkItem { MainActor.assumeIsolated(body) }
        DispatchQueue.main.asyncAfter(deadline: .now() + interval, execute: wake)
        return { wake.cancel() }
    }

    private(set) var lifted: Set<SessionID> = []
    /// Called after each change with the sessions now lifted and the ones lifted before.
    var onChange: ((_ lifted: Set<SessionID>, _ previous: Set<SessionID>) -> Void)?
    private var cancelWake: (@MainActor () -> Void)?
    /// The frames the wake in flight will lift.
    private var waitingFor: Set<SessionID> = []
    private let dwell: TimeInterval
    private let timer: Timer

    init(dwell: TimeInterval = Motion.liftDwell, timer: @escaping Timer = LiftTracker.dispatchTimer) {
        self.dwell = dwell
        self.timer = timer
    }

    /// Whether a pointer's lift is waiting out its dwell.
    var isWaiting: Bool { cancelWake != nil }

    func lift(_ sessions: Set<SessionID>, from source: LiftSource) {
        // Asking again for what the pointer already waits on, as a sidebar reload does, leaves the dwell running.
        if source == .pointer, isWaiting, sessions == waitingFor { return }
        dropWake()
        guard !sessions.isEmpty else { return apply([]) }
        guard sessions != lifted else { return }
        // Once a folder is lifted, the pointer has shown its intent and the next folder switches at once.
        guard source == .pointer, lifted.isEmpty else { return apply(sessions) }
        waitingFor = sessions
        cancelWake = timer(dwell) { [weak self] in
            guard let self else { return }
            self.cancelWake = nil
            self.waitingFor = []
            self.apply(sessions)
        }
    }

    func settle() {
        dropWake()
        apply([])
    }

    private func dropWake() {
        cancelWake?()
        cancelWake = nil
        waitingFor = []
    }

    private func apply(_ sessions: Set<SessionID>) {
        guard sessions != lifted else { return }
        let previous = lifted
        lifted = sessions
        onChange?(sessions, previous)
    }
}
