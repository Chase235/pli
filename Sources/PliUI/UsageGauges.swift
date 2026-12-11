import AppKit
import PliDesign
import QuartzCore

/// The faces the gauges set, made on the main actor by the sidebar and handed in.
struct GaugeType {
    let numeral: NSFont
    let label: NSFont
    let kern: CGFloat

    @MainActor static var standard: GaugeType {
        GaugeType(numeral: Fonts.gaugeNumeral, label: Fonts.gaugeLabel, kern: Fonts.gaugeLabelKern)
    }

    /// The same faces at `factor` times their size, for a grown dial.
    func grown(_ factor: CGFloat) -> GaugeType {
        guard factor != 1 else { return self }
        func sized(_ font: NSFont) -> NSFont { NSFont(descriptor: font.fontDescriptor, size: font.pointSize * factor) ?? font }
        return GaugeType(numeral: sized(numeral), label: sized(label), kern: kern * factor)
    }
}

/// One dial of SPEC 11.12: a needle over a scale from 8 o'clock to 4, with its label and reading in the third of the
/// face below the hub, which the needle never enters.
final class GaugeDial: QuietLayer {
    struct Value: Equatable {
        var used: Double
        var elapsed: Double
        var numeral: String?
    }

    enum Face: Equatable {
        case blank
        case noReading
        case value(Value)
    }

    let face = QuietShapeLayer()
    /// The face's inset depth, held inside the face by its mask.
    let depth = QuietLayer()
    let shade = QuietShapeLayer()
    let lift = QuietShapeLayer()
    let minor = QuietShapeLayer()
    let major = QuietShapeLayer()
    let limitMinor = QuietShapeLayer()
    let limitMajor = QuietShapeLayer()
    let band = QuietShapeLayer()
    let pace = QuietShapeLayer()
    let label = TextLayer()
    let numeral = TextLayer()
    let needle = QuietShapeLayer()
    let hub = QuietShapeLayer()
    let pin = QuietShapeLayer()
    var title = ""
    private var drawnDiameter: CGFloat = 0
    /// The needle's sweep from the scale's start, under its own key.
    static let sweepKey = "pli.sweep"

    init(title: String) {
        self.title = title
        super.init()
        face.fillColor = nil
        addSublayer(face)
        depth.mask = QuietShapeLayer()
        for layer in [shade, lift] {
            layer.fillRule = .evenOdd
            depth.addSublayer(layer)
        }
        addSublayer(depth)
        for layer in [minor, major, limitMinor, limitMajor, band] {
            layer.fillColor = nil
            layer.lineCap = .butt
            addSublayer(layer)
        }
        addSublayer(pace)
        addSublayer(label)
        addSublayer(numeral)
        for layer in [needle, hub, pin] { addSublayer(layer) }
    }

    override init(layer: Any) {
        super.init(layer: layer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    static func fitting(_ text: String, font: NSFont, width: CGFloat) -> NSFont {
        let measured = (text as NSString).size(withAttributes: [.font: font]).width
        guard measured > width, width > 0 else { return font }
        let size = (font.pointSize * width / measured * 2).rounded(.down) / 2
        return NSFont(descriptor: font.fontDescriptor, size: size) ?? font
    }

    /// `tokens` are the plate's, and `dark` says whether its face is dark. `hovered` steps the face to `rowHover` and
    /// the faint text to `textDim`, which a hovered row's band takes (SPEC 15.1). A dial that never `warns` draws its
    /// last fifth in the ticks' own ink, with no band, and its reading never takes the limit ink.
    func draw(
        _ face: Face, diameter: CGFloat, tokens: AppearanceTokens, dark: Bool = false, hovered: Bool = false, warns: Bool = true,
        type: GaugeType, scale: CGFloat
    ) {
        let gauge = Metrics.Gauge.self
        let faint = tokens[hovered ? .textDim : .textFaint]
        let size = gauge.scale(diameter)
        let grow = gauge.growth(diameter)
        let type = type.grown(grow)
        let center = CGPoint(x: diameter / 2, y: diameter / 2)
        if drawnDiameter != diameter {
            drawnDiameter = diameter
            let ring = gauge.ringWeight * grow
            let disc = CGRect(x: 0, y: 0, width: diameter, height: diameter)
            self.face.path = CGPath(ellipseIn: disc.insetBy(dx: ring / 2, dy: ring / 2), transform: nil)
            depth.frame = disc
            (depth.mask as? CAShapeLayer)?.path = CGPath(ellipseIn: disc, transform: nil)
            let outside = CGMutablePath()
            outside.addRect(disc.insetBy(dx: -diameter / 2, dy: -diameter / 2))
            outside.addEllipse(in: disc)
            for layer in [shade, lift] {
                layer.frame = disc
                layer.path = outside
            }
            let below = { (shares: [Double]) in shares.filter { $0 < gauge.limitFrom } }
            let above = { (shares: [Double]) in shares.filter { $0 >= gauge.limitFrom } }
            minor.path = Self.ticks(below(gauge.minors), from: gauge.minorInner * size, to: gauge.tickOuter * size, center: center)
            major.path = Self.ticks(below(gauge.majors), from: gauge.majorInner * size, to: gauge.tickOuter * size, center: center)
            limitMinor.path = Self.ticks(above(gauge.minors), from: gauge.minorInner * size, to: gauge.tickOuter * size, center: center)
            limitMajor.path = Self.ticks(above(gauge.majors), from: gauge.majorInner * size, to: gauge.tickOuter * size, center: center)
            band.path = Self.arc(from: gauge.limitFrom, to: 1, radius: gauge.bandRadius * size, center: center)
            hub.path = Self.disc(center, diameter: gauge.hub * grow)
            pin.path = Self.disc(center, diameter: gauge.pin * grow)
            // The needle turns about the hub, so its layer spans the face.
            needle.frame = disc
        }
        self.face.fillColor = tokens[hovered ? .rowHover : .surface]
        stroke(self.face, tokens[.hairlineActive], gauge.ringWeight * grow, scale)
        let inset = gauge.faceDepth(dark: dark)
        cast(shade, inset.shade, grow, scale)
        cast(lift, inset.lift, grow, scale)
        let sheds = diameter < gauge.minorTicksFloor
        minor.isHidden = sheds
        limitMinor.isHidden = sheds
        stroke(minor, tokens[.textDim], gauge.minorWeight * grow, scale)
        stroke(major, tokens[.text], gauge.majorWeight * grow, scale)
        stroke(limitMinor, tokens[warns ? .limit : .textDim], gauge.minorWeight * grow, scale)
        stroke(limitMajor, tokens[warns ? .limit : .text], gauge.majorWeight * grow, scale)
        stroke(band, tokens[.limit], gauge.bandWeight * grow, scale)
        band.isHidden = !warns

        label.set(title.uppercased(), font: type.label, color: faint, kern: type.kern, alignment: .center, scale: scale)
        label.place(x: 0, baseline: center.y + gauge.labelDrop * size + type.label.capHeight / 2, width: diameter, font: type.label)
        let readingBaseline = { (font: NSFont) in center.y + gauge.readingDrop * size + font.capHeight / 2 }

        guard case .value(let value) = face else {
            for layer in [needle, pace, pin] { layer.isHidden = true }
            hub.fillColor = tokens[.textFaint]
            numeral.isHidden = face == .blank
            numeral.set("No reading", font: type.label, color: faint, alignment: .center, scale: scale)
            numeral.place(x: 0, baseline: readingBaseline(type.label), width: diameter, font: type.label)
            return
        }
        let ahead = warns && gauge.warns(used: value.used, elapsed: value.elapsed)
        pace.isHidden = !gauge.showsPace(elapsed: value.elapsed)
        pace.path = Self.pace(value.elapsed, center: center, size: size, grow: grow)
        pace.fillColor = tokens[.textDim]
        needle.isHidden = false
        needle.path = Self.needle(value.used, center: center, size: size, grow: grow)
        needle.fillColor = tokens[.text]
        hub.fillColor = tokens[.text]
        pin.isHidden = false
        pin.fillColor = tokens[.surface]
        numeral.isHidden = false
        let text = value.numeral ?? Self.percent(value.used)
        let font = Self.fitting(text, font: type.numeral, width: gauge.readingWidth * size)
        numeral.set(text, font: font, color: ahead ? tokens[.limit] : tokens[.text], alignment: .center, scale: scale)
        numeral.place(x: 0, baseline: readingBaseline(font), width: diameter, font: font)
    }

    static func percent(_ used: Double) -> String { "\(Int((max(used, 0) * 100).rounded()))%" }

    /// Swings the needle from the scale's start to `used` on `spring`. The scale runs clockwise on the face, so the
    /// needle starts turned back by the arc between them.
    func sweep(to used: Double, spring: Spring) {
        let arc = (Metrics.Gauge.angle(used) - Metrics.Gauge.angle(0)) * .pi / 180
        guard arc > 0 else { return }
        let turn = spring.animation(keyPath: "transform.rotation.z")
        turn.fromValue = NSNumber(value: Double(-arc))
        turn.toValue = NSNumber(value: 0)
        needle.add(turn, forKey: Self.sweepKey)
    }

    /// The face-shaped hole lets only the shadow fall inside the face, which the mask keeps there. A `shadowPath` would
    /// fill the hole, since it ignores the even-odd rule, so the shadow follows what the layer draws.
    private func cast(_ layer: CAShapeLayer, _ shadow: ShadowLayer, _ grow: CGFloat, _ scale: CGFloat) {
        layer.fillColor = shadow.color.cgColor()
        layer.shadowColor = shadow.color.cgColor()
        layer.shadowOpacity = Float(shadow.alpha)
        layer.shadowOffset = CGSize(width: 0, height: shadow.offsetY * grow)
        layer.shadowRadius = shadow.shadowRadius * grow
        layer.contentsScale = scale
    }

    private func stroke(_ layer: CAShapeLayer, _ color: CGColor, _ width: CGFloat, _ scale: CGFloat) {
        layer.strokeColor = color
        layer.lineWidth = width
        layer.contentsScale = scale
    }

    static func ticks(_ shares: [Double], from inner: CGFloat, to outer: CGFloat, center: CGPoint) -> CGPath {
        let path = CGMutablePath()
        for share in shares {
            path.move(to: Metrics.Gauge.point(share, radius: inner, center: center))
            path.addLine(to: Metrics.Gauge.point(share, radius: outer, center: center))
        }
        return path
    }

    /// Angles here run clockwise from 12, and y grows downward, so a CGPath angle is the gauge's less a quarter turn.
    static func arc(from start: Double, to end: Double, radius: CGFloat, center: CGPoint) -> CGPath {
        let radians = { (degrees: CGFloat) in (degrees - 90) * .pi / 180 }
        let path = CGMutablePath()
        path.addArc(
            center: center, radius: radius, startAngle: radians(Metrics.Gauge.angle(start)), endAngle: radians(Metrics.Gauge.angle(end)),
            clockwise: false)
        return path
    }

    static func disc(_ center: CGPoint, diameter: CGFloat) -> CGPath {
        CGPath(ellipseIn: CGRect(x: center.x - diameter / 2, y: center.y - diameter / 2, width: diameter, height: diameter), transform: nil)
    }

    /// A point `radius` out along the share's ray and `across` to its clockwise side.
    private static func spot(_ share: Double, _ radius: CGFloat, _ across: CGFloat, center: CGPoint) -> CGPoint {
        let radians = Metrics.Gauge.angle(share) * .pi / 180
        return CGPoint(
            x: center.x + radius * sin(radians) + across * cos(radians), y: center.y - radius * cos(radians) + across * sin(radians))
    }

    /// A tapered blade from the tail behind the hub to the tip inside the majors.
    static func needle(_ share: Double, center: CGPoint, size: CGFloat, grow: CGFloat) -> CGPath {
        let gauge = Metrics.Gauge.self
        let tail = -gauge.needleTail * size, tip = gauge.needleTip * size
        let path = CGMutablePath()
        path.addLines(between: [
            spot(share, tail, gauge.needleTailHalfWidth * grow, center: center), spot(share, tip, gauge.needleTipHalfWidth * grow, center: center),
            spot(share, tip, -gauge.needleTipHalfWidth * grow, center: center), spot(share, tail, -gauge.needleTailHalfWidth * grow, center: center),
        ])
        path.closeSubpath()
        return path
    }

    /// The pace mark: a small triangle outside the scale at the share of the window gone, its point inward.
    static func pace(_ share: Double, center: CGPoint, size: CGFloat, grow: CGFloat) -> CGPath {
        let gauge = Metrics.Gauge.self
        let path = CGMutablePath()
        path.addLines(between: [
            spot(share, gauge.paceTip * size, 0, center: center), spot(share, gauge.paceBase * size, gauge.paceHalfWidth * grow, center: center),
            spot(share, gauge.paceBase * size, -gauge.paceHalfWidth * grow, center: center),
        ])
        path.closeSubpath()
        return path
    }
}

/// The week and Fable dials, discs in the plate's palette set on the card and centered 22 pt apart above the plate.
/// The usage card keeps the reset and updated times.
final class UsageGauges: QuietLayer {
    let week = GaugeDial(title: "Week")
    let fable = GaugeDial(title: "Fable")
    /// Whether the dials take the limit ink, which the room on screen sets.
    var warns = true
    /// A sweep asked for, which the next draw with a needle plays.
    private var sweeping: Spring?
    /// The two dials' titles, which the room on screen sets (SPEC 11.12).
    var titles: (String, String) {
        get { (week.title, fable.title) }
        set {
            week.title = newValue.0
            fable.title = newValue.1
        }
    }

    override init() {
        super.init()
        addSublayer(week)
        addSublayer(fable)
    }

    override init(layer: Any) {
        super.init(layer: layer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    /// The container's height in a card `width` across, or nil when two dials no longer fit beside each other.
    static func height(cardWidth width: CGFloat) -> CGFloat? {
        let diameter = Metrics.Gauge.diameter(cardWidth: width)
        return diameter >= Metrics.Gauge.smallest ? Metrics.Gauge.band(diameter).rounded(.up) : nil
    }

    /// `tokens` are the plate's, and `dark` says whether its faces are dark. Under the pointer the faces step to the
    /// plate's `rowHover`, as a row does.
    func draw(
        _ state: UsageMonitor.State, now: Date, width: CGFloat, tokens: AppearanceTokens, dark: Bool = false, hovered: Bool = false,
        type: GaugeType, scale: CGFloat
    ) {
        let diameter = Metrics.Gauge.diameter(cardWidth: width)
        let left = (width - Metrics.Gauge.pairWidth(diameter)) / 2
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        week.frame = CGRect(x: left, y: 0, width: diameter, height: diameter)
        fable.frame = CGRect(x: width - left - diameter, y: 0, width: diameter, height: diameter)
        let faces = Self.faces(state, now: now)
        week.draw(faces.week, diameter: diameter, tokens: tokens, dark: dark, hovered: hovered, warns: warns, type: type, scale: scale)
        fable.draw(faces.fable, diameter: diameter, tokens: tokens, dark: dark, hovered: hovered, warns: warns, type: type, scale: scale)
        CATransaction.commit()
        if let spring = sweeping, state != .waiting {
            sweeping = nil
            for (dial, face) in [(week, faces.week), (fable, faces.fable)] {
                if case .value(let value) = face { dial.sweep(to: value.used, spring: spring) }
            }
        }
    }

    /// The needles swing up from the scale's start on `spring`, now if the dials read, or else when their first reading
    /// lands.
    func sweep(on spring: Spring) {
        sweeping = spring
    }

    static func faces(_ state: UsageMonitor.State, now: Date) -> (week: GaugeDial.Face, fable: GaugeDial.Face) {
        switch state {
        case .waiting: return (.blank, .blank)
        case .none: return (.noReading, .noReading)
        case .reading(let reading):
            func face(_ window: UsageReading.Window?) -> GaugeDial.Face {
                guard let window else { return .noReading }
                return .value(GaugeDial.Value(used: window.used, elapsed: window.elapsed(at: now), numeral: window.numeral))
            }
            return (face(reading.week), face(reading.fable))
        }
    }
}
