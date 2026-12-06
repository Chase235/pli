import CoreGraphics
import PliLayout

enum Side: Equatable {
    case left, top, right, bottom

    func clockwise(vertical: Bool) -> Side {
        switch (self, vertical) {
        case (.left, false), (.bottom, false): .top
        case (.left, true), (.top, true): .right
        case (.top, false), (.right, false): .bottom
        case (.right, true), (.bottom, true): .left
        }
    }
}

func sides(of leaves: [LeafLayout]) -> [Side?] {
    leaves.indices.dropLast().map { k in
        let leaf = leaves[k].frame
        let region = leaves[k...].map(\.frame).reduce(leaf) { $0.union($1) }
        if leaf.height == region.height, leaf.minX == region.minX { return .left }
        if leaf.height == region.height, leaf.maxX == region.maxX { return .right }
        if leaf.width == region.width, leaf.minY == region.minY { return .top }
        if leaf.width == region.width, leaf.maxY == region.maxY { return .bottom }
        return nil
    }
}

struct Box: Equatable, CustomStringConvertible {
    var x: Int
    var y: Int
    var width: Int
    var height: Int

    var maxX: Int { x + width }
    var maxY: Int { y + height }
    var description: String { "(\(x), \(y), \(width), \(height))" }

    func union(_ other: Box) -> Box {
        let left = min(x, other.x)
        let top = min(y, other.y)
        return Box(x: left, y: top, width: max(maxX, other.maxX) - left, height: max(maxY, other.maxY) - top)
    }
}

/// Checks one layout against every rule the engine promises, in device pixels: leaves cut the
/// canvas one at a time, each a clean guillotine cut one gap from the rest, with the documented
/// rounding, and together with the gaps they cover the canvas exactly.
struct TilingCheck {
    let input: LayoutInput
    let floor: LeafFloor
    let scale: Int
    let inset: Int
    let gap: Int
    let padding: Int
    let strip: Int
    let mark: Int
    let cell: (width: Int, height: Int)?
    let least: (width: Int, height: Int)

    init?(_ input: LayoutInput, floor: LeafFloor = .standard) {
        let whole = input.scale.rounded()
        guard whole >= 1, whole <= 8 else { return nil }
        func pixels(_ points: CGFloat) -> Int {
            guard points.isFinite, points > 0 else { return 0 }
            return Int(min((points * whole).rounded(), CGFloat(LayoutInput.maxPixels)))
        }
        self.input = input
        self.floor = LeafFloor(columns: max(floor.columns, 1), rows: max(floor.rows, 1))
        scale = Int(whole)
        inset = pixels(input.metrics.inset)
        gap = pixels(input.metrics.gap)
        padding = pixels(input.metrics.padding)
        strip = pixels(input.metrics.strip)
        mark = pixels(input.metrics.mark)
        cell = input.cell.map {
            (Int(($0.width * whole).rounded()), Int(($0.height * whole).rounded()))
        }
        least = (2 * padding + (cell?.width ?? 1), strip + padding + (cell?.height ?? 1))
    }

    func box(_ rect: CGRect) -> Box? {
        func pixels(_ value: CGFloat) -> Int? {
            let scaled = value * CGFloat(scale)
            let whole = scaled.rounded()
            guard scaled.isFinite, abs(scaled - whole) < 1e-6, abs(whole) < 1e12 else { return nil }
            return Int(whole)
        }
        guard let x = pixels(rect.origin.x),
              let y = pixels(rect.origin.y),
              let width = pixels(rect.size.width),
              let height = pixels(rect.size.height),
              width >= 0, height >= 0
        else { return nil }
        return Box(x: x, y: y, width: width, height: height)
    }

    func problems(_ out: LayoutOutput) -> [String] {
        guard out.issue == nil else {
            return out.leaves.isEmpty ? [] : ["\(String(describing: out.issue)) came with leaves"]
        }
        guard let sidebar = box(out.sidebar), let canvas = box(out.canvas) else {
            return ["sidebar or canvas is off the pixel grid"]
        }
        var found: [String] = []
        let width = Int((input.window.width * CGFloat(scale)).rounded())
        let height = Int((input.window.height * CGFloat(scale)).rounded())
        let wide = max(width - 2 * inset, 0)
        let tall = max(height - 2 * inset, 0)
        let content = Box(x: (width - wide) / 2, y: (height - tall) / 2, width: wide, height: tall)
        let side = input.showsSidebar ? Int((Double(content.width) * (GoldenRatio.minor * GoldenRatio.minor)).rounded()) : 0
        let left = input.showsSidebar ? min(content.x + side + gap, content.maxX) : content.x
        if sidebar != Box(x: content.x, y: content.y, width: side, height: content.height) {
            found.append("sidebar \(sidebar)")
        }
        if canvas != Box(x: left, y: content.y, width: content.maxX - left, height: content.height) {
            found.append("canvas \(canvas)")
        }
        let frames = out.leaves.compactMap { box($0.frame) }
        guard frames.count == out.leaves.count else { return found + ["a leaf is off the pixel grid"] }
        guard frames.count == input.leafCount else { return found + ["\(frames.count) leaves for \(input.leafCount)"] }
        guard !frames.isEmpty else { return found }
        let text = out.leaves.prefix { !$0.isMiniature }.count
        guard out.leaves.dropFirst(text).allSatisfy(\.isMiniature) else { return found + ["a text leaf follows a miniature"] }
        guard cell != nil || text == frames.count else { return found + ["a miniature without a cell"] }
        guard text >= 1 else { return found + ["slot 0 is not text"] }
        let snaps = snapped(out)
        found += separationProblems(frames)
        found += cutProblems(frames, text: text, canvas: canvas, snaps: snaps)
        found += leafProblems(out.leaves, snaps: snaps)
        return found
    }

    /// Stated apart from the cut walk, so a loosened cut check still cannot pass an overlap.
    func separationProblems(_ frames: [Box]) -> [String] {
        var found: [String] = []
        for (i, a) in frames.enumerated() {
            for (j, b) in frames.enumerated() where j > i {
                let apart = b.x >= a.maxX + gap || a.x >= b.maxX + gap || b.y >= a.maxY + gap || a.y >= b.maxY + gap
                if !apart { found.append("leaves \(i) and \(j) sit closer than the gap") }
            }
        }
        return found
    }

    /// A snapped request comes back as the pixel layout when snapping would show fewer text leaves.
    private func snapped(_ out: LayoutOutput) -> Bool {
        guard input.rounding == .cell, cell != nil else { return false }
        var pixel = input
        pixel.rounding = .pixel
        return out != layout(pixel, floor: floor)
    }

    /// Walks every leaf one cut at a time: each takes the next side clockwise from what is left, a gap from the
    /// rest, at the documented share, and the last takes what remains. A leaf shows text while it and every leaf
    /// before it keep the floor, and slot 0 always does.
    private func cutProblems(_ frames: [Box], text: Int, canvas: Box, snaps: Bool) -> [String] {
        var found: [String] = []
        var region = canvas
        var previous = Side.left
        var textual = true
        for (k, leaf) in frames.enumerated() {
            let shows = k < text
            if cell != nil, frames.count > 1, shows != (textual && keeps(leaf)) {
                found.append("leaf \(k) \(leaf) is \(shows ? "text" : "a miniature") against the floor")
            }
            if shows, leaf.width < least.width || leaf.height < least.height {
                found.append("leaf \(k) \(leaf) is under the smallest leaf")
            }
            if leaf.width < 1 || leaf.height < 1 { found.append("leaf \(k) \(leaf) is under a pixel") }
            guard k + 1 < frames.count else {
                if leaf != region { found.append("last leaf \(leaf) is not the remainder \(region)") }
                break
            }
            let expected: Side = if k == 0 {
                .left
            } else if k == 1 || input.style == .stacked {
                .top
            } else {
                previous.clockwise(vertical: region.height < region.width)
            }
            guard let rest = remainder(of: region, after: leaf, taking: expected) else {
                found.append("leaf \(k) \(leaf) is no clean \(expected) cut of \(region) one gap from the rest")
                return found
            }
            let vertical = expected == .left || expected == .right
            let span = (vertical ? region.width : region.height) - gap
            if let problem = shareProblem(vertical ? leaf.width : leaf.height, of: span, vertical: vertical, snaps: snaps && textual) {
                found.append("leaf \(k): \(problem)")
            }
            textual = textual && keeps(leaf)
            previous = expected
            region = rest
        }
        return found
    }

    private func keeps(_ leaf: Box) -> Bool {
        guard let cell else { return true }
        return (leaf.width - 2 * padding) / cell.width >= floor.columns
            && (leaf.height - strip - padding) / cell.height >= floor.rows
    }

    /// What a cut of `region` that takes `leaf` from `side` leaves, if the cut is clean and a gap wide.
    private func remainder(of region: Box, after leaf: Box, taking side: Side) -> Box? {
        switch side {
        case .left:
            guard leaf.x == region.x, leaf.y == region.y, leaf.height == region.height, leaf.maxX + gap <= region.maxX else { return nil }
            return Box(x: leaf.maxX + gap, y: region.y, width: region.maxX - leaf.maxX - gap, height: region.height)
        case .right:
            guard leaf.maxX == region.maxX, leaf.y == region.y, leaf.height == region.height, region.x + gap <= leaf.x else { return nil }
            return Box(x: region.x, y: region.y, width: leaf.x - gap - region.x, height: region.height)
        case .top:
            guard leaf.y == region.y, leaf.x == region.x, leaf.width == region.width, leaf.maxY + gap <= region.maxY else { return nil }
            return Box(x: region.x, y: leaf.maxY + gap, width: region.width, height: region.maxY - leaf.maxY - gap)
        case .bottom:
            guard leaf.maxY == region.maxY, leaf.x == region.x, leaf.width == region.width, region.y + gap <= leaf.y else { return nil }
            return Box(x: region.x, y: region.y, width: region.width, height: leaf.y - gap - region.y)
        }
    }

    /// A snapped cut takes the whole cells nearest the golden share, or the other rounding of that share
    /// when only the other one leaves both sides of the cut at the floor.
    private func shareProblem(_ taken: Int, of span: Int, vertical: Bool, snaps: Bool) -> String? {
        let smallest = cell == nil ? (vertical ? least.width : least.height) : 1
        guard taken >= smallest, span - taken >= smallest else { return "took \(taken) of \(span), leaving a side under \(smallest)" }
        let ideal = GoldenRatio.major * Double(span)
        let rounded = min(max(Int(ideal.rounded()), smallest), span - smallest)
        guard snaps, let cell else {
            return taken == rounded ? nil : "took \(taken) of \(span), not round(\(ideal))"
        }
        let chrome = vertical ? 2 * padding : strip + padding
        let unit = vertical ? cell.width : cell.height
        let total = (span - 2 * chrome) / unit
        let need = vertical ? floor.columns : floor.rows
        // The nearest whole cells to the golden share, or the other rounding when only that leaves both sides at the
        // floor, and a pixel rounding under the floor, since the leaf it takes would show no text.
        var expected = rounded
        if total >= 2 {
            let exact = (ideal - Double(chrome)) / Double(unit)
            func keeps(_ count: Int) -> Bool { count >= need && total - count >= need }
            var cells = min(max(Int(exact.rounded()), 1), total - 1)
            let other = Double(cells) > exact ? cells - 1 : cells + 1
            if !keeps(cells), abs(Double(other) - exact) < 1, keeps(other) { cells = other }
            if cells >= need { expected = chrome + unit * cells }
        }
        return taken == expected ? nil : "took \(taken) of \(span), not \(expected)"
    }

    private func leafProblems(_ leaves: [LeafLayout], snaps: Bool) -> [String] {
        var found: [String] = []
        for (k, leaf) in leaves.enumerated() {
            guard let frame = box(leaf.frame), let label = box(leaf.labelStrip), let grid = box(leaf.grid) else {
                found.append("leaf \(k) has a rect off the pixel grid")
                continue
            }
            if leaf.isMiniature {
                found += miniatureProblems(k, leaf, frame: frame, label: label, grid: grid)
                continue
            }
            if leaf.label != .strip { found.append("leaf \(k) shows \(leaf.label)") }
            let inner = Box(
                x: frame.x + padding,
                y: frame.y + strip,
                width: frame.width - 2 * padding,
                height: frame.height - strip - padding
            )
            let columns = cell.map { inner.width / $0.width } ?? 0
            let rows = cell.map { inner.height / $0.height } ?? 0
            let cells = cell.map {
                Box(x: inner.x, y: inner.y, width: columns * $0.width, height: rows * $0.height)
            } ?? inner
            if label != Box(x: frame.x + padding, y: frame.y, width: inner.width, height: strip) {
                found.append("leaf \(k) strip \(label)")
            }
            if grid != cells { found.append("leaf \(k) grid \(grid), expected \(cells)") }
            if leaf.columns != columns || leaf.rows != rows { found.append("leaf \(k) is \(leaf.columns) x \(leaf.rows)") }
            if cell != nil, columns < 1 || rows < 1 { found.append("leaf \(k) holds no cell") }
            guard k > 0, !leaves[k - 1].isMiniature else { continue }
            let before = leaves[k - 1]
            if leaf.columns > before.columns || leaf.rows > before.rows {
                found.append("leaf \(k) holds more cells than leaf \(k - 1)")
            }
            if !snaps, leaf.frame.width > before.frame.width || leaf.frame.height > before.frame.height {
                found.append("leaf \(k) is larger than leaf \(k - 1)")
            }
        }
        return found
    }

    /// A miniature's label and grid area, stated from the brief: the strip while it is as tall as the strip and holds
    /// the mark's place, the mark alone where the strip's mark sits while it clears the right and bottom edges by a
    /// gap, and nothing below that; the image fills what is left inside the padding, or a quarter of the shorter side.
    func miniatureProblems(_ k: Int, _ leaf: LeafLayout, frame: Box, label: Box, grid: Box) -> [String] {
        var found: [String] = []
        let fits = frame.width >= padding + mark + gap && 2 * frame.height >= strip + mark + gap * 2
        let expected: LabelForm = !fits ? .none : (frame.height >= strip ? .strip : .mark)
        if leaf.label != expected { found.append("miniature \(k) \(frame) shows \(leaf.label), not \(expected)") }
        let strips: Box = switch expected {
        case .strip: Box(x: frame.x + padding, y: frame.y, width: max(frame.width - 2 * padding, 0), height: strip)
        case .mark: Box(x: frame.x + padding, y: frame.y, width: mark, height: strip)
        case .none: Box(x: frame.x + padding, y: frame.y, width: 0, height: 0)
        }
        if label != strips { found.append("miniature \(k) strip \(label), not \(strips)") }
        let inset = min(padding, frame.width / 4, frame.height / 4)
        let top = expected == .strip ? strip : inset
        let area = Box(x: frame.x + inset, y: frame.y + top, width: frame.width - 2 * inset, height: max(frame.height - top - inset, 0))
        if grid != area { found.append("miniature \(k) grid \(grid), not \(area)") }
        if leaf.columns != 0 || leaf.rows != 0 { found.append("miniature \(k) holds cells") }
        return found
    }
}
