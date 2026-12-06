import AppKit
import PliDesign
import PliState
import QuartzCore

/// One frame's layers: a card with the label strip and the terminal's host layer inside it, and the lift. `root` is
/// the layer that carries the 2 pt rise on its `sublayerTransform`, which AppKit leaves alone while it resets a view's
/// own `transform` (SPEC 12.2): a leaf view's backing layer in the app, a plain layer in a capture. The card sits in
/// `root`, or is the layer of a view that does.
///
/// Everything here is a fixed layer. Tone, edge, scrim and shadow change by opacity, the rise by translation, and
/// each rides an additive spring or cuts. Nothing loops, so nothing runs once a move settles.
@MainActor
final class LeafCard {
    let root: CALayer
    let card: CardLayer
    /// Where the terminal's layer goes, inside the padding below the strip. It sits in the card's faded content.
    let surface = QuietLayer()
    let strip: LabelStrip

    /// The palette it draws in. A change recolors every part at once.
    var appearance: Appearance = .graphite {
        didSet {
            guard appearance != oldValue else { return }
            card.appearance = appearance
            strip.appearance = appearance
        }
    }

    /// The active frame: its hairline turns `hairlineActive`, the accent edge shows and its content stops fading.
    /// Both cut, never animate (SPEC 12.2).
    var isActive = false {
        didSet {
            guard isActive != oldValue else { return }
            card.isActive = isActive
            card.setFades(!isActive)
        }
    }

    /// The backing scale of the screen it sits on.
    var scale: CGFloat = 2 {
        didSet {
            guard scale != oldValue else { return }
            card.shadowScale = scale
            strip.scale = scale
        }
    }

    private(set) var isLifted = false

    init(root: CALayer, card: CardLayer) {
        self.root = root
        self.card = card
        card.shadowStyle = .slice
        card.setFades(true)
        strip = LabelStrip(content: card.content, steady: card.steadyContent)
        // A frame's layers run top down, which turns a layer's image over, and the renderer's IOSurface must show
        // upright. The host turns it back, as an unflipped view under a flipped one did.
        surface.isGeometryFlipped = true
        card.content.addSublayer(surface)
    }

    /// Places the label strip and the terminal's host layer, given in the card's coordinates from its top left. A
    /// miniature's host is the area its image fills.
    func place(strip stripRect: CGRect, grid: CGRect) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        surface.frame = grid
        CATransaction.commit()
        strip.layout(in: stripRect)
    }

    /// Lifts or settles the frame (SPEC 11.2). Fill, edge, scrim and shadow crossfade, and the card rises
    /// `Metrics.liftRise` on its root's `sublayerTransform`, on the relayout spring going up and the exit spring coming
    /// down, or all at once with no rise when `animated` is false.
    func setLifted(_ lifted: Bool, animated: Bool) {
        guard lifted != isLifted else { return }
        isLifted = lifted
        let spring: Spring? = animated ? (lifted ? Motion.relayout : Motion.exit) : nil
        card.setLevel(lifted ? .lifted : .rest, spring: spring)
        // The layer tree runs top down, so a rise is a move toward smaller y.
        root.move("sublayerTransform.translation.y", to: lifted && animated ? -Metrics.liftRise : 0, spring: spring)
    }

    /// Ends every spring in flight, leaving each layer at its model value, for a capture of a lift that has settled.
    func finishMotion() {
        func clear(_ layer: CALayer) {
            layer.removeAllAnimations()
            for sublayer in layer.sublayers ?? [] { clear(sublayer) }
        }
        clear(root)
    }
}
