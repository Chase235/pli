import CoreGraphics

struct PixelRect: Equatable {
    var x: Int
    var y: Int
    var width: Int
    var height: Int
}

struct PixelSize: Equatable {
    var width: Int
    var height: Int
}

struct PixelMetrics {
    var inset: Int
    var gap: Int
    var padding: Int
    var strip: Int
    var mark: Int

    init(_ metrics: LayoutMetrics, scale: Int) {
        inset = Pixels.metric(metrics.inset, scale: scale)
        gap = Pixels.metric(metrics.gap, scale: scale)
        padding = Pixels.metric(metrics.padding, scale: scale)
        strip = Pixels.metric(metrics.strip, scale: scale)
        mark = Pixels.metric(metrics.mark, scale: scale)
    }
}

/// One cut of the spiral: the leaf it takes and what it leaves.
struct Cut {
    var piece: PixelRect
    var remainder: PixelRect
}

/// The cuts a layout may need, in order, and how many leading pieces keep the floor.
struct Walk {
    var cuts: [Cut] = []
    var keeping = 0
}

/// Every length here is a whole number of device pixels, so each edge lands on the backing grid.
struct Engine {
    let scale: Int
    let cell: PixelSize?
    var style: SplitStyle
    let snaps: Bool
    let floor: LeafFloor
    let gap: Int
    let padding: Int
    let strip: Int
    let mark: Int
    let minimum: PixelSize
    let sidebar: PixelRect
    let canvas: PixelRect

    init(
        width: Int,
        height: Int,
        scale: Int,
        cell: PixelSize?,
        style: SplitStyle,
        rounding: SplitRounding,
        floor: LeafFloor,
        metrics: PixelMetrics,
        showsSidebar: Bool = true
    ) {
        self.scale = scale
        self.cell = cell
        self.style = style
        snaps = rounding == .cell && cell != nil
        self.floor = LeafFloor(columns: max(floor.columns, 1), rows: max(floor.rows, 1))
        gap = metrics.gap
        padding = metrics.padding
        strip = metrics.strip
        mark = metrics.mark
        minimum = PixelSize(
            width: 2 * padding + (cell?.width ?? 1),
            height: strip + padding + (cell?.height ?? 1)
        )
        // A window under twice the inset centers an empty content rect, so no rect leaves the window.
        let wide = max(width - 2 * metrics.inset, 0)
        let tall = max(height - 2 * metrics.inset, 0)
        let content = PixelRect(x: (width - wide) / 2, y: (height - tall) / 2, width: wide, height: tall)
        let sidebarShare = GoldenRatio.minor * GoldenRatio.minor
        // A hidden sidebar takes no width and leaves no gap, so the canvas is the whole content rect.
        let side = showsSidebar ? Int((Double(content.width) * sidebarShare).rounded()) : 0
        let right = content.x + content.width
        let left = showsSidebar ? min(content.x + side + gap, right) : content.x
        sidebar = PixelRect(x: content.x, y: content.y, width: side, height: content.height)
        canvas = PixelRect(x: left, y: content.y, width: right - left, height: content.height)
    }

    func fits(_ rect: PixelRect) -> Bool {
        rect.width >= minimum.width && rect.height >= minimum.height
    }

    /// The length a cut takes from `span`, which must hold two pixels along the cut. A cut that is still among the
    /// text frames takes the whole cells nearest the golden share, or the other rounding of that share when only the
    /// other one leaves both sides of the cut at the floor, and rounds to a pixel once that would leave its own
    /// frame under the floor. Every cut past the text frames rounds to a pixel, since a miniature holds no grid.
    func share(of span: Int, vertical: Bool, textual: Bool) -> Int {
        let ideal = GoldenRatio.major * Double(span)
        // Without a cell nothing has a floor, so each side keeps the smallest leaf.
        let least = cell == nil ? (vertical ? minimum.width : minimum.height) : 1
        let pixels = min(max(Int(ideal.rounded()), least), span - least)
        guard snaps, textual, let cell else { return pixels }
        let chrome = vertical ? 2 * padding : strip + padding
        let unit = vertical ? cell.width : cell.height
        let total = (span - 2 * chrome) / unit
        guard total >= 2 else { return pixels }
        let exact = (ideal - Double(chrome)) / Double(unit)
        let need = vertical ? floor.columns : floor.rows
        func keeps(_ cells: Int) -> Bool { cells >= need && total - cells >= need }
        var cells = min(max(Int(exact.rounded()), 1), total - 1)
        let other = Double(cells) > exact ? cells - 1 : cells + 1
        if !keeps(cells), abs(Double(other) - exact) < 1, keeps(other) {
            cells = other
        }
        return cells >= need ? chrome + unit * cells : pixels
    }

    func cells(in rect: PixelRect, of cell: PixelSize) -> (columns: Int, rows: Int) {
        ((rect.width - 2 * padding) / cell.width, (rect.height - strip - padding) / cell.height)
    }

    func keeps(_ rect: PixelRect) -> Bool {
        guard let cell else { return fits(rect) }
        let fit = cells(in: rect, of: cell)
        return fit.columns >= floor.columns && fit.rows >= floor.rows
    }

    /// The first `limit` cuts, and how many leading pieces keep the floor. Every later leaf sits inside the
    /// remainder of the cut before it, so a piece under the floor ends the run of text leaves.
    func walk(limit: Int) -> Walk {
        var walk = Walk()
        guard fits(canvas) else { return walk }
        var splitter = Splitter(engine: self)
        walk.cuts.reserveCapacity(limit)
        while walk.cuts.count < limit, let piece = splitter.next() {
            walk.cuts.append(Cut(piece: piece, remainder: splitter.remainder))
            if splitter.isTextual { walk.keeping += 1 }
        }
        return walk
    }

    /// Whether `count` leaves all show their text: every piece but the last keeps the floor, and so does
    /// what the cuts leave for the last leaf.
    func showsText(_ count: Int, in walk: Walk) -> Bool {
        guard count >= 2 else { return count == 1 && fits(canvas) }
        return walk.keeping >= count - 1 && walk.cuts.count >= count - 1 && keeps(walk.cuts[count - 2].remainder)
    }

    /// How many leading leaves of `count` show text. A lone leaf does. With more, slot 0 must, since it is the one
    /// the owner types into, and the run ends at the first slot under the floor.
    func textRun(_ count: Int, in walk: Walk) -> Int {
        guard count >= 2 else { return count }
        let pieces = min(walk.keeping, count - 1)
        return pieces == count - 1 && keeps(walk.cuts[count - 2].remainder) ? count : pieces
    }

    /// Whether `count` leaves lay out: each takes a slot of at least a pixel each way, and with more than one
    /// the first keeps the floor. Without a cell no leaf has a floor.
    func lays(_ count: Int, in walk: Walk) -> Bool {
        guard count >= 1, fits(canvas) else { return count == 0 }
        guard cell != nil, count >= 2 else { return walk.cuts.count >= count - 1 }
        return walk.cuts.count >= count - 1 && walk.keeping >= 1
    }

    /// The most leaves that all show their text, and the most that lay out at all, text and miniatures together,
    /// every count under it laying out too.
    func capacities() -> (text: Int, frames: Int) {
        guard fits(canvas) else { return (0, 0) }
        guard cell != nil else {
            var splitter = Splitter(engine: self)
            var count = 1
            while count < 3, splitter.next() != nil {
                count += 1
            }
            return (count, count)
        }
        let walk = walk(limit: LayoutInput.maxFrames - 1)
        var text = 1
        while text < LayoutInput.maxFrames, showsText(text + 1, in: walk) {
            text += 1
        }
        var frames = 1
        while frames < LayoutInput.maxFrames, lays(frames + 1, in: walk) {
            frames += 1
        }
        return (text, frames)
    }

    func leaves(count: Int) -> [LeafLayout]? {
        guard count > 0 else { return [] }
        guard fits(canvas) else { return nil }
        guard cell != nil else { return uncappedLeaves(count: count) }
        guard count <= LayoutInput.maxFrames else { return nil }
        let walk = walk(limit: count - 1)
        guard lays(count, in: walk) else { return nil }
        let text = textRun(count, in: walk)
        var leaves: [LeafLayout] = []
        leaves.reserveCapacity(count)
        for index in 0..<count {
            let slot = index < count - 1 ? walk.cuts[index].piece : (count == 1 ? canvas : walk.cuts[count - 2].remainder)
            leaves.append(index < text ? leaf(slot) : miniature(slot))
        }
        return leaves
    }

    /// Without a cell nothing has a floor, so the layout cuts as many leaves as the canvas can hold.
    private func uncappedLeaves(count: Int) -> [LeafLayout]? {
        var splitter = Splitter(engine: self)
        var leaves: [LeafLayout] = []
        leaves.reserveCapacity(count)
        for _ in 1..<count {
            guard let piece = splitter.next() else { return nil }
            leaves.append(leaf(piece))
        }
        leaves.append(leaf(splitter.remainder))
        return leaves
    }

    /// What of the label strip a miniature of this size shows. The strip needs its height and the mark's place; the
    /// mark alone needs the mark to clear the card's right and bottom edges by a gap.
    func labelForm(_ frame: PixelRect) -> LabelForm {
        let markFits = frame.width >= padding + mark + gap && frame.height >= (strip + mark + 1) / 2 + gap
        guard markFits else { return .none }
        return frame.height >= strip ? .strip : .mark
    }

    /// A slot under the floor: the card's label as far as it fits, and a grid area for the terminal's last image,
    /// inset by the padding, or by a quarter of the card's shorter side when that is less, and under the strip
    /// while the strip shows.
    func miniature(_ frame: PixelRect) -> LeafLayout {
        let form = labelForm(frame)
        let inset = min(padding, frame.width / 4, frame.height / 4)
        let top = form == .strip ? strip : inset
        let grid = PixelRect(
            x: frame.x + inset, y: frame.y + top, width: frame.width - 2 * inset, height: max(frame.height - top - inset, 0))
        let label = switch form {
        case .strip: PixelRect(x: frame.x + padding, y: frame.y, width: max(frame.width - 2 * padding, 0), height: strip)
        case .mark: PixelRect(x: frame.x + padding, y: frame.y, width: mark, height: strip)
        case .none: PixelRect(x: frame.x + padding, y: frame.y, width: 0, height: 0)
        }
        return LeafLayout(
            frame: points(frame), labelStrip: points(label), grid: points(grid), columns: 0, rows: 0, kind: .miniature,
            label: form)
    }

    func leaf(_ frame: PixelRect) -> LeafLayout {
        let label = PixelRect(x: frame.x + padding, y: frame.y, width: frame.width - 2 * padding, height: strip)
        let inner = PixelRect(
            x: label.x,
            y: frame.y + strip,
            width: label.width,
            height: frame.height - strip - padding
        )
        guard let cell else {
            return LeafLayout(frame: points(frame), labelStrip: points(label), grid: points(inner), columns: 0, rows: 0)
        }
        let (columns, rows) = cells(in: frame, of: cell)
        let grid = PixelRect(x: inner.x, y: inner.y, width: columns * cell.width, height: rows * cell.height)
        return LeafLayout(frame: points(frame), labelStrip: points(label), grid: points(grid), columns: columns, rows: rows)
    }

    func points(_ rect: PixelRect) -> CGRect {
        let scale = CGFloat(scale)
        return CGRect(
            x: CGFloat(rect.x) / scale,
            y: CGFloat(rect.y) / scale,
            width: CGFloat(rect.width) / scale,
            height: CGFloat(rect.height) / scale
        )
    }
}

/// Cuts leaves off the canvas one at a time, in spiral order, leaving the rest as `remainder`.
struct Splitter {
    private enum Side {
        case left, top, right, bottom
    }

    private let engine: Engine
    private var side = Side.left
    private var cuts = 0
    private(set) var remainder: PixelRect
    /// Whether every piece so far keeps the floor, which is while the cuts may snap to cells.
    private(set) var isTextual = true

    init(engine: Engine) {
        self.engine = engine
        remainder = engine.canvas
    }

    mutating func next() -> PixelRect? {
        let vertical: Bool
        let side: Side
        if cuts == 0 {
            (vertical, side) = (true, .left)
        } else if cuts == 1 || engine.style == .stacked {
            (vertical, side) = (false, .top)
        } else {
            vertical = remainder.height < remainder.width
            side = Self.clockwise(after: self.side, vertical: vertical)
        }
        let length = vertical ? remainder.width : remainder.height
        let span = length - engine.gap
        let least = engine.cell == nil ? (vertical ? engine.minimum.width : engine.minimum.height) : 1
        guard span >= 2 * least else { return nil }
        let share = engine.share(of: span, vertical: vertical, textual: isTextual)
        let rest = span - share
        let r = remainder
        let piece: PixelRect
        switch side {
        case .left:
            piece = PixelRect(x: r.x, y: r.y, width: share, height: r.height)
            remainder = PixelRect(x: r.x + share + engine.gap, y: r.y, width: rest, height: r.height)
        case .right:
            piece = PixelRect(x: r.x + rest + engine.gap, y: r.y, width: share, height: r.height)
            remainder = PixelRect(x: r.x, y: r.y, width: rest, height: r.height)
        case .top:
            piece = PixelRect(x: r.x, y: r.y, width: r.width, height: share)
            remainder = PixelRect(x: r.x, y: r.y + share + engine.gap, width: r.width, height: rest)
        case .bottom:
            piece = PixelRect(x: r.x, y: r.y + rest + engine.gap, width: r.width, height: share)
            remainder = PixelRect(x: r.x, y: r.y, width: r.width, height: rest)
        }
        self.side = side
        cuts += 1
        isTextual = isTextual && engine.keeps(piece)
        return piece
    }

    private static func clockwise(after side: Side, vertical: Bool) -> Side {
        switch (side, vertical) {
        case (.left, false), (.bottom, false): .top
        case (.left, true), (.top, true): .right
        case (.top, false), (.right, false): .bottom
        case (.right, true), (.bottom, true): .left
        }
    }
}
