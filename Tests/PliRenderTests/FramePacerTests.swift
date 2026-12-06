import PliRender
import Testing

@Suite struct FramePacerTests {
    @Test func anIdlePacerKeepsTheLinkPaused() {
        var pacer = FramePacer<Int>()
        pacer.setTier(.active, for: 1)
        #expect(!pacer.isRunning)
        #expect(pacer.tick().isEmpty)
        #expect(!pacer.isRunning)
    }

    @Test func theLinkPausesOnTheRefreshAfterTheLastChange() {
        var pacer = FramePacer<Int>()
        pacer.setTier(.active, for: 1)
        pacer.markDirty(1)
        #expect(pacer.isRunning)
        #expect(pacer.tick() == [1])
        #expect(pacer.isRunning)
        #expect(pacer.tick().isEmpty)
        #expect(!pacer.isRunning)
    }

    @Test func theActiveLeafDrawsOnEveryRefreshWhileDirty() {
        var pacer = FramePacer<String>()
        pacer.setTier(.active, for: "a")
        for _ in 0..<6 {
            pacer.markDirty("a")
            #expect(pacer.tick() == ["a"])
        }
    }

    @Test func otherLeavesDrawAtMostEveryOtherRefresh() {
        var pacer = FramePacer<String>()
        pacer.setTier(.secondary, for: "b")
        var drawnOn: [Int] = []
        for refresh in 0..<8 {
            pacer.markDirty("b")
            if pacer.tick() == ["b"] { drawnOn.append(refresh) }
        }
        #expect(drawnOn == [0, 2, 4, 6])
        #expect(pacer.isRunning)
    }

    @Test func aSecondaryLeafThatWaitedDrawsAtOnce() {
        var pacer = FramePacer<String>()
        pacer.setTier(.secondary, for: "b")
        pacer.markDirty("b")
        #expect(pacer.tick() == ["b"])
        #expect(pacer.tick().isEmpty)
        #expect(pacer.tick().isEmpty)
        pacer.markDirty("b")
        #expect(pacer.tick() == ["b"])
    }

    @Test func bothTiersShareARefresh() {
        var pacer = FramePacer<String>()
        pacer.setTier(.active, for: "a")
        pacer.setTier(.secondary, for: "b")
        pacer.markDirty("a")
        pacer.markDirty("b")
        #expect(Set(pacer.tick()) == ["a", "b"])
        pacer.markDirty("a")
        pacer.markDirty("b")
        #expect(pacer.tick() == ["a"])
        #expect(pacer.tick() == ["b"])
    }

    @Test func nothingDrawsWhilePliCannotDraw() {
        var pacer = FramePacer<Int>()
        pacer.setTier(.active, for: 1)
        pacer.setCanDraw(false)
        pacer.markDirty(1)
        #expect(!pacer.isRunning)
        #expect(pacer.tick().isEmpty)
        pacer.setCanDraw(true)
        #expect(pacer.isRunning)
        #expect(pacer.tick() == [1])
    }

    @Test func aMovingTransitionKeepsTheLinkRunning() {
        var pacer = FramePacer<Int>()
        pacer.setTier(.active, for: 1)
        pacer.setTransitionMoving(true)
        #expect(pacer.isRunning)
        #expect(pacer.tick().isEmpty)
        #expect(pacer.isRunning)
        pacer.setTransitionMoving(false)
        #expect(pacer.isRunning)
        #expect(pacer.tick().isEmpty)
        #expect(!pacer.isRunning)
    }

    @Test func aDeferredDrawRetriesOnTheNextRefresh() {
        var pacer = FramePacer<String>()
        pacer.setTier(.secondary, for: "b")
        pacer.markDirty("b")
        #expect(pacer.tick() == ["b"])
        pacer.deferred("b")
        #expect(pacer.isRunning)
        #expect(pacer.tick() == ["b"])
    }

    @Test func removedAndUnknownLeavesNeverDraw() {
        var pacer = FramePacer<Int>()
        pacer.setTier(.active, for: 1)
        pacer.markDirty(1)
        pacer.remove(1)
        pacer.markDirty(2)
        #expect(!pacer.isRunning)
        #expect(pacer.tick().isEmpty)
    }

    @Test func promotingALeafLetsItDrawEveryRefresh() {
        var pacer = FramePacer<String>()
        pacer.setTier(.secondary, for: "b")
        pacer.markDirty("b")
        #expect(pacer.tick() == ["b"])
        pacer.setTier(.active, for: "b")
        pacer.markDirty("b")
        #expect(pacer.tick() == ["b"])
    }
}

@Suite struct FramePacerSettleTests {
    @Test func aLeafSettlesOnTheRefreshAfterItsLastDraw() {
        var pacer = FramePacer<Int>()
        pacer.setTier(.active, for: 1)
        pacer.markDirty(1)
        #expect(pacer.tick() == [1])
        #expect(pacer.settled.isEmpty)
        pacer.markDirty(1)
        #expect(pacer.tick() == [1])
        #expect(pacer.settled.isEmpty)
        #expect(pacer.tick().isEmpty)
        #expect(pacer.settled == [1])
        #expect(!pacer.isRunning)
        #expect(pacer.tick().isEmpty)
        #expect(pacer.settled.isEmpty)
    }

    @Test func aSecondaryLeafWaitingForItsTurnHasNotSettled() {
        var pacer = FramePacer<String>()
        pacer.setTier(.secondary, for: "b")
        pacer.markDirty("b")
        #expect(pacer.tick() == ["b"])
        pacer.markDirty("b")
        #expect(pacer.tick().isEmpty)
        #expect(pacer.settled.isEmpty)
        #expect(pacer.tick() == ["b"])
        #expect(pacer.tick().isEmpty)
        #expect(pacer.settled == ["b"])
    }

    @Test func aDeferredLeafHasNotSettled() {
        var pacer = FramePacer<Int>()
        pacer.setTier(.active, for: 1)
        pacer.markDirty(1)
        #expect(pacer.tick() == [1])
        pacer.deferred(1)
        #expect(pacer.tick() == [1])
        #expect(pacer.settled.isEmpty)
    }

    @Test func aLeafSettlesWhenPliStopsDrawing() {
        var pacer = FramePacer<Int>()
        pacer.setTier(.active, for: 1)
        pacer.markDirty(1)
        #expect(pacer.tick() == [1])
        pacer.setCanDraw(false)
        #expect(pacer.tick().isEmpty)
        #expect(pacer.settled == [1])
    }

    @Test func aRemovedLeafNeverSettles() {
        var pacer = FramePacer<Int>()
        pacer.setTier(.active, for: 1)
        pacer.markDirty(1)
        #expect(pacer.tick() == [1])
        pacer.remove(1)
        #expect(pacer.tick().isEmpty)
        #expect(pacer.settled.isEmpty)
    }
}
