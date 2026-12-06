import PliProtocol

/// Which sessions entered the canvas and which left it, so their mirrors can be attached and dropped.
public struct CanvasChange: Hashable, Sendable {
    public var entered: [SessionID]
    public var left: [SessionID]

    public init(entered: [SessionID] = [], left: [SessionID] = []) {
        self.entered = entered
        self.left = left
    }

    public var isEmpty: Bool { entered.isEmpty && left.isEmpty }
}

/// Where every leaf sits. `onCanvas` runs in spiral order with the active leaf first, and `offCanvas` runs from
/// the most recent. Leaf numbers follow ``leaves``, so a leaf's number is its size rank. A cap under one counts as
/// one, so the active leaf always has a slot. Each session appears once.
///
/// The cap limits what shows and never changes what the owner asked to see. A leaf sent off because the cap fell is
/// bumped and returns, in order, when the cap rises. A leaf the owner sent off, or one that cannot show, is parked
/// and stays off until it is chosen. ``wanted`` is the canvas the owner asked for, whatever the cap.
public struct CanvasModel: Hashable, Sendable {
    public private(set) var onCanvas: [SessionID]
    public private(set) var offCanvas: [SessionID]
    /// The off-canvas leaves that stay off when the cap rises. A leaf on canvas is never in it.
    public private(set) var parked: Set<SessionID>

    public init(onCanvas: [SessionID] = [], offCanvas: [SessionID] = [], parked: Set<SessionID> = []) {
        var seen = Set<SessionID>()
        self.onCanvas = onCanvas.filter { seen.insert($0).inserted }
        self.offCanvas = offCanvas.filter { seen.insert($0).inserted }
        self.parked = parked.intersection(self.offCanvas)
    }

    /// The canvas a launch rebuilds. Every live leaf that was not parked goes on canvas in its saved order, the saved
    /// canvas first and the rest from the most recent, up to `cap`. The leaves that are not live and the parked ones
    /// are parked, and the live ones beyond the cap are bumped.
    public static func launched(
        canvas: [SessionID], others: [SessionID], live: Set<SessionID>, parked: Set<SessionID>, cap: Int
    ) -> CanvasModel {
        let all = canvas + others
        let returning = all.filter { live.contains($0) && !parked.contains($0) }
        let held = Set(returning)
        let rest = all.filter { !held.contains($0) }
        var model = CanvasModel(onCanvas: returning, offCanvas: rest, parked: Set(rest))
        model.fit(cap: cap)
        return model
    }

    public var active: SessionID? { onCanvas.first }
    public var leaves: [SessionID] { onCanvas + offCanvas }
    /// The off-canvas leaves the cap sent off, from the most recent, which return first.
    public var bumped: [SessionID] { offCanvas.filter { !parked.contains($0) } }
    /// The parked leaves from the most recent, as the state file keeps them.
    public var parkedFrames: [SessionID] { offCanvas.filter { parked.contains($0) } }
    /// The canvas the owner asked for: the leaves on canvas, then the bumped ones in the order they return. This is
    /// what the state file keeps, so a cap that dips and recovers leaves it as it was.
    public var wanted: [SessionID] { onCanvas + bumped }

    public func contains(_ id: SessionID) -> Bool { onCanvas.contains(id) || offCanvas.contains(id) }

    public func number(of id: SessionID) -> Int? {
        if let slot = onCanvas.firstIndex(of: id) { return slot + 1 }
        return offCanvas.firstIndex(of: id).map { onCanvas.count + $0 + 1 }
    }

    public func session(number: Int) -> SessionID? {
        guard number >= 1 else { return nil }
        if number <= onCanvas.count { return onCanvas[number - 1] }
        let rank = number - onCanvas.count - 1
        return rank < offCanvas.count ? offCanvas[rank] : nil
    }

    /// An on-canvas leaf swaps with the active slot. An off-canvas leaf takes the smallest slot, whose leaf goes
    /// off canvas when the canvas is full, and then swaps into the active slot.
    @discardableResult
    public mutating func activate(_ id: SessionID, cap: Int) -> CanvasChange {
        guard contains(id) else { return CanvasChange() }
        let before = onCanvas
        shrink(to: cap)
        if let slot = onCanvas.firstIndex(of: id) {
            onCanvas.swapAt(0, slot)
        } else {
            offCanvas.removeAll { $0 == id }
            parked.remove(id)
            promote(id, cap: cap)
        }
        return CanvasChange(from: before, to: onCanvas)
    }

    /// A new leaf enters the way a promoted one does. A session already placed is activated instead.
    @discardableResult
    public mutating func insert(_ id: SessionID, cap: Int) -> CanvasChange {
        if contains(id) { return activate(id, cap: cap) }
        let before = onCanvas
        shrink(to: cap)
        promote(id, cap: cap)
        return CanvasChange(from: before, to: onCanvas)
    }

    /// Removes a closed session. When it held a slot other than the smallest, the smallest leaf moves into it.
    @discardableResult
    public mutating func remove(_ id: SessionID) -> CanvasChange {
        if let slot = onCanvas.firstIndex(of: id) {
            closeSlot(slot)
        } else {
            offCanvas.removeAll { $0 == id }
        }
        parked.remove(id)
        return CanvasChange()
    }

    /// Sends a leaf off canvas as the most recent one, closing its slot the way ``remove(_:)`` does. It stays off
    /// when the cap rises, until it is chosen.
    @discardableResult
    public mutating func park(_ id: SessionID) -> CanvasChange {
        if let slot = onCanvas.firstIndex(of: id) {
            closeSlot(slot)
            offCanvas.insert(id, at: 0)
            parked.insert(id)
            return CanvasChange(left: [id])
        }
        guard let rank = offCanvas.firstIndex(of: id) else { return CanvasChange() }
        offCanvas.remove(at: rank)
        offCanvas.insert(id, at: 0)
        parked.insert(id)
        return CanvasChange()
    }

    /// Makes the canvas right for `cap`: the smallest leaves go off canvas while it holds more, and the bumped ones
    /// return, in order, while it holds fewer. A parked leaf never returns.
    @discardableResult
    public mutating func fit(cap: Int) -> CanvasChange {
        let before = onCanvas
        shrink(to: cap)
        refill(to: cap)
        return CanvasChange(from: before, to: onCanvas)
    }

    private mutating func shrink(to cap: Int) {
        while onCanvas.count > max(cap, 1), let smallest = onCanvas.popLast() {
            offCanvas.insert(smallest, at: 0)
        }
    }

    private mutating func refill(to cap: Int) {
        while onCanvas.count < max(cap, 1), let next = offCanvas.firstIndex(where: { !parked.contains($0) }) {
            onCanvas.append(offCanvas.remove(at: next))
        }
    }

    private mutating func promote(_ id: SessionID, cap: Int) {
        if onCanvas.count >= max(cap, 1), let smallest = onCanvas.popLast() {
            offCanvas.insert(smallest, at: 0)
        }
        onCanvas.append(id)
        onCanvas.swapAt(0, onCanvas.count - 1)
    }

    private mutating func closeSlot(_ slot: Int) {
        let last = onCanvas.count - 1
        if slot != last { onCanvas[slot] = onCanvas[last] }
        onCanvas.removeLast()
    }
}

extension CanvasChange {
    init(from before: [SessionID], to after: [SessionID]) {
        let was = Set(before), now = Set(after)
        self.init(entered: after.filter { !was.contains($0) }, left: before.filter { !now.contains($0) })
    }
}
