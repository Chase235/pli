import CoreGraphics
import PliDesign
import QuartzCore

/// The plate under the logo, the foot of the sidebar card (SPEC 11.4). It spans the card's width and runs to its
/// bottom edge, takes the card's continuous bottom corners and keeps a straight top edge. It is drawn in the opposite
/// palette's `surface`, with the logo in that palette's `text`. Under the pointer or focus the logo runs its session
/// once in the palette's `accentText` and holds it (SPEC 11.5).
///
/// It sits in the card's own layer stack, so the card's shape clips it. The plate itself never animates, nothing is
/// rasterized and nothing runs while the logo rests.
final class WordmarkPlate: QuietLayer {
    /// The plate's own shape, in plate coordinates.
    let foot = QuietShapeLayer()
    let wordmark = WordmarkLayer()

    /// The sidebar's palette. The plate draws in the other one.
    var palette: Appearance = .graphite {
        didSet { if palette != oldValue { recolor() } }
    }

    /// The logo under the pointer or the keyboard's focus (SPEC 11.5).
    var isHighlighted = false {
        didSet { wordmark.isHighlighted = isHighlighted }
    }

    private var placed: (size: CGSize, top: CGFloat)?

    override init() {
        super.init()
        addSublayer(foot)
        addSublayer(wordmark)
        recolor()
    }

    override init(layer: Any) {
        super.init(layer: layer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    /// Where the plate sits in a card `card` points across, counted from the card's top left: the formula's height up
    /// from the bottom edge, its top edge moved to the nearest device pixel so the straight edge is not soft. A card
    /// shorter than the plate is covered whole.
    static func rect(in card: CGSize, scale: CGFloat) -> CGRect {
        let height = min(card.height, Metrics.Plate.height)
        let top = ((card.height - height) * scale).rounded() / scale
        return CGRect(x: 0, y: top, width: card.width, height: card.height - top)
    }

    /// The logo's top left in a plate `plate` points across, which puts its optical center at the plate's center.
    static func wordmarkOrigin(in plate: CGSize) -> CGPoint {
        let center = Metrics.Plate.opticalCenter
        return CGPoint(x: plate.width / 2 - center.x, y: plate.height / 2 - center.y)
    }

    /// Lays the plate out for a card of `size` at `scale` pixels to the point.
    func place(in size: CGSize, scale: CGFloat) {
        let rect = Self.rect(in: size, scale: scale)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        frame = rect
        foot.frame = CGRect(origin: .zero, size: rect.size)
        if placed?.size != size || placed?.top != rect.minY {
            placed = (size, rect.minY)
            foot.path = CardShape.foot(cardSize: size, top: rect.minY, radius: Metrics.cardRadius)
        }
        wordmark.frame = CGRect(origin: Self.wordmarkOrigin(in: rect.size), size: wordmark.bounds.size)
        CATransaction.commit()
    }

    private func recolor() {
        let tokens = palette.opposite.tokens
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        foot.fillColor = tokens[.surface]
        wordmark.appearance = palette.opposite
        CATransaction.commit()
    }
}
