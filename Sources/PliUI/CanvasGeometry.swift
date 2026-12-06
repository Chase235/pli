import CoreGraphics
import PliDesign
import PliLayout
import PliProtocol

/// One cell in device pixels at a backing scale.
public struct CellPixels: Hashable, Sendable {
    public var width: Int
    public var height: Int
    public var scale: CGFloat

    public init(width: Int, height: Int, scale: CGFloat) {
        self.width = width
        self.height = height
        self.scale = scale
    }

    var points: CGSize? {
        guard width > 0, height > 0, scale.isFinite, scale > 0 else { return nil }
        return CGSize(width: CGFloat(width) / scale, height: CGFloat(height) / scale)
    }
}

/// Where one on-canvas session draws. `size` is nil when the leaf holds no whole cell or its grid does not fit the
/// protocol's 16-bit sizes, and for a miniature, which draws no terminal.
public struct LeafPlacement: Equatable, Sendable {
    public var session: SessionID
    public var slot: Int
    public var layout: LeafLayout
    public var size: TerminalSize?
    public var surfacePixels: (width: Int, height: Int)? {
        guard let size else { return nil }
        return (Int(size.columns) * Int(size.cellWidth), Int(size.rows) * Int(size.cellHeight))
    }

    /// Whether this frame is a miniature, a card with its last image and as much of its label as fits (SPEC 5).
    public var isMiniature: Bool { layout.isMiniature }
}

/// The layout engine's answer for the canvas, with each slot named by the session that fills it. `cap` is how many
/// frames the canvas holds, and `textCap` how many of them can all show their text at this size. With the sidebar
/// hidden the canvas is the whole content rect, and `sidebar` is where its card rests: the size it has when it shows,
/// just past the window's left edge (SPEC 5 and 12).
public struct CanvasGeometry: Equatable, Sendable {
    public var showsSidebar: Bool
    public var sidebar: CGRect
    public var canvas: CGRect
    public var placements: [LeafPlacement]
    public var cap: Int
    public var textCap: Int
    public var cell: CellPixels

    public init(window: CGSize, cell: CellPixels, sessions: [SessionID], showsSidebar: Bool = true) {
        self.cell = cell
        self.showsSidebar = showsSidebar
        guard let points = cell.points else {
            (sidebar, canvas, placements, cap, textCap) = (.zero, .zero, [], 0, 0)
            return
        }
        let output = PliLayout.layout(
            LayoutInput(window: window, leafCount: sessions.count, cell: points, scale: cell.scale, showsSidebar: showsSidebar))
        if showsSidebar {
            sidebar = output.sidebar
        } else {
            let card = PliLayout.layout(LayoutInput(window: window, leafCount: 0, cell: points, scale: cell.scale)).sidebar
            sidebar = card.offsetBy(dx: -card.maxX - Metrics.Sidebar.slideClearance, dy: 0)
        }
        canvas = output.canvas
        cap = output.cap
        textCap = output.textCap
        guard output.issue == nil, output.leaves.count == sessions.count else {
            placements = []
            return
        }
        placements = zip(sessions, output.leaves).enumerated().map { slot, pair in
            LeafPlacement(session: pair.0, slot: slot, layout: pair.1, size: Self.size(pair.1, cell))
        }
    }

    public func placement(for session: SessionID) -> LeafPlacement? {
        placements.first { $0.session == session }
    }

    private static func size(_ leaf: LeafLayout, _ cell: CellPixels) -> TerminalSize? {
        guard !leaf.isMiniature, let columns = UInt16(exactly: leaf.columns), let rows = UInt16(exactly: leaf.rows),
              let width = UInt16(exactly: cell.width), let height = UInt16(exactly: cell.height)
        else { return nil }
        return TerminalSize(columns: columns, rows: rows, cellWidth: width, cellHeight: height)
    }
}
