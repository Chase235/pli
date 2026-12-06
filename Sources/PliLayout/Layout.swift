import CoreGraphics

public func layout(_ input: LayoutInput, floor: LeafFloor = .standard) -> LayoutOutput {
    guard let scale = Pixels.scale(input.scale) else { return .failed(.invalidScale) }
    guard let width = Pixels.window(input.window.width, scale: scale),
          let height = Pixels.window(input.window.height, scale: scale)
    else { return .failed(.invalidWindow) }
    var cell: PixelSize?
    if let points = input.cell {
        guard let cellWidth = Pixels.cell(points.width, scale: scale),
              let cellHeight = Pixels.cell(points.height, scale: scale)
        else { return .failed(.invalidCell) }
        cell = PixelSize(width: cellWidth, height: cellHeight)
    }
    let metrics = PixelMetrics(input.metrics, scale: scale)
    func engine(_ rounding: SplitRounding) -> Engine {
        Engine(width: width, height: height, scale: scale, cell: cell, style: input.style, rounding: rounding,
               floor: floor, metrics: metrics, showsSidebar: input.showsSidebar)
    }
    var chosen = engine(input.rounding)
    // A snapped cut can turn a later remainder the other way and lose a leaf pixel rounding keeps, whether it
    // shows text or a miniature. Either style's loss sends both to pixels, so the two keep agreeing up to three
    // leaves.
    var capacities = chosen.capacities()
    if chosen.snaps {
        let pixel = engine(.pixel)
        let loses = SplitStyle.allCases.contains { style in
            var snapped = chosen, unsnapped = pixel
            snapped.style = style
            unsnapped.style = style
            let (snappedCaps, pixelCaps) = (snapped.capacities(), unsnapped.capacities())
            return pixelCaps.text > snappedCaps.text || pixelCaps.frames > snappedCaps.frames
        }
        if loses {
            chosen = pixel
            capacities = chosen.capacities()
        }
    }
    var output = LayoutOutput(
        sidebar: chosen.points(chosen.sidebar),
        canvas: chosen.points(chosen.canvas),
        leaves: [],
        activeIndex: 0,
        cap: capacities.frames,
        textCap: capacities.text,
        issue: nil
    )
    guard (0...LayoutInput.maxLeaves).contains(input.leafCount) else {
        output.issue = .invalidLeafCount
        return output
    }
    guard input.activeIndex >= 0, input.activeIndex < max(input.leafCount, 1) else {
        output.issue = .activeIndexOutOfRange
        return output
    }
    guard let leaves = chosen.leaves(count: input.leafCount) else {
        output.issue = .canvasTooSmall
        return output
    }
    output.leaves = leaves
    output.activeIndex = input.activeIndex
    return output
}

extension LayoutOutput {
    static func failed(_ issue: LayoutIssue) -> LayoutOutput {
        LayoutOutput(sidebar: .zero, canvas: .zero, leaves: [], activeIndex: 0, cap: 0, textCap: 0, issue: issue)
    }
}
