import AppKit
import PliDesign
import PliProtocol
import PliState
@testable import PliUI
import Testing

/// A clock the test turns by hand, standing in for the one-shot wake the tracker asks for.
@MainActor final class ManualClock {
    private struct Wake {
        let id = UUID()
        let at: TimeInterval
        let body: @MainActor () -> Void
    }

    private(set) var now: TimeInterval = 0
    private var wakes: [Wake] = []

    /// How many wakes are waiting. Nothing may wait while no lift does.
    var pending: Int { wakes.count }

    var timer: LiftTracker.Timer {
        { [self] interval, body in
            let wake = Wake(at: now + interval, body: body)
            wakes.append(wake)
            return { [weak self] in self?.wakes.removeAll { $0.id == wake.id } }
        }
    }

    /// How long from now the soonest wake waits, or nil when none does.
    var nextDelay: TimeInterval? { wakes.map(\.at).min().map { $0 - now } }

    /// Runs the one wake that falls due soonest and no other, as one turn of the main queue does.
    func fireNext() {
        guard let next = wakes.min(by: { $0.at < $1.at }) else { return }
        wakes.removeAll { $0.id == next.id }
        now = max(now, next.at)
        next.body()
    }

    func advance(by interval: TimeInterval) {
        let target = now + interval
        while let next = wakes.filter({ $0.at <= target }).min(by: { $0.at < $1.at }) {
            wakes.removeAll { $0.id == next.id }
            now = next.at
            next.body()
        }
        now = target
    }
}

@MainActor @Suite struct LiftTrackerTests {
    final class Changes {
        var all: [(lifted: Set<SessionID>, previous: Set<SessionID>)] = []
    }

    private func tracker() -> (LiftTracker, Changes, ManualClock) {
        let clock = ManualClock()
        let tracker = LiftTracker(timer: clock.timer)
        let changes = Changes()
        tracker.onChange = { changes.all.append(($0, $1)) }
        return (tracker, changes, clock)
    }

    @Test func theKeyboardLiftsAtOnce() {
        let (lifts, changes, clock) = tracker()
        let folder: Set = [SessionID(), SessionID()]
        lifts.lift(folder, from: .keyboard)
        #expect(lifts.lifted == folder)
        #expect(!lifts.isWaiting)
        #expect(clock.pending == 0, "keyboard focus waits for nothing")
        #expect(changes.all.count == 1 && changes.all[0].previous.isEmpty)
    }

    @Test func aPointerWaitsOutTheDwellBeforeTheFirstLift() {
        let (lifts, changes, clock) = tracker()
        let folder: Set = [SessionID()]
        lifts.lift(folder, from: .pointer)
        #expect(lifts.lifted.isEmpty)
        #expect(lifts.isWaiting)
        #expect(clock.pending == 1, "one one-shot wake counts the dwell")
        clock.advance(by: Motion.liftDwell - 0.001)
        #expect(lifts.lifted.isEmpty, "a hair short of the dwell lifts nothing")
        clock.advance(by: 0.001)
        #expect(lifts.lifted == folder)
        #expect(!lifts.isWaiting)
        #expect(clock.pending == 0, "nothing waits once the lift lands")
        #expect(changes.all.count == 1)
    }

    @Test func theDwellIsPliDesignsHundredMilliseconds() {
        #expect(Motion.liftDwell == 0.1)
    }

    @Test func oneFolderLiftedHandsOverToTheNextAtOnce() {
        let (lifts, changes, clock) = tracker()
        let first: Set = [SessionID()], second: Set = [SessionID(), SessionID()]
        lifts.lift(first, from: .keyboard)
        lifts.lift(second, from: .pointer)
        #expect(lifts.lifted == second)
        #expect(!lifts.isWaiting)
        #expect(clock.pending == 0, "a switch between folders has no dwell")
        #expect(changes.all.last?.previous == first)
    }

    @Test func leavingBeforeTheDwellLiftsNothing() {
        let (lifts, changes, clock) = tracker()
        lifts.lift([SessionID()], from: .pointer)
        lifts.settle()
        #expect(!lifts.isWaiting)
        #expect(clock.pending == 0, "leaving cancels the wake")
        clock.advance(by: Motion.liftDwell * 3)
        #expect(lifts.lifted.isEmpty)
        #expect(changes.all.isEmpty, "a pointer passing a row lifts nothing")
    }

    @Test func aSecondRowInsideTheDwellRestartsIt() {
        let (lifts, _, clock) = tracker()
        let first: Set = [SessionID()], second: Set = [SessionID()]
        lifts.lift(first, from: .pointer)
        clock.advance(by: Motion.liftDwell * 0.6)
        lifts.lift(second, from: .pointer)
        #expect(clock.pending == 1, "the first wake is gone")
        clock.advance(by: Motion.liftDwell * 0.6)
        #expect(lifts.lifted.isEmpty, "the dwell counts from the second row")
        clock.advance(by: Motion.liftDwell * 0.4)
        #expect(lifts.lifted == second)
    }

    @Test func askingAgainForTheFramesAlreadyWaitingKeepsTheDwell() {
        let (lifts, changes, clock) = tracker()
        let folder: Set = [SessionID(), SessionID()]
        lifts.lift(folder, from: .pointer)
        clock.advance(by: Motion.liftDwell * 0.6)
        // A sidebar reload asks again for what the pointer already waits on.
        lifts.lift(folder, from: .pointer)
        #expect(clock.pending == 1, "the same wake still stands")
        clock.advance(by: Motion.liftDwell * 0.5)
        #expect(lifts.lifted == folder, "the dwell counts from the first arrival")
        #expect(changes.all.count == 1)
        #expect(clock.pending == 0)
    }

    @Test func theKeyboardOverridesADwellInProgress() {
        let (lifts, _, clock) = tracker()
        let pointer: Set = [SessionID()], keyboard: Set = [SessionID()]
        lifts.lift(pointer, from: .pointer)
        lifts.lift(keyboard, from: .keyboard)
        #expect(lifts.lifted == keyboard)
        #expect(clock.pending == 0)
        clock.advance(by: Motion.liftDwell * 2)
        #expect(lifts.lifted == keyboard, "the cancelled dwell never lifts the pointer's folder")
    }

    @Test func settlingAndAnEmptySetBothSettle() {
        let (lifts, changes, _) = tracker()
        let folder: Set = [SessionID()]
        lifts.lift(folder, from: .keyboard)
        lifts.lift([], from: .pointer)
        #expect(lifts.lifted.isEmpty)
        lifts.lift(folder, from: .keyboard)
        lifts.settle()
        #expect(lifts.lifted.isEmpty)
        lifts.settle()
        lifts.lift([], from: .keyboard)
        #expect(changes.all.count == 4, "settling what is settled changes nothing")
    }

    @Test func liftingWhatIsLiftedChangesNothing() {
        let (lifts, changes, clock) = tracker()
        let folder: Set = [SessionID()]
        lifts.lift(folder, from: .keyboard)
        lifts.lift(folder, from: .pointer)
        lifts.lift(folder, from: .keyboard)
        #expect(changes.all.count == 1)
        #expect(!lifts.isWaiting)
        #expect(clock.pending == 0)
    }

    @Test func theDefaultTimerFiresOnceAfterTheDwellAndLeavesNothingBehind() async {
        let lifts = LiftTracker()
        let folder: Set = [SessionID()]
        let start = ContinuousClock.now
        lifts.lift(folder, from: .pointer)
        #expect(lifts.isWaiting)
        #expect(await eventually { lifts.lifted == folder })
        #expect(ContinuousClock.now - start >= .milliseconds(Int(Motion.liftDwell * 1000)))
        #expect(!lifts.isWaiting)
    }
}
