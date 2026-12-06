import CoreGraphics
import Testing
import PliLayout

@Suite(.serialized) struct TimingTests {
    /// The 2 microsecond budget is for optimized code, so run this suite with -c release and
    /// -Xswiftc -enable-testing. A debug build only has to stay far from a regression.
    static let budget: Duration = {
        #if DEBUG
        .microseconds(20)
        #else
        .microseconds(2)
        #endif
    }()

    static func bestAverage(of input: LayoutInput, batches: Int = 20, calls: Int = 10_000) -> (Duration, Int) {
        let clock = ContinuousClock()
        var best = Duration.seconds(1)
        var checksum = 0
        for _ in 0..<batches {
            let start = clock.now
            for _ in 0..<calls {
                let out = layout(input)
                checksum &+= out.cap &+ out.leaves.count
            }
            best = min(best, (clock.now - start) / calls)
        }
        return (best, checksum)
    }

    @Test(arguments: SplitRounding.allCases)
    func fourLeavesLayOutWithinTheBudget(rounding: SplitRounding) {
        let (average, checksum) = Self.bestAverage(of: Display.laptop.input(leaves: 4, rounding: rounding))
        #expect(checksum == 20 * 10_000 * 14)
        #expect(average < Self.budget, "\(average) a layout")
    }

    @Test(arguments: SplitRounding.allCases)
    func tenFramesLayOutWithinTheBudget(rounding: SplitRounding) {
        let (average, checksum) = Self.bestAverage(of: Display.laptop.input(leaves: 10, rounding: rounding))
        #expect(checksum == 20 * 10_000 * 20)
        #expect(average < Self.budget, "\(average) a layout")
    }

    @Test func fourLeavesOnTheOdysseyLayOutWithinTheBudget() {
        let (average, _) = Self.bestAverage(of: Display.odyssey.input(leaves: 4, rounding: .cell))
        #expect(average < Self.budget, "\(average) a layout")
    }

    @Test(arguments: SplitRounding.allCases)
    func tenFramesLayOutWithinTheBudgetWithTheSidebarHidden(rounding: SplitRounding) {
        let (average, checksum) = Self.bestAverage(of: HiddenSidebarTests.hidden(.laptop, leaves: 10, rounding: rounding))
        #expect(checksum == 20 * 10_000 * 20)
        #expect(average < Self.budget, "\(average) a layout")
    }
}
