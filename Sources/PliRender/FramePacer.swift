/// Which leaves draw on each display refresh, per SPEC 8.3. The active leaf draws on every
/// refresh while dirty, other leaves on at most every other one. The app's display link calls
/// `tick` once per refresh and runs only while `isRunning` holds, so an idle canvas never wakes.
/// After each tick, `settled` names the leaves that drew on the refresh before and have nothing
/// left to draw; the app calls `LeafRenderer.settle()` on each.
public struct FramePacer<Leaf: Hashable & Sendable>: Sendable {
    public enum Tier: Sendable {
        case active
        case secondary
    }

    public private(set) var refresh: UInt64 = 0
    public private(set) var settled: [Leaf] = []
    private var tiers: [Leaf: Tier] = [:]
    private var dirty: Set<Leaf> = []
    private var lastDrawn: [Leaf: UInt64] = [:]
    private var drawnLastTick: Set<Leaf> = []
    private var drawnBefore: [Leaf: UInt64] = [:]
    private var canDraw = true
    private var moving = false
    private var lastTickHadWork = false

    public init() {}

    /// False once a refresh finds nothing to draw, and always false while pli cannot draw.
    public var isRunning: Bool {
        canDraw && (!dirty.isEmpty || moving || lastTickHadWork)
    }

    public mutating func setTier(_ tier: Tier, for leaf: Leaf) {
        tiers[leaf] = tier
    }

    public mutating func remove(_ leaf: Leaf) {
        tiers[leaf] = nil
        dirty.remove(leaf)
        lastDrawn[leaf] = nil
        drawnLastTick.remove(leaf)
        drawnBefore[leaf] = nil
    }

    public mutating func markDirty(_ leaf: Leaf) {
        guard tiers[leaf] != nil else { return }
        dirty.insert(leaf)
    }

    public mutating func setTransitionMoving(_ moving: Bool) {
        if self.moving, !moving { lastTickHadWork = true }
        self.moving = moving
    }

    /// False while pli is not the key window or its screen sleeps.
    public mutating func setCanDraw(_ canDraw: Bool) {
        self.canDraw = canDraw
    }

    /// Advances one refresh and returns the leaves to draw now, the active leaf first.
    public mutating func tick() -> [Leaf] {
        refresh &+= 1
        settled.removeAll(keepingCapacity: true)
        for leaf in drawnLastTick where !dirty.contains(leaf) && tiers[leaf] != nil {
            settled.append(leaf)
        }
        drawnLastTick.removeAll(keepingCapacity: true)
        drawnBefore.removeAll(keepingCapacity: true)
        guard canDraw else {
            lastTickHadWork = false
            return []
        }
        var active: [Leaf] = []
        var secondary: [Leaf] = []
        for leaf in dirty {
            switch tiers[leaf] {
            case .active: active.append(leaf)
            case .secondary:
                if let last = lastDrawn[leaf], refresh &- last < 2 { continue }
                secondary.append(leaf)
            case nil: continue
            }
        }
        let drawn = active + secondary
        for leaf in drawn {
            dirty.remove(leaf)
            drawnLastTick.insert(leaf)
            drawnBefore[leaf] = lastDrawn[leaf]
            lastDrawn[leaf] = refresh
        }
        lastTickHadWork = !drawn.isEmpty || moving
        return drawn
    }

    /// A leaf returned by the last `tick` could not draw. It stays dirty and may retry at once.
    public mutating func deferred(_ leaf: Leaf) {
        guard tiers[leaf] != nil else { return }
        dirty.insert(leaf)
        if drawnLastTick.contains(leaf) { lastDrawn[leaf] = drawnBefore[leaf] }
    }
}
