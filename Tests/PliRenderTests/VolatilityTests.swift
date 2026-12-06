import IOSurface
@testable import PliRender
import PliTerminal
import Testing

private let esc = "\u{1b}"

private func purgeability(_ surface: IOSurfaceRef) -> UInt32 {
    var state: UInt32 = 0
    // 3 is kIOSurfacePurgeableKeepCurrent: report the state without changing it.
    IOSurfaceSetPurgeable(surface, 3, &state)
    return state
}

/// SPEC 8.2: "At rest the buffer off screen is marked volatile, and the presented one stays nonvolatile."
@Suite struct VolatilityTests {
    /// Both surfaces drawn once, the screen on the GPU, with the given rows.
    private func settledPair(rows: Int) throws -> LeafPair {
        let pair = try LeafPair(columns: 30, rows: rows, scale: 2, cpuRowLimit: 8)
        pair.write("\(esc)[?25lfirst frame\r\n\(esc)[1mbold\(esc)[0m \u{273B} \u{6C34}")
        try pair.render()
        pair.write("\(esc)[3;1Hsecond")
        try pair.render()
        return pair
    }

    private func surfaces(_ leaf: LeafRenderer) -> (front: IOSurfaceRef, back: IOSurfaceRef) {
        (leaf.surfaces[leaf.presentedSlot], leaf.surfaces[1 - leaf.presentedSlot])
    }

    @Test func theSurfaceOffScreenGoesVolatileOnTheFrameAfterTheLastChange() throws {
        let pair = try settledPair(rows: 20)
        let leaf = pair.other.leaf
        let (front, back) = surfaces(leaf)
        #expect(purgeability(back) == Purgeable.nonVolatile)
        #expect(try leaf.render() == .unchanged)
        #expect(purgeability(back) == Purgeable.volatile)
        #expect(purgeability(front) == Purgeable.nonVolatile)
        #expect((leaf.layer.contents as AnyObject?) === front)
    }

    @Test func settlingTwiceOrBeforeAnyDrawChangesNothing() throws {
        let f = try Fixture(columns: 10, rows: 3)
        f.leaf.settle()
        #expect(f.leaf.surfaces.allSatisfy { purgeability($0) == Purgeable.nonVolatile })
        f.terminal.write("one")
        _ = try f.leaf.renderSettled()
        f.leaf.settle()
        #expect(f.leaf.surfaces.allSatisfy { purgeability($0) == Purgeable.nonVolatile }, "the other surface holds nothing yet")
        f.terminal.write("two")
        _ = try f.leaf.renderSettled()
        f.leaf.settle()
        f.leaf.settle()
        let (front, back) = surfaces(f.leaf)
        #expect(purgeability(back) == Purgeable.volatile)
        #expect(purgeability(front) == Purgeable.nonVolatile)
    }

    @Test func theNextDrawMakesTheSurfaceNonVolatileAndKeepsWhatItHeld() throws {
        let pair = try settledPair(rows: 20)
        let leaf = pair.other.leaf
        leaf.settle()
        let back = surfaces(leaf).back
        pair.write("\(esc)[5;1Hthird")
        let (gpu, cpu) = try pair.render()
        #expect(leaf.presentedSurface === back)
        #expect(purgeability(back) == Purgeable.nonVolatile)
        #expect(leaf.lastFrame.drewOnCPU)
        #expect(leaf.lastFrame.rowsDrawn < 20, "an intact surface draws only what it missed")
        #expect(maxDifference(gpu, cpu).maximum <= parityBound(layers: 1))
    }

    @Test(arguments: [20, 6])
    func aPurgedSurfaceRedrawsWhole(rows: Int) throws {
        let pair = try settledPair(rows: rows)
        let leaf = pair.other.leaf
        leaf.settle()
        let back = surfaces(leaf).back
        #expect(IOSurfaceSetPurgeable(back, Purgeable.empty, nil) == KERN_SUCCESS)
        pair.write("\(esc)[5;1Hthird")
        let (gpu, other) = try pair.render()
        #expect(leaf.presentedSurface === back)
        #expect(purgeability(back) == Purgeable.nonVolatile)
        #expect(leaf.lastFrame.rowsDrawn == rows)
        #expect(leaf.lastFrame.drewOnCPU == (rows <= 8))
        let difference = maxDifference(gpu, other)
        #expect(difference.maximum <= parityBound(layers: 1), "\(difference.differing) pixels differ after the purge")
        pair.write("\(esc)[6;1Hfourth")
        try pair.render()
        #expect(leaf.lastFrame.drewOnCPU, "the surface the purge left alone still draws only its damage")
    }

    @Test func aResizeStartsBothSurfacesOver() throws {
        let f = try Fixture(columns: 10, rows: 3)
        f.terminal.write("one")
        _ = try f.leaf.renderSettled()
        f.terminal.write("two")
        _ = try f.leaf.renderSettled()
        f.leaf.settle()
        try f.leaf.setSize(width: f.leaf.width + 16, height: f.leaf.height, padding: f.padding)
        #expect(f.leaf.surfaces.isEmpty, "the volatile one went with the pair, and the new surfaces wait for a draw")
        f.terminal.write("!")
        _ = try f.leaf.renderSettled()
        #expect(f.leaf.lastFrame.rowsDrawn == 3)
    }

    @Test func aLeafHoldsExactlyTwoSurfaces() throws {
        let f = try Fixture(columns: 10, rows: 3)
        var seen: [ObjectIdentifier: Int] = [:]
        for index in 0..<6 {
            f.terminal.write("\(index)")
            _ = try f.leaf.renderSettled()
            if let surface = f.leaf.presentedSurface { seen[ObjectIdentifier(surface), default: 0] += 1 }
            if index.isMultiple(of: 2) { f.leaf.settle() }
        }
        #expect(f.leaf.surfaces.count == 2)
        #expect(seen.count == 2)
    }
}
