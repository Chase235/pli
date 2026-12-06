import AppKit
import PliDesign
import QuartzCore

/// The window's dot grid (SPEC 8.5): 1.5 pt dots on a 16 pt pitch in `grid`, on `bg`, counted from the layer's top
/// left. It is one small tile the compositor repeats, so it is built once and never redrawn while the appearance
/// and the backing scale hold. A resize only changes how many times the tile repeats. The tile carries the ground,
/// so the layer is opaque and nothing blends under the cards.
public final class DotGridLayer: CALayer {
    /// The palette it draws in. A change builds the tile again.
    public var appearance: Appearance = .graphite {
        didSet { if appearance != oldValue { rebuild() } }
    }

    /// The backing scale of the screen it sits on. A change builds the tile again.
    public var scale: CGFloat = 2 {
        didSet { if scale != oldValue { rebuild() } }
    }

    /// How many tiles this layer has drawn, for a test to count.
    public private(set) var tileBuilds = 0

    public override init() {
        super.init()
        isOpaque = true
        rebuild()
    }

    /// Core Animation copies the layer for its presentation tree.
    public override init(layer: Any) {
        let model = layer as? DotGridLayer
        appearance = model?.appearance ?? .graphite
        scale = model?.scale ?? 2
        tileBuilds = model?.tileBuilds ?? 0
        super.init(layer: layer)
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { nil }

    public override func action(forKey event: String) -> (any CAAction)? { nil }

    private func rebuild() {
        tileBuilds += 1
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        contentsScale = scale
        let tile = Self.tile(appearance, scale: scale)
        let pitch = Metrics.DotGrid.pitch
        backgroundColor = NSColor(patternImage: NSImage(cgImage: tile, size: NSSize(width: pitch, height: pitch))).cgColor
        CATransaction.commit()
    }

    /// One pitch square with a dot at its middle, so the grid's dots fall at 8 pt plus whole pitches from the corner.
    static func tile(_ appearance: Appearance, scale: CGFloat) -> CGImage {
        let side = max(1, Int((Metrics.DotGrid.pitch * scale).rounded()))
        let tokens = appearance.tokens
        let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let context = CGContext(
            data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
        context.setFillColor(tokens[.bg])
        context.fill(CGRect(x: 0, y: 0, width: side, height: side))
        context.setFillColor(tokens[.grid])
        let dot = Metrics.DotGrid.dot * scale
        let middle = CGFloat(side) / 2
        context.fillEllipse(in: CGRect(x: middle - dot / 2, y: middle - dot / 2, width: dot, height: dot))
        return context.makeImage()!
    }
}

/// Hosts the dot grid behind every card. It is flipped, so the pattern counts from the window's top left, and it
/// lets clicks through to the views above it.
@MainActor
public final class DotGridView: NSView {
    public let grid = DotGridLayer()

    /// The palette it draws in. NSView's own `appearance` is AppKit's.
    public var palette: Appearance {
        get { grid.appearance }
        set { grid.appearance = newValue }
    }

    /// The backing scale of the screen it sits on.
    public var backingScale: CGFloat {
        get { grid.scale }
        set { grid.scale = newValue }
    }

    public override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.addSublayer(grid)
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { nil }

    public override var isFlipped: Bool { true }
    public override func hitTest(_ point: NSPoint) -> NSView? { nil }

    public override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        grid.frame = bounds
        CATransaction.commit()
    }
}
