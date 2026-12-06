import Foundation
import PliProtocol
@testable import PliUI
import Testing

private let a = SessionID(), b = SessionID(), c = SessionID(), d = SessionID(), e = SessionID()

@Suite struct CanvasModelTests {
    @Test func aFirstLeafTakesTheWholeCanvas() {
        var model = CanvasModel()
        let change = model.insert(a, cap: 3)
        #expect(model.onCanvas == [a])
        #expect(model.active == a)
        #expect(change == CanvasChange(entered: [a], left: []))
    }

    @Test func aNewLeafTakesTheActiveSlotBelowTheCap() {
        var model = CanvasModel(onCanvas: [a])
        model.insert(b, cap: 3)
        #expect(model.onCanvas == [b, a])
        model.insert(c, cap: 3)
        #expect(model.onCanvas == [c, a, b])
    }

    @Test func aNewLeafAtTheCapPushesTheSmallestOffAndTheRestHold() {
        var model = CanvasModel(onCanvas: [a, b, c], offCanvas: [e])
        let change = model.insert(d, cap: 3)
        #expect(model.onCanvas == [d, b, a])
        #expect(model.offCanvas == [c, e])
        #expect(change == CanvasChange(entered: [d], left: [c]))
    }

    @Test func choosingAnOnCanvasLeafSwapsItWithTheActiveSlot() {
        var model = CanvasModel(onCanvas: [a, b, c])
        let change = model.activate(c, cap: 3)
        #expect(model.onCanvas == [c, b, a])
        #expect(change.isEmpty)
        model.activate(b, cap: 3)
        #expect(model.onCanvas == [b, c, a])
    }

    @Test func choosingTheActiveLeafChangesNothing() {
        var model = CanvasModel(onCanvas: [a, b])
        #expect(model.activate(a, cap: 3).isEmpty)
        #expect(model.onCanvas == [a, b])
    }

    @Test func promotingAtTheCapChangesThreeLeavesAndTheRestHold() {
        var model = CanvasModel(onCanvas: [a, b, c], offCanvas: [d, e])
        let change = model.activate(e, cap: 3)
        #expect(model.onCanvas == [e, b, a])
        #expect(model.offCanvas == [c, d])
        #expect(change == CanvasChange(entered: [e], left: [c]))
    }

    @Test func promotingBelowTheCapSendsNothingOff() {
        var model = CanvasModel(onCanvas: [a, b], offCanvas: [d])
        let change = model.activate(d, cap: 3)
        #expect(model.onCanvas == [d, b, a])
        #expect(model.offCanvas.isEmpty)
        #expect(change == CanvasChange(entered: [d], left: []))
    }

    @Test func promotingIntoAOneLeafCanvasSwapsTheOnlyLeafOff() {
        var model = CanvasModel(onCanvas: [a], offCanvas: [b])
        let change = model.activate(b, cap: 1)
        #expect(model.onCanvas == [b])
        #expect(model.offCanvas == [a])
        #expect(change == CanvasChange(entered: [b], left: [a]))
    }

    @Test func leafNumbersRunInSpiralOrderThenByRecency() {
        let model = CanvasModel(onCanvas: [a, b, c], offCanvas: [d, e])
        #expect(model.leaves == [a, b, c, d, e])
        #expect(model.session(number: 1) == a)
        #expect(model.session(number: 4) == d)
        #expect(model.session(number: 6) == nil)
        #expect(model.session(number: 0) == nil)
        #expect(model.number(of: e) == 5)
        #expect(model.number(of: SessionID()) == nil)
    }

    @Test func closingTheActiveLeafMovesTheSmallestIntoItsSlot() {
        var model = CanvasModel(onCanvas: [a, b, c], offCanvas: [d])
        let change = model.remove(a)
        #expect(model.onCanvas == [c, b])
        #expect(model.offCanvas == [d])
        #expect(change.isEmpty)
    }

    @Test func closingTheSmallestLeafMovesNothing() {
        var model = CanvasModel(onCanvas: [a, b, c])
        model.remove(c)
        #expect(model.onCanvas == [a, b])
    }

    @Test func closingAMiddleLeafMovesOnlyTheSmallest() {
        var model = CanvasModel(onCanvas: [a, b, c])
        model.remove(b)
        #expect(model.onCanvas == [a, c])
    }

    @Test func closingAnOffCanvasLeafLeavesTheCanvasAlone() {
        var model = CanvasModel(onCanvas: [a], offCanvas: [d, e])
        #expect(model.remove(d).isEmpty)
        #expect(model.onCanvas == [a])
        #expect(model.offCanvas == [e])
    }

    @Test func aLowerCapSendsTheSmallestLeavesOff() {
        var model = CanvasModel(onCanvas: [a, b, c], offCanvas: [d])
        let change = model.fit(cap: 1)
        #expect(model.onCanvas == [a])
        #expect(model.offCanvas == [b, c, d])
        #expect(change == CanvasChange(entered: [], left: [b, c]))
    }

    @Test func aCapUnderOneStillKeepsTheActiveLeaf() {
        var model = CanvasModel(onCanvas: [a, b])
        model.fit(cap: 0)
        #expect(model.onCanvas == [a])
        model.insert(c, cap: -4)
        #expect(model.onCanvas == [c])
        #expect(model.offCanvas == [a, b])
    }

    @Test func parkingSendsALeafOffAndClosesItsSlot() {
        var model = CanvasModel(onCanvas: [a, b, c], offCanvas: [d])
        let change = model.park(a)
        #expect(model.onCanvas == [c, b])
        #expect(model.offCanvas == [a, d])
        #expect(change == CanvasChange(entered: [], left: [a]))
        #expect(model.park(d).isEmpty)
        #expect(model.offCanvas == [d, a])
    }

    @Test func unknownAndRepeatedSessionsAreHandledWithoutDuplicates() {
        var model = CanvasModel(onCanvas: [a, a, b], offCanvas: [b, c, c])
        #expect(model.onCanvas == [a, b])
        #expect(model.offCanvas == [c])
        #expect(model.activate(SessionID(), cap: 3).isEmpty)
        #expect(model.remove(SessionID()).isEmpty)
        model.insert(b, cap: 3)
        #expect(model.onCanvas == [b, a])
        #expect(model.offCanvas == [c])
    }

    @Test func randomCommandsKeepEverySessionOnceAndTheCap() {
        var generator = SplitMix(seed: 0x5EED)
        var model = CanvasModel()
        var known: [SessionID] = []
        for _ in 0..<4000 {
            let cap = Int.random(in: 1...4, using: &generator)
            let pick = known.isEmpty ? nil : known[Int.random(in: 0..<known.count, using: &generator)]
            let before = model
            switch Int.random(in: 0..<6, using: &generator) {
            case 0:
                let id = SessionID()
                known.append(id)
                model.insert(id, cap: cap)
            case 1:
                guard let pick else { continue }
                model.activate(pick, cap: cap)
                if before.onCanvas.count <= cap, let slot = before.onCanvas.firstIndex(of: pick) {
                    #expect(model.onCanvas.count == before.onCanvas.count)
                    for index in before.onCanvas.indices where index != 0 && index != slot {
                        #expect(model.onCanvas[index] == before.onCanvas[index])
                    }
                }
            case 2:
                guard let pick else { continue }
                model.remove(pick)
                known.removeAll { $0 == pick }
            case 3:
                model.fit(cap: cap)
            case 4:
                guard let pick else { continue }
                model.park(pick)
            default:
                guard let number = (1...9).randomElement(using: &generator) else { continue }
                if let id = model.session(number: number) { model.activate(id, cap: cap) }
            }
            let all = model.onCanvas + model.offCanvas
            #expect(Set(all).count == all.count)
            #expect(Set(all) == Set(known))
            #expect(model.onCanvas.count <= max(cap, 1) || model.onCanvas.count <= before.onCanvas.count)
        }
    }

    /// With ten frames the slots past the text frames are miniatures, and choosing one trades it with slot 0 and
    /// leaves every other slot where it was, so only the frame that falls past the text slots changes kind.
    @Test func choosingAMiniatureTradesItWithTheActiveSlotAndEveryOtherSlotHolds() {
        let ids = (0..<10).map { _ in SessionID() }
        var model = CanvasModel(onCanvas: ids)
        let change = model.activate(ids[7], cap: 10)
        var expected = ids
        expected.swapAt(0, 7)
        #expect(model.onCanvas == expected)
        #expect(change.isEmpty, "nothing enters or leaves the canvas")
        #expect(model.number(of: ids[7]) == 1 && model.number(of: ids[0]) == 8)
        #expect(model.session(number: 10) == ids[9])
    }

    @Test func aNewFrameAtTenPushesTheLastRowOffCanvasAndTheActiveFrameTakesItsSlot() {
        let ids = (0..<10).map { _ in SessionID() }
        let fresh = SessionID()
        var model = CanvasModel(onCanvas: ids)
        let change = model.insert(fresh, cap: 10)
        var expected = ids
        expected.removeLast()
        expected.append(fresh)
        expected.swapAt(0, 9)
        #expect(model.onCanvas == expected)
        #expect(model.offCanvas == [ids[9]])
        #expect(change == CanvasChange(entered: [fresh], left: [ids[9]]))
    }

    @Test func aCapOfTenHoldsTenAndFitTrimsAnyMore() {
        let ids = (0..<12).map { _ in SessionID() }
        var model = CanvasModel(onCanvas: ids)
        let change = model.fit(cap: 10)
        #expect(model.onCanvas == Array(ids.prefix(10)))
        #expect(Set(change.left) == Set(ids.suffix(2)))
        #expect(model.offCanvas.count == 2)
    }
}

/// The cap limits what shows and never changes what the owner asked to see (SPEC 6.3). A frame sent off because the
/// cap fell is bumped and comes back when the cap rises. A frame the owner sent off is parked and stays off.
@Suite struct CanvasRefillModelTests {
    @Test func shrinkingThenGrowingBringsTheBumpedFramesBackInTheirOrder() {
        var model = CanvasModel(onCanvas: [a, b, c, d, e])
        let down = model.fit(cap: 2)
        #expect(model.onCanvas == [a, b])
        #expect(model.offCanvas == [c, d, e])
        #expect(down == CanvasChange(entered: [], left: [c, d, e]))
        let up = model.fit(cap: 10)
        #expect(model.onCanvas == [a, b, c, d, e])
        #expect(model.offCanvas.isEmpty)
        #expect(up == CanvasChange(entered: [c, d, e], left: []))
    }

    @Test func aCapThatRisesPartwayBringsBackOnlyWhatItHolds() {
        var model = CanvasModel(onCanvas: [a, b, c, d, e])
        model.fit(cap: 1)
        model.fit(cap: 3)
        #expect(model.onCanvas == [a, b, c])
        #expect(model.offCanvas == [d, e])
        model.fit(cap: 4)
        #expect(model.onCanvas == [a, b, c, d])
        #expect(model.offCanvas == [e])
    }

    @Test func parkedFramesStayOffThroughAGrow() {
        var model = CanvasModel(onCanvas: [a, b, c], offCanvas: [d])
        model.park(b)
        #expect(model.onCanvas == [a, c])
        model.fit(cap: 10)
        #expect(model.onCanvas == [a, c, d], "the bumped frame returns and the parked one does not")
        #expect(model.offCanvas == [b])
        model.fit(cap: 1)
        model.fit(cap: 10)
        #expect(model.onCanvas == [a, c, d])
        #expect(model.offCanvas == [b])
    }

    @Test func aFrameParkedAfterItWasBumpedStaysOff() {
        var model = CanvasModel(onCanvas: [a, b, c])
        model.fit(cap: 1)
        model.park(c)
        model.fit(cap: 10)
        #expect(model.onCanvas == [a, b])
        #expect(model.offCanvas == [c])
    }

    @Test func choosingAParkedFrameBringsItBackAsAnyOtherAndLetsItBeBumpedLikeOne() {
        var model = CanvasModel(onCanvas: [a, b], offCanvas: [d])
        model.park(b)
        model.activate(b, cap: 2)
        #expect(model.onCanvas == [b, a])
        #expect(model.parked.isEmpty)
        model.fit(cap: 1)
        model.fit(cap: 10)
        #expect(model.onCanvas == [b, a, d])
        #expect(model.offCanvas.isEmpty)
    }

    @Test func aFrameBumpedByAPromotionComesBackWhenTheCapRises() {
        var model = CanvasModel(onCanvas: [a, b, c], offCanvas: [d, e])
        model.activate(e, cap: 3)
        #expect(model.onCanvas == [e, b, a])
        #expect(model.offCanvas == [c, d])
        model.fit(cap: 4)
        #expect(model.onCanvas == [e, b, a, c], "the frame bumped last returns first")
        model.fit(cap: 5)
        #expect(model.onCanvas == [e, b, a, c, d])
    }

    @Test func aNewFrameAtTheCapBumpsTheSmallestAndItReturnsWithRoom() {
        var model = CanvasModel(onCanvas: [a, b, c])
        model.insert(d, cap: 3)
        #expect(model.offCanvas == [c])
        model.fit(cap: 4)
        #expect(Set(model.onCanvas) == [a, b, c, d])
        #expect(model.onCanvas.first == d)
    }

    @Test func closingAFrameAtTheCapLeavesRoomForABumpedOne() {
        var model = CanvasModel(onCanvas: [a, b, c, d], offCanvas: [e])
        model.fit(cap: 4)
        model.remove(b)
        let change = model.fit(cap: 4)
        #expect(Set(model.onCanvas) == [a, c, d, e])
        #expect(change == CanvasChange(entered: [e], left: []))
    }

    @Test func aCapUnderOneHoldsOneAndGivesTheRestBack() {
        var model = CanvasModel(onCanvas: [a, b, c])
        model.fit(cap: 0)
        #expect(model.onCanvas == [a])
        model.fit(cap: 3)
        #expect(model.onCanvas == [a, b, c])
    }

    @Test func theWantedCanvasIsTheOnesOnCanvasThenTheBumpedAndLeavesOutTheParked() {
        var model = CanvasModel(onCanvas: [a, b, c, d, e])
        model.park(b)
        model.fit(cap: 2)
        #expect(model.onCanvas == [a, e])
        #expect(model.wanted == [a, e, c, d])
        #expect(model.parked == [b])
    }

    @Test func aCapThatDipsAndReturnsLeavesTheWantedCanvasUnchanged() {
        var model = CanvasModel(onCanvas: [a, b, c, d, e])
        let asked = model.wanted
        for cap in [2, 1, 10, 3, 10] {
            model.fit(cap: cap)
            #expect(model.wanted == asked, "at a cap of \(cap)")
        }
        #expect(model.onCanvas == asked)
    }

    @Test func aLaunchWithFiveLiveFramesAndASavedCanvasOfThreeShowsFiveAtTen() {
        let model = CanvasModel.launched(canvas: [a, b, c], others: [a, b, c, d, e], live: [a, b, c, d, e], parked: [], cap: 10)
        #expect(model.onCanvas == [a, b, c, d, e])
        #expect(model.offCanvas.isEmpty)
        #expect(model.wanted == [a, b, c, d, e])
    }

    @Test func aLaunchPutsTheMostRecentOffCanvasFramesFirstBeyondTheSavedCanvas() {
        let model = CanvasModel.launched(canvas: [a, b], others: [a, b, e, d, c], live: [a, b, c, d, e], parked: [], cap: 10)
        #expect(model.onCanvas == [a, b, e, d, c])
    }

    @Test func aLaunchLeavesParkedAndDormantFramesOff() {
        var model = CanvasModel.launched(canvas: [a, b], others: [a, b, c, d, e], live: [a, b, d], parked: [c], cap: 10)
        #expect(model.onCanvas == [a, b, d])
        #expect(model.offCanvas == [c, e])
        #expect(model.parked == [c, e])
        model.fit(cap: 10)
        #expect(model.onCanvas == [a, b, d], "a grow does not bring back what launch held off")
    }

    @Test func aLaunchAtALowCapHoldsTheRestAsBumpedAndTheNextGrowBringsThemBack() {
        var model = CanvasModel.launched(canvas: [a, b, c], others: [a, b, c, d, e], live: [a, b, c, d, e], parked: [], cap: 2)
        #expect(model.onCanvas == [a, b])
        #expect(model.wanted == [a, b, c, d, e], "a low cap during launch does not rewrite what is saved")
        model.fit(cap: 10)
        #expect(model.onCanvas == [a, b, c, d, e])
    }

    @Test func aCapOfTwoDuringLaunchAndTenAfterLeavesTheSavedCanvasUnchanged() {
        var model = CanvasModel.launched(canvas: [a, b, c], others: [a, b, c, d, e], live: [a, b, c], parked: [], cap: 10)
        let saved = model.wanted
        #expect(saved == [a, b, c])
        model.fit(cap: 2)
        #expect(model.wanted == saved)
        model.fit(cap: 10)
        #expect(model.wanted == saved)
        #expect(model.onCanvas == saved)
    }

    @Test func aLaunchPastTheCapKeepsTheRestWantedAndBumped() {
        let ids = (0..<12).map { _ in SessionID() }
        let model = CanvasModel.launched(canvas: Array(ids.prefix(3)), others: ids, live: Set(ids), parked: [], cap: 10)
        #expect(model.onCanvas == Array(ids.prefix(10)))
        #expect(model.offCanvas == Array(ids.suffix(2)))
        #expect(model.wanted == ids)
    }

    @Test func aParkedFrameThatIsNotInTheModelIsIgnored() {
        let model = CanvasModel(onCanvas: [a], offCanvas: [b], parked: [c, a])
        #expect(model.parked.isEmpty, "a frame on canvas or unknown cannot be parked")
        #expect(model.offCanvas == [b])
    }

    @Test func growingNeverLosesAFrameAndOnlyParkedOnesStayOff() {
        var generator = SplitMix(seed: 0xF111)
        var model = CanvasModel()
        var known: [SessionID] = []
        var parked = Set<SessionID>()
        for _ in 0..<4000 {
            let cap = Int.random(in: 1...6, using: &generator)
            let pick = known.isEmpty ? nil : known[Int.random(in: 0..<known.count, using: &generator)]
            let asked = Set(model.wanted)
            switch Int.random(in: 0..<7, using: &generator) {
            case 0:
                let id = SessionID()
                known.append(id)
                model.insert(id, cap: cap)
            case 1:
                guard let pick else { continue }
                model.activate(pick, cap: cap)
                parked.remove(pick)
            case 2:
                guard let pick else { continue }
                model.remove(pick)
                known.removeAll { $0 == pick }
                parked.remove(pick)
            case 3:
                model.fit(cap: cap)
                #expect(Set(model.wanted) == asked, "a cap never changes what was asked for")
            case 4:
                guard let pick else { continue }
                model.park(pick)
                parked.insert(pick)
            case 5:
                model.fit(cap: 64)
                #expect(Set(model.onCanvas) == Set(known).subtracting(parked))
                #expect(Set(model.offCanvas) == parked)
            default:
                guard let number = (1...9).randomElement(using: &generator) else { continue }
                if let id = model.session(number: number) {
                    model.activate(id, cap: cap)
                    parked.remove(id)
                }
            }
            #expect(model.parked == parked)
            #expect(model.onCanvas.filter { parked.contains($0) }.isEmpty)
            let all = model.onCanvas + model.offCanvas
            #expect(Set(all).count == all.count && Set(all) == Set(known))
        }
    }
}

struct SplitMix: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476C_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
