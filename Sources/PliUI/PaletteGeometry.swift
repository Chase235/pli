import CoreGraphics
import PliDesign

/// Where the palette's parts sit inside its card, top down (SPEC 13): the header, the field with a hairline under it,
/// then the rows on a fixed pitch. The card grows and shrinks with the matches, up to ``Metrics/CommandPalette/maxRows``
/// rows, and holds one line when nothing matches so "No matches" has a place.
struct PaletteGeometry: Equatable {
    typealias Metric = Metrics.CommandPalette

    let width: CGFloat
    /// How many rows the list shows now.
    let rowCount: Int

    /// The card for a host of this size: centered, its top a fixed fraction of the way down.
    static func cardFrame(in host: CGSize, matches: Int) -> CGRect {
        let geometry = PaletteGeometry(width: width(in: host.width), matches: matches)
        return CGRect(
            x: ((host.width - geometry.width) / 2).rounded(), y: (host.height * Metric.top).rounded(), width: geometry.width,
            height: geometry.height)
    }

    static func width(in host: CGFloat) -> CGFloat {
        max(0, min(Metric.maxWidth, host - 2 * Metrics.inset))
    }

    init(width: CGFloat, matches: Int) {
        self.width = width
        rowCount = max(1, min(matches, Metric.maxRows))
    }

    var headerRect: CGRect {
        CGRect(x: Metric.padding, y: Metric.padding, width: width - 2 * Metric.padding, height: Metric.headerHeight)
    }

    var fieldRect: CGRect {
        CGRect(x: Metric.padding, y: headerRect.maxY, width: width - 2 * Metric.padding, height: Metric.fieldHeight)
    }

    /// The hairline under the field, the width of the card inside its padding.
    var separatorRect: CGRect {
        CGRect(x: Metric.padding, y: fieldRect.maxY - Metrics.hairline, width: fieldRect.width, height: Metrics.hairline)
    }

    var listRect: CGRect {
        CGRect(x: 0, y: fieldRect.maxY, width: width, height: listHeight)
    }

    var listHeight: CGFloat {
        2 * Metric.listInset + CGFloat(rowCount) * Metric.rowHeight + CGFloat(rowCount - 1) * Metric.rowGap
    }

    var height: CGFloat { listRect.maxY }

    /// A row's rectangle in the list's own coordinates.
    func rowRect(_ index: Int) -> CGRect {
        CGRect(
            x: Metric.listInset, y: Metric.listInset + CGFloat(index) * Metric.rowPitch, width: width - 2 * Metric.listInset,
            height: Metric.rowHeight)
    }

    /// The row under a point in the list's coordinates. The gap between rows belongs to the row above it.
    func row(at point: CGPoint) -> Int? {
        guard point.y >= Metric.listInset, point.x >= 0, point.x <= width else { return nil }
        let index = Int((point.y - Metric.listInset) / Metric.rowPitch)
        return index < rowCount ? index : nil
    }
}
