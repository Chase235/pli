import PliDesign
import QuartzCore

/// The owner's logo A, SPEC 11.4. The letters come from the source drawing in Resources and the terminal frame from
/// PliDesign's geometry, drawn as vector shapes at a given number of points to a unit, so it stays crisp at every size.
/// At rest it is one ink. A run, SPEC 11.5 and 12.5, sweeps the fill across it along the letters' slant while the frame
/// types a command, prints its output and lands three shapes, all from Core Animation keyframes, and holds its last
/// frame. Nothing runs at rest.
public final class WordmarkLayer: CALayer {
    public let scale: CGFloat

    /// The palette of the plate it sits on.
    public var appearance: Appearance = .graphite {
        didSet { if appearance != oldValue { recolor() } }
    }

    /// Under the pointer or the keyboard's focus the hover run plays once and holds (SPEC 11.5).
    public var isHighlighted = false {
        didSet { if isHighlighted != oldValue { highlight() } }
    }

    public var reducesMotion: () -> Bool = { false }

    /// The drawing stands upright in here whichever way the tree runs.
    let canvas = QuietLayer()
    let ink = QuietShapeLayer()
    let fill = QuietShapeLayer()
    /// The band the sweep has yet to reach, which masks the ink, and the band it has passed, which masks the fill.
    let ahead = QuietShapeLayer()
    let behind = QuietShapeLayer()
    /// The square, the circle and the triangle.
    let marks: [QuietShapeLayer]

    private var upright: Bool?
    private var stopped = false
    private var holding = false

    /// The color the drawing ends in: its ink at rest, its fill once a run holds.
    var color: CGColor? { holding ? fill.fillColor : ink.fillColor }

    /// The `d` attribute of each path in the source drawing, the p, the l and the i, as the file writes them.
    static let pathData = [
        "M46.1672 4.81692H39.8211L40.7003 0H47.0464L46.1672 4.81692ZM41.809 28.2898H35.4629L39.4005 7.07246H45.7466L41.809 28.2898Z",
        "M32.3991 28.2898H26.053L31.2904 0H37.6365L32.3991 28.2898Z",
        "M6.3461 35.3622H0L5.23744 7.07237H11.2012L10.7807 9.40437H10.8954C12.8833 7.3782 15.2918 6.34601 18.0443 6.34601C23.3582 6.34601 26.4931 9.74844 26.4931 15.3682C26.4931 22.9376 20.4146 29.0161 13.8773 29.0161C11.4689 29.0161 9.48092 28.328 7.98997 26.3783L6.3461 35.3622ZM20.0705 16.7062C20.0705 14.1066 18.3884 12.2716 15.6359 12.2716C12.3481 12.2716 9.25154 15.3299 9.25154 18.6941C9.25154 21.332 11.0866 23.0905 13.6479 23.0905C17.0504 23.0905 20.0705 19.9557 20.0705 16.7062Z",
    ]

    private static let letterElements: [[SVGPathData.Element]] = pathData.map { (try? SVGPathData.parse($0)) ?? [] }

    static func letters() -> CGPath {
        let path = CGMutablePath()
        for elements in letterElements { path.addPath(SVGPathData.path(elements)) }
        return path
    }

    /// The letters and the frame showing `screen`, in the drawing's points.
    static func drawing(_ screen: Logo.Screen) -> CGPath {
        let path = CGMutablePath()
        path.addPath(letters())
        path.addPath(Logo.framePath(screen))
        return path
    }

    public init(scale: CGFloat = 1) {
        self.scale = scale
        marks = (0..<3).map { _ in QuietShapeLayer() }
        super.init()
        bounds = CGRect(x: 0, y: 0, width: Logo.size.width * scale, height: Logo.size.height * scale)
        addSublayer(canvas)
        for layer in [ink, fill] {
            layer.fillRule = .evenOdd
            canvas.addSublayer(layer)
        }
        ink.mask = ahead
        fill.mask = behind
        for (mark, path) in zip(marks, Logo.shapePaths()) {
            let box = path.boundingBoxOfPath
            var place = CGAffineTransform(scaleX: scale, y: scale).translatedBy(x: -box.minX, y: -box.minY)
            mark.path = path.copy(using: &place)
            mark.bounds = CGRect(x: 0, y: 0, width: box.width * scale, height: box.height * scale)
            mark.position = CGPoint(x: box.midX * scale, y: box.midY * scale)
            canvas.addSublayer(mark)
        }
        recolor()
        rest()
        setNeedsLayout()
    }

    /// Core Animation copies the layer for its presentation tree.
    public override init(layer: Any) {
        let source = layer as? WordmarkLayer
        scale = source?.scale ?? 1
        marks = []
        appearance = source?.appearance ?? .graphite
        isHighlighted = source?.isHighlighted ?? false
        super.init(layer: layer)
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { nil }

    public override func action(forKey event: String) -> (any CAAction)? { nil }

    /// The drawing runs top down, so an unflipped tree turns the canvas over to stand it upright.
    public override func layoutSublayers() {
        super.layoutSublayers()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        canvas.frame = bounds
        for layer in [ink, fill, ahead, behind] { layer.frame = canvas.bounds }
        let down = contentsAreFlipped()
        if upright != down {
            upright = down
            canvas.isGeometryFlipped = !down
        }
        CATransaction.commit()
    }

    /// Sets the three colors directly, as the splash does.
    func paint(ink inkColor: CGColor, fill fillColor: CGColor, hues: [CGColor]) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ink.fillColor = inkColor
        fill.fillColor = fillColor
        for (mark, hue) in zip(marks, hues) { mark.fillColor = hue }
        CATransaction.commit()
    }

    private func recolor() {
        guard !marks.isEmpty else { return }
        let tokens = appearance.tokens
        paint(ink: tokens[.text], fill: tokens[.accentText], hues: Logo.hues(onPlate: appearance).map { $0.cgColor() })
    }

    private func scaled(_ path: CGPath) -> CGPath {
        var transform = CGAffineTransform(scaleX: scale, y: scale)
        return path.copy(using: &transform) ?? path
    }

    private var runLayers: [CALayer] { [ink, fill, ahead, behind] + marks }

    private func show(_ screen: Logo.Screen, swept progress: CGFloat, marksIn: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for layer in runLayers { layer.removeAllAnimations() }
        holding = progress == 1
        let path = scaled(Self.drawing(screen))
        ink.path = path
        fill.path = path
        ahead.path = scaled(Logo.sweepPath(progress, ahead: true))
        behind.path = scaled(Logo.sweepPath(progress))
        for mark in marks {
            mark.opacity = marksIn ? 1 : 0
            mark.transform = CATransform3DIdentity
        }
        CATransaction.commit()
    }

    /// The logo as drawn, in its ink.
    func rest() { show(.rest, swept: 0, marksIn: false) }

    /// The run's last frame, with no motion.
    func hold() { show(.done, swept: 1, marksIn: true) }

    /// Plays `run` from `begin`, in this layer's time, and holds its last frame.
    func play(_ run: Logo.Run, begin: CFTimeInterval) {
        hold()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let screens = CAKeyframeAnimation(keyPath: "path")
        screens.values = run.beats.map { scaled(Self.drawing($0.screen)) }
        screens.keyTimes = (run.beats.map { $0.time / run.duration } + [1]).map { NSNumber(value: $0) }
        screens.calculationMode = .discrete
        for (layer, key) in [(ink, "pli.logo.ink"), (fill, "pli.logo.fill")] {
            layer.add(timed(screens.copy() as! CAKeyframeAnimation, run.duration, begin), forKey: key)
        }
        for (layer, ahead) in [(behind, false), (self.ahead, true)] {
            let sweep = CAKeyframeAnimation(keyPath: "path")
            sweep.values = run.fill.values.map { scaled(Logo.sweepPath($0, ahead: ahead)) }
            sweep.keyTimes = run.fill.times.map { NSNumber(value: $0 / run.fill.duration) }
            sweep.timingFunctions = run.fill.curves.map(\.timingFunction)
            layer.add(timed(sweep, run.fill.duration, begin), forKey: "pli.logo.sweep")
        }
        for (mark, start) in zip(marks, run.landings) {
            let end = start + run.landing
            let times = [0, start / end, 1].map { NSNumber(value: $0) }
            let curves = [CAMediaTimingFunction(name: .linear), Motion.markCurve.timingFunction]
            let fade = CAKeyframeAnimation(keyPath: "opacity")
            fade.values = [0, 0, 1]
            fade.keyTimes = times
            fade.timingFunctions = curves
            mark.add(timed(fade, end, begin), forKey: "pli.logo.fade")
            let grow = CAKeyframeAnimation(keyPath: "transform.scale")
            grow.values = [Self.landingScale, Self.landingScale, 1]
            grow.keyTimes = times
            grow.timingFunctions = curves
            mark.add(timed(grow, end, begin), forKey: "pli.logo.land")
        }
        CATransaction.commit()
    }

    /// A shape lands from this fraction of its size.
    static let landingScale: CGFloat = 0.4

    private func timed(_ animation: CAKeyframeAnimation, _ duration: TimeInterval, _ begin: CFTimeInterval) -> CAKeyframeAnimation {
        animation.duration = duration
        animation.beginTime = begin
        animation.fillMode = .both
        animation.isRemovedOnCompletion = false
        return animation
    }

    private func highlight() {
        guard !marks.isEmpty else { return }
        guard isHighlighted else {
            stopped = false
            rest()
            return
        }
        guard !stopped else { return }
        if reducesMotion() { hold() } else { play(.hover, begin: convertTime(CACurrentMediaTime(), from: nil)) }
    }

    /// A click on the plate ends the hover run and returns the logo to rest until the pointer or focus leaves.
    func stopRun() {
        stopped = isHighlighted
        rest()
    }

    /// Every animation in flight on the drawing's layers.
    var running: [String] { runLayers.flatMap { $0.animationKeys() ?? [] } }
}
