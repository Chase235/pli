import CoreGraphics

/// What a slot shows. A `text` leaf shows its terminal under its label strip. A `miniature` is a slot under the
/// floor: a card that holds the terminal's last image, scaled down into its grid area, and whatever of the label
/// strip its size allows (``LabelForm``).
public enum LeafKind: Sendable, Equatable {
    case text
    case miniature
}

/// What of the label strip a leaf shows. A text leaf always shows `strip`. A miniature shows the whole `strip`
/// (mark, name and number, the name truncating) while it is as tall as the strip and wide enough for the mark,
/// `mark` alone where the strip's mark sits while that fits, and `none` below that.
public enum LabelForm: Sendable, Equatable {
    case strip
    case mark
    case none
}

/// One leaf in points. `labelStrip` is the leaf's top, `metrics.strip` tall and inside its left and
/// right padding, and the state mark, name and number center on its midline. For a miniature that shows the mark
/// alone it is the strip the mark sits in, which runs past the leaf's foot, and with no label it is empty. `grid`
/// holds the whole cells inside the padding below the strip, from the top left, so slack falls right and bottom
/// as in Ghostty. Without a cell size the strip keeps its height, `grid` is the padded area below it, and
/// `columns` and `rows` are 0. A miniature's `grid` is the area its image fills from the top left, with `columns`
/// and `rows` 0.
public struct LeafLayout: Sendable, Equatable {
    public var frame: CGRect
    public var labelStrip: CGRect
    public var grid: CGRect
    public var columns: Int
    public var rows: Int
    public var kind: LeafKind = .text
    public var label: LabelForm = .strip

    public var isMiniature: Bool { kind == .miniature }
}

/// Why a layout holds no leaves. Checks run in case order and the first failure is reported.
public enum LayoutIssue: Error, Sendable, Equatable, CaseIterable {
    case invalidScale
    case invalidWindow
    case invalidCell
    case invalidLeafCount
    case activeIndexOutOfRange
    case canvasTooSmall
}

/// Rects are in points with the origin at the window's top left and y growing down, as in a flipped
/// view. The sidebar card and the canvas share the content rect, one gap apart. Leaves run in spiral
/// order, text leaves first and miniatures after them, and no text leaf holds more columns or rows than the
/// one before it. `cap` is the most leaves the canvas can show: the largest count up to 10 at which every leaf
/// is at least one device pixel each way after its gaps, every count under it laying out too, at least 1 when
/// one leaf fits at all, 0 when none does, and 3 at most without a cell size. `textCap` is the most leaves that
/// all show their text, the largest count whose every leaf keeps the floor, and equals `cap` without a
/// cell size. Both depend on the window, cell, scale, style, rounding, metrics and floor, never on the
/// leaf count or the active index.
public struct LayoutOutput: Sendable, Equatable {
    public var sidebar: CGRect
    public var canvas: CGRect
    public var leaves: [LeafLayout]
    public var activeIndex: Int
    public var cap: Int
    public var textCap: Int
    public var issue: LayoutIssue?

    public var activeLeaf: LeafLayout? {
        leaves.indices.contains(activeIndex) ? leaves[activeIndex] : nil
    }
}
