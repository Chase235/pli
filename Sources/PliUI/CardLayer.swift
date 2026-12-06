import PliDesign
import QuartzCore

/// The card every surface sits on: the sidebar, each frame and the overlay (SPEC 8.5 and 15.4). From the bottom up:
/// the shadow plates of each level, the fill and the lifted fill, the hairline and the active hairline, the top
/// highlight, ``content``, the scrim that fades it, ``steadyContent``, and the active edge.
///
/// Every part is a fixed layer. A level, a lift or a fade moves only opacities, which crossfade on a spring when the
/// caller passes one and cut otherwise. Nothing animates on its own, and nothing is rasterized. Each shadow plate
/// casts from a `shadowPath` of the card's continuous outline, never from layer alpha, and takes its shadow only once
/// the card has joined a parent, so a tree AppKit sets up cannot reset it. The content fades under a scrim in the
/// card's tone, never by group opacity, so the card and its shadow stay whole.
///
/// Every part sits in one stack that runs top down whether the tree above the card is flipped or not, so ``content``,
/// ``steadyContent`` and ``scrimFrame`` always count y down from the card's top. The card moves its parts to its
/// bounds at once: a caller that moves the bounds on a spring moves the parts with them.
public final class CardLayer: CALayer {
    /// How the rest and lifted shadows are drawn. Both come from an explicit shape, never from layer alpha.
    public enum ShadowStyle: Sendable {
        /// Each plate casts from a `shadowPath` of the card's outline. A path keeps the size it was set at, so this
        /// is for a card that holds still or changes size at once, such as the sidebar.
        case path
        /// Each plate shows a baked nine-slice image that follows the card's size, so a card that resizes on a spring
        /// takes its shadow along (``ShadowSlice``). The overlay keeps its path plates, which never resize.
        case slice
    }

    /// The palette it draws in. A change recolors every part at once.
    public var appearance: Appearance = .graphite {
        didSet {
            guard appearance != oldValue else { return }
            recolor()
            setOpacities(spring: nil)
        }
    }

    /// The active frame's card: the hairline turns `hairlineActive` and the accent edge shows. It cuts on the
    /// keystroke and never animates (SPEC 12.2).
    public var isActive = false {
        didSet {
            guard isActive != oldValue else { return }
            accent.move("opacity", to: isActive ? 1 : 0, spring: nil)
            activeHairline.move("opacity", to: activeHairlineOpacity, spring: nil)
        }
    }

    public var shadowStyle: ShadowStyle = .path {
        didSet {
            guard shadowStyle != oldValue else { return }
            for plate in plates.values.flatMap({ $0 }) {
                plate.contents = nil
                plate.shadowOpacity = 0
                plate.shadowPath = nil
            }
            setNeedsLayout()
            if shadowsJoined { castShadows() }
        }
    }

    /// The backing scale the baked shadows are drawn at, for ``ShadowStyle/slice``.
    public var shadowScale: CGFloat = 2 {
        didSet { if shadowScale != oldValue, shadowsJoined { castShadows() } }
    }

    public private(set) var level: Elevation = .rest
    /// Whether ``content`` sits under the scrim, as an inactive frame's does.
    public private(set) var fades = false

    /// What the scrim fades: a frame's terminal and the text of its label strip.
    public let content: CALayer
    /// Above the scrim, never faded: a frame's state mark, so a ring that needs the user stays bright.
    public let steadyContent: CALayer
    /// Where the scrim lies, counted top down from the card's top left. Nil covers the inside of the hairline.
    public var scrimFrame: CGRect? {
        didSet { if scrimFrame != oldValue { setNeedsLayout() } }
    }

    /// Holds every part, flipped as the tree needs so it always runs top down.
    let stack: CALayer
    let plates: [Elevation: [CALayer]]
    let fill: CALayer
    let liftedFill: CALayer
    let hairline: CALayer
    let activeHairline: CALayer
    let highlight: CALayer
    let scrim: CALayer
    let accent: CALayer
    /// The top corner shapes of the bands, for the radius the card last had.
    private var corners: (radius: CGFloat, highlight: CGPath, accent: CGPath)
    /// The card's corner radius at its current size: 12 pt, or half its shorter side when that is less.
    public private(set) var cornerRadiusInUse = Metrics.cardRadius
    private var shadowsJoined = false

    public override init() {
        let depth = Appearance.graphite.depth
        plates = Dictionary(uniqueKeysWithValues: Elevation.allCases.map { level in
            (level, depth[level].map { _ in QuietLayer() as CALayer })
        })
        stack = QuietLayer()
        fill = QuietLayer()
        liftedFill = QuietLayer()
        hairline = QuietLayer()
        activeHairline = QuietLayer()
        highlight = QuietLayer()
        content = QuietLayer()
        scrim = QuietLayer()
        steadyContent = QuietLayer()
        accent = QuietLayer()
        let radius = Metrics.cardRadius, inner = Metrics.cardRadius - Metrics.hairline
        corners = (
            radius,
            CardShape.topCorner(radius: inner, depth: depth.highlight.width),
            CardShape.topCorner(radius: radius, depth: Metrics.activeEdge)
        )
        super.init()
        masksToBounds = false
        addSublayer(stack)
        for level in Elevation.allCases {
            for plate in plates[level] ?? [] { stack.addSublayer(plate) }
        }
        for layer in [fill, liftedFill, hairline, activeHairline] {
            layer.cornerRadius = radius
            layer.cornerCurve = .continuous
            stack.addSublayer(layer)
        }
        hairline.borderWidth = Metrics.hairline
        activeHairline.borderWidth = Metrics.hairline
        scrim.cornerRadius = inner
        scrim.cornerCurve = .continuous
        for band in [highlight, accent] {
            band.addSublayer(QuietShapeLayer())
            band.addSublayer(QuietLayer())
            band.addSublayer(QuietShapeLayer())
        }
        for layer in [highlight, content, scrim, steadyContent, accent] { stack.addSublayer(layer) }
        recolor()
        setOpacities(spring: nil)
        setNeedsLayout()
    }

    /// Core Animation copies the card for its presentation tree. The copy shares the model's parts and never lays
    /// them out.
    public override init(layer: Any) {
        let model = layer as? CardLayer
        stack = model?.stack ?? CALayer()
        plates = model?.plates ?? [:]
        fill = model?.fill ?? CALayer()
        liftedFill = model?.liftedFill ?? CALayer()
        hairline = model?.hairline ?? CALayer()
        activeHairline = model?.activeHairline ?? CALayer()
        highlight = model?.highlight ?? CALayer()
        content = model?.content ?? CALayer()
        scrim = model?.scrim ?? CALayer()
        steadyContent = model?.steadyContent ?? CALayer()
        accent = model?.accent ?? CALayer()
        corners = model?.corners ?? (Metrics.cardRadius, CGMutablePath(), CGMutablePath())
        cornerRadiusInUse = model?.cornerRadiusInUse ?? Metrics.cardRadius
        appearance = model?.appearance ?? .graphite
        shadowStyle = model?.shadowStyle ?? .path
        shadowScale = model?.shadowScale ?? 2
        isActive = model?.isActive ?? false
        level = model?.level ?? .rest
        fades = model?.fades ?? false
        scrimFrame = model?.scrimFrame
        super.init(layer: layer)
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { nil }

    public override func action(forKey event: String) -> (any CAAction)? { nil }

    /// AppKit flips the layer it hosts to match its view, so the stack turns over with it.
    public override var isGeometryFlipped: Bool {
        didSet { if isGeometryFlipped != oldValue { setNeedsLayout() } }
    }

    /// Rest, lifted by a folder (SPEC 11.2) or floating as the overlay. The fill, the edge, the scrim and the
    /// shadow plates crossfade on `spring`, or cut with none.
    public func setLevel(_ level: Elevation, spring: Spring? = nil) {
        guard level != self.level else { return }
        self.level = level
        recolorFill()
        setOpacities(spring: spring)
    }

    /// Fades ``content`` under the scrim to the palette's inactive value, or the lifted value while lifted.
    public func setFades(_ fades: Bool, spring: Spring? = nil) {
        guard fades != self.fades else { return }
        self.fades = fades
        setOpacities(spring: spring)
    }

    /// The scrim's opacity for the current state.
    var scrimOpacity: CGFloat {
        guard fades else { return 0 }
        return level == .lifted ? Motion.liftedScrim : appearance.tokens.inactiveScrim
    }

    private var activeHairlineOpacity: CGFloat {
        isActive || level == .lifted ? 1 : 0
    }

    private func setOpacities(spring: Spring?) {
        for level in Elevation.allCases {
            for plate in plates[level] ?? [] { plate.move("opacity", to: level == self.level ? 1 : 0, spring: spring) }
        }
        liftedFill.move("opacity", to: level == .lifted ? 1 : 0, spring: spring)
        activeHairline.move("opacity", to: activeHairlineOpacity, spring: spring)
        scrim.move("opacity", to: scrimOpacity, spring: spring)
        accent.move("opacity", to: isActive ? 1 : 0, spring: nil)
    }

    private func recolor() {
        let tokens = appearance.tokens
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        recolorFill()
        liftedFill.backgroundColor = tokens[.surfaceLifted]
        hairline.borderColor = tokens[.hairline]
        activeHairline.borderColor = tokens[.hairlineActive]
        paint(highlight, tokens.highlight)
        paint(accent, tokens[.accent])
        CATransaction.commit()
        if shadowsJoined { castShadows() }
    }

    private func recolorFill() {
        let tokens = appearance.tokens
        fill.backgroundColor = tokens[level == .overlay ? tokens.depth.overlayFill : .surface]
        // The scrim fades the content into the tone the card shows, so a lifted card's interior stays its lifted fill.
        scrim.backgroundColor = tokens[level == .lifted ? .surfaceLifted : .surface]
    }

    private func paint(_ band: CALayer, _ color: CGColor) {
        for piece in band.sublayers ?? [] {
            if let shape = piece as? CAShapeLayer {
                shape.fillColor = color
            } else {
                piece.backgroundColor = color
            }
        }
    }

    public override func layoutSublayers() {
        super.layoutSublayers()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        stack.frame = bounds
        stack.isGeometryFlipped = !contentsAreFlipped()
        let local = CGRect(origin: .zero, size: bounds.size)
        for layer in (plates.values.flatMap { $0 }) + [fill, liftedFill, hairline, activeHairline, content, steadyContent] {
            layer.frame = local
        }
        let edge = Metrics.hairline
        let radius = Metrics.cardRadius(width: bounds.width, height: bounds.height)
        setRadius(radius)
        scrim.frame = scrimFrame ?? local.insetBy(dx: edge, dy: edge)
        layOut(highlight, corner: corners.highlight, in: local.insetBy(dx: edge, dy: edge),
               radius: max(radius - edge, 0), depth: appearance.depth.highlight.width)
        layOut(accent, corner: corners.accent, in: local, radius: radius, depth: Metrics.activeEdge)
        CATransaction.commit()
        if superlayer != nil {
            shadowsJoined = true
            castShadows()
        }
    }

    /// Follows a card that is shorter or narrower than two radii: every rounded part takes the smaller radius, and
    /// the bands' corner shapes are redrawn for it once.
    private func setRadius(_ radius: CGFloat) {
        guard radius != cornerRadiusInUse else { return }
        cornerRadiusInUse = radius
        for layer in [fill, liftedFill, hairline, activeHairline] { layer.cornerRadius = radius }
        scrim.cornerRadius = max(radius - Metrics.hairline, 0)
        guard radius != corners.radius else { return }
        corners = (
            radius,
            CardShape.topCorner(radius: max(radius - Metrics.hairline, 0), depth: appearance.depth.highlight.width),
            CardShape.topCorner(radius: radius, depth: Metrics.activeEdge))
    }

    /// A band along the inside of `rect`'s top edge: the two corner pieces and the straight run between them.
    private func layOut(_ band: CALayer, corner: CGPath, in rect: CGRect, radius: CGFloat, depth: CGFloat) {
        guard let pieces = band.sublayers, pieces.count == 3,
              let left = pieces[0] as? CAShapeLayer, let right = pieces[2] as? CAShapeLayer
        else { return }
        band.frame = CGRect(origin: .zero, size: bounds.size)
        let width = min(CardShape.cornerWidth(radius: radius), rect.width / 2)
        let height = CardShape.cornerWidth(radius: radius) + depth
        var mirror = CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: width, ty: 0)
        left.frame = CGRect(x: rect.minX, y: rect.minY, width: width, height: height)
        left.path = corner
        right.frame = CGRect(x: rect.maxX - width, y: rect.minY, width: width, height: height)
        right.path = corner.copy(using: &mirror)
        pieces[1].frame = CGRect(x: rect.minX + width, y: rect.minY, width: max(0, rect.width - 2 * width), height: depth)
    }

    /// One light overhead: each plate falls straight down the top-down stack by its offset, with Core Animation's
    /// radius at half the CSS blur and spread grown into the path (SPEC 15.4). A sliced plate shows its baked image
    /// instead, stretched to the card's size and moved down by the offset.
    private func castShadows() {
        let tokens = appearance.tokens
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let local = CGRect(origin: .zero, size: bounds.size)
        var outlines: [CGFloat: CGPath] = [:]
        for level in Elevation.allCases {
            for (plate, shadow) in zip(plates[level] ?? [], tokens.depth[level]) {
                if shadowStyle == .slice, level != .overlay {
                    slice(plate, shadow, tokens: tokens, card: local)
                    continue
                }
                let outline = outlines[shadow.spread] ?? CardShape.path(
                    in: local.insetBy(dx: -shadow.spread, dy: -shadow.spread), radius: cornerRadiusInUse + shadow.spread)
                outlines[shadow.spread] = outline
                plate.shadowPath = outline
                plate.shadowColor = tokens.shadowColor(shadow)
                plate.shadowOpacity = Float(shadow.alpha)
                plate.shadowRadius = shadow.shadowRadius
                plate.shadowOffset = CGSize(width: 0, height: shadow.offsetY)
            }
        }
        CATransaction.commit()
    }

    private func slice(_ plate: CALayer, _ shadow: ShadowLayer, tokens: AppearanceTokens, card: CGRect) {
        let baked = ShadowSlice.baked(shadow, tokens: tokens, scale: shadowScale)
        if plate.contents as AnyObject? !== baked.image {
            plate.contents = baked.image
            plate.contentsScale = shadowScale
            let edge = (baked.margin + baked.corner) / baked.side
            plate.contentsCenter = CGRect(x: edge, y: edge, width: 1 / baked.side, height: 1 / baked.side)
        }
        plate.shadowOpacity = 0
        plate.shadowPath = nil
        plate.frame = CGRect(
            x: -baked.margin, y: -baked.margin + shadow.offsetY,
            width: card.width + 2 * baked.margin, height: card.height + 2 * baked.margin)
    }
}
