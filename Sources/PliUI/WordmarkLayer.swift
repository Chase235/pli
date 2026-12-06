import PliDesign
import QuartzCore

/// The owner's pli wordmark (SPEC 11.4), drawn as a vector shape from the paths of `Resources/pli-wordmark.svg`, so
/// it stays crisp at every scale. Its bounds are the drawing's, 47.05 x 35.36 pt, from the cap line down. It fills in
/// `text` of the palette it is given, recolors at once on a change and never animates.
public final class WordmarkLayer: CAShapeLayer {
    /// The palette it draws in.
    public var appearance: Appearance = .graphite {
        didSet { if appearance != oldValue { recolor() } }
    }

    /// Under the pointer or the keyboard's focus the glyph takes `accentText` (SPEC 11.5).
    public var isHighlighted = false {
        didSet { if isHighlighted != oldValue { recolor() } }
    }

    private func recolor() {
        fillColor = appearance.tokens[isHighlighted ? .accentText : .text]
    }

    /// The `d` attribute of each path in the source drawing, the p, the l and the i, as the file writes them.
    static let pathData = [
        "M46.1672 4.81692H39.8211L40.7003 0H47.0464L46.1672 4.81692ZM41.809 28.2898H35.4629L39.4005 7.07246H45.7466L41.809 28.2898Z",
        "M32.3991 28.2898H26.053L31.2904 0H37.6365L32.3991 28.2898Z",
        "M6.3461 35.3622H0L5.23744 7.07237H11.2012L10.7807 9.40437H10.8954C12.8833 7.3782 15.2918 6.34601 18.0443 6.34601C23.3582 6.34601 26.4931 9.74844 26.4931 15.3682C26.4931 22.9376 20.4146 29.0161 13.8773 29.0161C11.4689 29.0161 9.48092 28.328 7.98997 26.3783L6.3461 35.3622ZM20.0705 16.7062C20.0705 14.1066 18.3884 12.2716 15.6359 12.2716C12.3481 12.2716 9.25154 15.3299 9.25154 18.6941C9.25154 21.332 11.0866 23.0905 13.6479 23.0905C17.0504 23.0905 20.0705 19.9557 20.0705 16.7062Z",
    ]

    private static let drawing: [[SVGPathData.Element]] = pathData.map { (try? SVGPathData.parse($0)) ?? [] }

    private static func outline() -> CGMutablePath {
        let path = CGMutablePath()
        for elements in drawing { path.addPath(SVGPathData.path(elements)) }
        return path
    }

    private var upright: Bool?

    public override init() {
        super.init()
        let path = Self.outline()
        let box = path.boundingBoxOfPath
        bounds = CGRect(x: 0, y: 0, width: box.maxX, height: box.maxY)
        fillRule = .nonZero
        fillColor = appearance.tokens[.text]
        self.path = path
        setNeedsLayout()
    }

    /// Core Animation copies the layer for its presentation tree.
    public override init(layer: Any) {
        appearance = (layer as? WordmarkLayer)?.appearance ?? .graphite
        isHighlighted = (layer as? WordmarkLayer)?.isHighlighted ?? false
        super.init(layer: layer)
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { nil }

    public override func action(forKey event: String) -> (any CAAction)? { nil }

    /// The drawing runs top down, so an unflipped tree turns it over to stand upright.
    public override func layoutSublayers() {
        super.layoutSublayers()
        let down = contentsAreFlipped()
        guard upright != down else { return }
        upright = down
        var turn = down ? CGAffineTransform.identity : CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: bounds.height)
        path = Self.outline().copy(using: &turn)
    }
}
