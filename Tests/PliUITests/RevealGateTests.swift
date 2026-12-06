@testable import PliUI
import Testing

@Suite struct RevealGateTests {
    private let start = ContinuousClock.now

    @Test func aLeafThatHearsNothingHoldsUntilTheCap() {
        let gate = RevealGate(resized: start)
        #expect(gate.deadline == start + .milliseconds(50))
        #expect(!gate.isDue(at: start + .milliseconds(9)))
        #expect(!gate.isDue(at: start + .milliseconds(49)))
        #expect(gate.isDue(at: start + .milliseconds(50)))
    }

    @Test func theQuietWindowStartsAtTheFirstOutputAfterTheResize() {
        var gate = RevealGate(resized: start)
        gate.output(at: start + .milliseconds(6))
        #expect(gate.deadline == start + .milliseconds(10))
        #expect(!gate.isDue(at: start + .milliseconds(9)))
        #expect(gate.isDue(at: start + .milliseconds(10)))
    }

    @Test func outputPushesTheRevealBackUntilItGoesQuiet() {
        var gate = RevealGate(resized: start)
        gate.output(at: start + .milliseconds(3))
        #expect(!gate.isDue(at: start + .milliseconds(5)))
        #expect(gate.deadline == start + .milliseconds(7))
        gate.output(at: start + .milliseconds(1))
        #expect(gate.deadline == start + .milliseconds(7))
    }

    @Test func streamingOutputRevealsAtTheCap() {
        var gate = RevealGate(resized: start)
        for step in stride(from: 2, through: 60, by: 2) {
            gate.output(at: start + .milliseconds(step))
        }
        #expect(gate.deadline == start + .milliseconds(50))
        #expect(gate.isDue(at: start + .milliseconds(50)))
    }

    @Test func aHoldThatStartsAndEndsAfterTheResizeRevealsAtItsEnd() {
        var gate = RevealGate(resized: start)
        gate.output(at: start + .milliseconds(5))
        let started = gate.hold(true)
        #expect(!started)
        #expect(gate.deadline == start + .milliseconds(50))
        #expect(!gate.isDue(at: start + .milliseconds(20)))
        let ended = gate.hold(false)
        #expect(ended)
    }

    @Test func theEndOfAHoldFromBeforeTheResizeRevealsNothing() {
        var gate = RevealGate(resized: start)
        let ended = gate.hold(false)
        #expect(!ended)
        #expect(gate.deadline == start + .milliseconds(50))
    }

    @Test func anOpenHoldStillRevealsAtTheCap() {
        var gate = RevealGate(resized: start)
        _ = gate.hold(true)
        #expect(gate.isDue(at: start + .milliseconds(50)))
    }
}
