import Dispatch
import Foundation
import OSLog
import PliTerminal

/// The helper's rule for history (SPEC 16.3), applied to a mirror: compress once output has been quiet for a delay.
///
/// Output moves a deadline and nothing else, so a flood costs one store per chunk. One wake is in flight at most, and
/// one that comes early waits again for what is left. After the delay each wake runs one bounded step and asks for
/// the next as a wake of its own, so a mirror with a lot of history never holds the main thread for a refresh.
/// Output between steps sends it back to waiting. Once the history is compressed nothing is scheduled.
@MainActor
final class HistoryCompactor {
    typealias Clock = @MainActor () -> TimeInterval

    static let delay: TimeInterval = 2

    /// Read when a wake runs and never kept, so a dropped terminal is not held for a wake.
    var terminal: @MainActor () -> Terminal? = { nil }

    private let delay: TimeInterval
    private let timer: LiftTracker.Timer
    private let clock: Clock
    private let log = Logger(subsystem: "com.chasegobble.pli", category: "history")
    private var lastActivity: TimeInterval = 0
    private var cancelWake: (@MainActor () -> Void)?
    /// The terminal's activity token as it stood once its history was compressed.
    private var compressedActivity: UInt64?
    private var stepping = false

    init(
        delay: TimeInterval = HistoryCompactor.delay, timer: @escaping LiftTracker.Timer = LiftTracker.dispatchTimer,
        clock: @escaping Clock = { Double(DispatchTime.now().uptimeNanoseconds) / 1_000_000_000 }
    ) {
        self.delay = delay
        self.timer = timer
        self.clock = clock
    }

    var isPending: Bool { cancelWake != nil }

    func noteActivity() {
        lastActivity = clock()
        if cancelWake == nil { arm(after: delay) }
    }

    /// A new terminal has its own token and history, so the old token says nothing about it.
    func terminalReplaced() {
        compressedActivity = nil
        stepping = false
        noteActivity()
    }

    func stop() {
        cancelWake?()
        cancelWake = nil
        stepping = false
    }

    private func arm(after interval: TimeInterval) {
        cancelWake = timer(max(0, interval)) { [weak self] in self?.wake() }
    }

    private func wake() {
        cancelWake = nil
        guard let terminal = terminal() else { return stop() }
        let remaining = lastActivity + delay - clock()
        if remaining > 0 {
            stepping = false
            return arm(after: remaining)
        }
        if !stepping {
            guard terminal.compressionActivity != compressedActivity else { return }
            stepping = true
        }
        let result: CompressionResult
        do {
            result = try terminal.compressScrollback(.incremental)
        } catch {
            log.error("history compression failed: \(String(describing: error), privacy: .public)")
            result = .complete
        }
        if result == .pending { return arm(after: 0) }
        stepping = false
        compressedActivity = terminal.compressionActivity
    }
}
