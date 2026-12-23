import AppKit
import PliDesign
@testable import PliUI
import Testing

@MainActor
struct SidebarDrawerTests {
    struct Move: Equatable {
        let rise: CGFloat
        let spring: Spring?
    }

    final class Record {
        var moves: [Move] = []
        var opens = 0
    }

    let clock: ManualClock
    let record: Record
    let pull: SidebarDrawerPull
    var moves: [Move] { record.moves }
    var opens: Int { record.opens }

    init() {
        let clock = ManualClock()
        let record = Record()
        let pull = SidebarDrawerPull(timer: clock.timer)
        self.clock = clock
        self.record = record
        self.pull = pull
        pull.height = 280
        pull.moved = { rise, spring in record.moves.append(Move(rise: rise, spring: spring)) }
        pull.willOpen = { record.opens += 1 }
    }

    private func open(_ pull: SidebarDrawerPull) {
        _ = pull.fromList(100, phase: .began, listAtEnd: true)
        _ = pull.fromList(0, phase: .ended, listAtEnd: true)
    }

    @Test func aListThatCanStillScrollKeepsItsScroll() {
        #expect(!pull.fromList(10, phase: .changed, listAtEnd: false))
        #expect(pull.rise == 0)
    }

    @Test func fingersPastTheEndRaiseItPointForPoint() {
        #expect(pull.fromList(30, phase: .began, listAtEnd: true))
        #expect(pull.fromList(20, phase: .changed, listAtEnd: true))
        #expect(pull.rise == 50 && moves.last! == Move(rise: 50, spring: nil) && opens == 1)
    }

    @Test func momentumNeverRaisesIt() {
        #expect(!pull.fromList(40, phase: .momentum, listAtEnd: true))
        #expect(pull.rise == 0 && opens == 0)
    }

    @Test func lettingGoPastAThirdOpensIt() {
        _ = pull.fromList(100, phase: .began, listAtEnd: true)
        _ = pull.fromList(0, phase: .ended, listAtEnd: true)
        #expect(pull.isOpen && pull.rise == 280 && moves.last! == Move(rise: 280, spring: Motion.relayout))
    }

    @Test func lettingGoShortOfAThirdSinksIt() {
        _ = pull.fromList(80, phase: .began, listAtEnd: true)
        _ = pull.fromList(0, phase: .ended, listAtEnd: true)
        #expect(!pull.isOpen && pull.rise == 0 && moves.last! == Move(rise: 0, spring: Motion.exit))
    }

    private func release(_ pull: SidebarDrawerPull, risenBy distance: CGFloat) {
        _ = pull.fromList(distance, phase: .began, listAtEnd: true)
        _ = pull.fromList(0, phase: .ended, listAtEnd: true)
    }

    private func release(_ pull: SidebarDrawerPull, loweredBy distance: CGFloat) {
        _ = pull.fromDrawer(-distance, phase: .began, rowsAtTop: true)
        _ = pull.fromDrawer(0, phase: .ended, rowsAtTop: true)
    }

    @Test func aTallDrawerOpensPast96Points() {
        pull.height = 700
        release(pull, risenBy: 95)
        #expect(!pull.isOpen && pull.rise == 0)
        release(pull, risenBy: 97)
        #expect(pull.isOpen && pull.rise == 700)
    }

    @Test func aTallDrawerClosesPast96PointsBelowOpen() {
        pull.height = 700
        release(pull, risenBy: 97)
        release(pull, loweredBy: 95)
        #expect(pull.isOpen && pull.rise == 700, "short of the reach it springs back")
        release(pull, loweredBy: 97)
        #expect(!pull.isOpen && pull.rise == 0)
    }

    @Test func todaysDrawerKeepsAThirdOfItsHeight() {
        release(pull, risenBy: 93)
        #expect(!pull.isOpen)
        release(pull, risenBy: 94)
        #expect(pull.isOpen)
        release(pull, loweredBy: 93)
        #expect(pull.isOpen && pull.rise == 280)
        release(pull, loweredBy: 94)
        #expect(!pull.isOpen)
    }

    @Test func pastFullHeightItStretches() {
        _ = pull.fromList(320, phase: .began, listAtEnd: true)
        #expect(pull.rise == 290)
    }

    @Test func scrollingBackLowersItAndNeverBelowClosed() {
        _ = pull.fromList(60, phase: .began, listAtEnd: true)
        _ = pull.fromList(-100, phase: .changed, listAtEnd: true)
        #expect(pull.rise == 0)
    }

    @Test func onceClosedByTheFingersTheListScrollsBackAgain() {
        _ = pull.fromList(60, phase: .began, listAtEnd: true)
        _ = pull.fromList(-100, phase: .changed, listAtEnd: true)
        #expect(!pull.fromList(-10, phase: .changed, listAtEnd: true))
    }

    @Test func aWheelSettlesAQuarterSecondAfterItsLastNotch() {
        let clock = ManualClock()
        let pull = SidebarDrawerPull(timer: clock.timer)
        pull.height = 280
        _ = pull.fromList(120, phase: .wheel, listAtEnd: true)
        clock.advance(by: 0.24)
        #expect(!pull.isOpen && pull.rise == 120)
        clock.advance(by: 0.02)
        #expect(pull.isOpen)
    }

    @Test func aWheelBurstThatOnlyReachesTheEndLeavesItShut() {
        let clock = ManualClock()
        let pull = SidebarDrawerPull(timer: clock.timer)
        pull.height = 280
        #expect(!pull.fromList(30, phase: .wheel, listAtEnd: false))
        clock.advance(by: 0.1)
        #expect(!pull.fromList(30, phase: .wheel, listAtEnd: true), "the burst began short of the end")
        clock.advance(by: 0.2)
        #expect(!pull.fromList(30, phase: .wheel, listAtEnd: true), "still the same burst")
        clock.advance(by: 0.3)
        #expect(pull.fromList(30, phase: .wheel, listAtEnd: true), "a fresh burst at the end pulls")
    }

    @Test func aWheelBurstThatOnlyReachesTheTopOfTheRowsLeavesItOpen() {
        let clock = ManualClock()
        let pull = SidebarDrawerPull(timer: clock.timer)
        pull.height = 280
        _ = pull.fromList(100, phase: .began, listAtEnd: true)
        _ = pull.fromList(0, phase: .ended, listAtEnd: true)
        #expect(!pull.fromDrawer(-30, phase: .wheel, rowsAtTop: false))
        clock.advance(by: 0.1)
        #expect(!pull.fromDrawer(-30, phase: .wheel, rowsAtTop: true))
        clock.advance(by: 0.3)
        #expect(pull.fromDrawer(-30, phase: .wheel, rowsAtTop: true))
    }

    @Test func openRowsScrollUntilTheirTopThenLowerIt() {
        open(pull)
        #expect(!pull.fromDrawer(-20, phase: .changed, rowsAtTop: false))
        #expect(pull.fromDrawer(-30, phase: .began, rowsAtTop: true) && pull.rise == 250)
        _ = pull.fromDrawer(0, phase: .ended, rowsAtTop: true)
        #expect(pull.isOpen && pull.rise == 280)
        _ = pull.fromDrawer(-130, phase: .began, rowsAtTop: true)
        _ = pull.fromDrawer(0, phase: .ended, rowsAtTop: true)
        #expect(!pull.isOpen && pull.rise == 0)
    }

    @Test func anOpenDrawerFollowsANewHeight() {
        open(pull)
        pull.height = 200
        #expect(pull.isOpen && pull.rise == 200 && moves.last! == Move(rise: 200, spring: Motion.relayout))
    }

    @Test func closeSinksIt() {
        open(pull)
        pull.close()
        #expect(!pull.isOpen && moves.last! == Move(rise: 0, spring: Motion.exit))
    }
}
