import CoreGraphics

/// Both styles give the first leaf the left of the canvas at full height and the second the top of
/// the column beside it, on every canvas. `spiral` then divides each remainder along its longer side
/// and gives its leaf the next side clockwise that the cut allows, so on most canvases the leaves run
/// left, top, right, bottom, left and around again. `stacked` divides every later remainder's height,
/// so each leaf stacks down the right column. At the same rounding the two agree up to three leaves.
public enum SplitStyle: Sendable, CaseIterable {
    case spiral
    case stacked
}

/// `pixel` rounds each cut's golden share to a whole device pixel. `cell` rounds it to the nearest whole
/// cells, or the other way when only that keeps both sides at the floor, so a leaf holds its grid with
/// no slack across its cut. A canvas that would show fewer leaves this way than under `pixel`, in either
/// style, lays out under `pixel` in both. Without a cell size, `cell` lands on pixels.
public enum SplitRounding: Sendable, CaseIterable {
    case pixel
    case cell
}

/// The smallest grid that counts a leaf toward the cap. Values under 1 count as 1.
public struct LeafFloor: Sendable, Equatable {
    public var columns: Int
    public var rows: Int

    public init(columns: Int, rows: Int) {
        self.columns = columns
        self.rows = rows
    }

    public static let standard = LeafFloor(columns: 45, rows: 8)
}

/// The card geometry from the canvas rounds, in points. `inset` is the window's margin around the
/// content rect, `gap` parts the sidebar from the canvas and each leaf from the next, `padding` runs
/// inside each leaf on its left, right and bottom, and `strip` is the label strip across each leaf's top.
/// `mark` is the state mark's width, which decides how small a miniature may be and still show it. Each
/// rounds to whole device pixels at the layout's scale, as the window does. A value under 0 or not finite
/// counts as 0, and one too large for any window leaves no room instead of failing.
public struct LayoutMetrics: Sendable, Equatable {
    public var inset: CGFloat
    public var gap: CGFloat
    public var padding: CGFloat
    public var strip: CGFloat
    public var mark: CGFloat

    public init(inset: CGFloat = 10, gap: CGFloat = 10, padding: CGFloat = 20, strip: CGFloat = 48, mark: CGFloat = 7) {
        self.inset = inset
        self.gap = gap
        self.padding = padding
        self.strip = strip
        self.mark = mark
    }

    public static let standard = LayoutMetrics()
}

/// `window` is the window's size in points after the full-screen safe area. `scale` rounds to a whole
/// number, which must fall from 1 to 8. `cell` is in points and must be a whole number of device
/// pixels each way at that scale, the cell the renderer draws: round Core Text's advance and line
/// height first, as Ghostty does. Any other cell is `invalidCell`, never silently rounded. With a cell,
/// leaves report their grid, the leaves whose slot keeps the floor show text, and the ones that cannot are miniatures.
/// A leaf count above the cap is `canvasTooSmall`. Without a cell the layout cuts as many leaves as the
/// canvas can hold, shows no miniatures, and its cap is 3 at most.
/// `activeIndex` names the active leaf's slot, which is 0 in version 1 and must be 0 with no leaves.
/// `showsSidebar` is true unless the sidebar is hidden. A hidden sidebar takes no width and leaves no gap: the canvas
/// is the whole content rect, and the sidebar's rect is empty at that rect's left edge.
public struct LayoutInput: Sendable, Equatable {
    public var window: CGSize
    public var leafCount: Int
    public var activeIndex: Int
    public var cell: CGSize?
    public var scale: CGFloat
    public var style: SplitStyle
    public var rounding: SplitRounding
    public var metrics: LayoutMetrics
    public var showsSidebar: Bool

    public static let maxLeaves = 64
    /// The most leaves the canvas holds, text leaves and miniatures together.
    public static let maxFrames = 10
    public static let maxPixels = 1 << 20

    public init(
        window: CGSize,
        leafCount: Int,
        activeIndex: Int = 0,
        cell: CGSize? = nil,
        scale: CGFloat,
        style: SplitStyle = .spiral,
        rounding: SplitRounding = .cell,
        metrics: LayoutMetrics = .standard,
        showsSidebar: Bool = true
    ) {
        self.window = window
        self.leafCount = leafCount
        self.activeIndex = activeIndex
        self.cell = cell
        self.scale = scale
        self.style = style
        self.rounding = rounding
        self.metrics = metrics
        self.showsSidebar = showsSidebar
    }
}
