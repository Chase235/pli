import PliDesign
import PliState
import QuartzCore

extension Mark {
    /// SPEC 9.2: working and needs you take `text`, idle and exited take `textDim`. No mark uses the accent.
    public var token: ColorToken {
        switch self {
        case .filledDot, .ring: .text
        case .smallDimDot, .dash: .textDim
        }
    }
}

/// A session's state mark (SPEC 9.2), centered in its bounds at PliDesign's sizes: a filled dot for working, a ring
/// for needs you, a smaller dim dot for idle and a dash for exited, in the appearance's tokens. A change runs the
/// 150 ms mark transition on the swift curve when asked, a change that comes while one runs lands at once, and
/// nothing loops, so a waiting ring holds still and costs nothing at rest.
public final class MarkLayer: CALayer {
    /// The palette it draws in. A change recolors at once.
    public var appearance: Appearance = .graphite {
        didSet { if appearance != oldValue { land() } }
    }

    public private(set) var mark: Mark
    let shape: CAShapeLayer

    public init(mark: Mark) {
        self.mark = mark
        shape = QuietShapeLayer()
        super.init()
        shape.fillRule = .evenOdd
        addSublayer(shape)
        bounds = CGRect(x: 0, y: 0, width: Metrics.Mark.diameter, height: Metrics.Mark.diameter)
        land()
    }

    /// Core Animation copies the layer for its presentation tree. The copy shares the model's shape.
    public override init(layer: Any) {
        let model = layer as? MarkLayer
        mark = model?.mark ?? .smallDimDot
        shape = model?.shape ?? CAShapeLayer()
        appearance = model?.appearance ?? .graphite
        super.init(layer: layer)
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { nil }

    public override func action(forKey event: String) -> (any CAAction)? { nil }

    public func setMark(_ mark: Mark, animated: Bool) {
        guard mark != self.mark else { return }
        let running = shape.animation(forKey: Self.pathKey) != nil
        let from = (path: shape.path, fill: shape.fillColor)
        self.mark = mark
        land()
        // A second change inside one transition skips its animation, so a quick run of states never queues up.
        guard animated, !running else { return }
        for (key, keyPath, value) in [(Self.pathKey, "path", from.path as Any?), (Self.fillKey, "fillColor", from.fill as Any?)] {
            let animation = CABasicAnimation(keyPath: keyPath)
            animation.fromValue = value
            animation.duration = Motion.markDuration
            animation.timingFunction = Motion.markCurve.timingFunction
            shape.add(animation, forKey: key)
        }
    }

    public override func layoutSublayers() {
        super.layoutSublayers()
        land()
    }

    private static let pathKey = "pli.mark.path"
    private static let fillKey = "pli.mark.fill"

    /// Puts the current mark's model in place with nothing running.
    private func land() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shape.removeAnimation(forKey: Self.pathKey)
        shape.removeAnimation(forKey: Self.fillKey)
        shape.frame = bounds
        shape.path = Self.outline(mark, center: CGPoint(x: bounds.midX - bounds.minX, y: bounds.midY - bounds.minY))
        shape.fillColor = appearance.tokens[mark.token]
        CATransaction.commit()
    }

    /// Every mark is an outer and an inner outline, each four cubic quarters from the same corners, filled even-odd,
    /// so Core Animation can morph any mark into any other. Dots and the dash close their inner outline to a point.
    static func outline(_ mark: Mark, center: CGPoint) -> CGPath {
        let size = Metrics.Mark.diameter
        let path = CGMutablePath()
        switch mark {
        case .filledDot:
            circle(path, center, diameter: size)
            circle(path, center, diameter: 0)
        case .ring:
            circle(path, center, diameter: size)
            circle(path, center, diameter: size - 2 * Metrics.Mark.stroke)
        case .smallDimDot:
            circle(path, center, diameter: Metrics.Mark.idleDiameter)
            circle(path, center, diameter: 0)
        case .dash:
            bar(path, center, size: Metrics.Mark.dash)
            circle(path, center, diameter: 0)
        }
        return path
    }

    /// Four quarter arcs from the diagonals.
    private static func circle(_ path: CGMutablePath, _ center: CGPoint, diameter: CGFloat) {
        let r = diameter / 2, k = 0.5522847498 * r
        let angles: [CGFloat] = [0.25, 0.75, 1.25, 1.75, 2.25].map { $0 * .pi }
        func point(_ a: CGFloat) -> CGPoint { CGPoint(x: center.x + r * cos(a), y: center.y + r * sin(a)) }
        func tangent(_ a: CGFloat) -> CGPoint { CGPoint(x: -sin(a) * k, y: cos(a) * k) }
        path.move(to: point(angles[0]))
        for (a0, a1) in zip(angles, angles.dropFirst()) {
            let p0 = point(a0), p3 = point(a1), t0 = tangent(a0), t1 = tangent(a1)
            path.addCurve(
                to: p3, control1: CGPoint(x: p0.x + t0.x, y: p0.y + t0.y), control2: CGPoint(x: p3.x - t1.x, y: p3.y - t1.y))
        }
        path.closeSubpath()
    }

    /// Four straight sides between the corners, each written as a cubic so the bar morphs with the dots.
    private static func bar(_ path: CGMutablePath, _ center: CGPoint, size: CGSize) {
        let w = size.width / 2, h = size.height / 2
        let corners = [(w, h), (-w, h), (-w, -h), (w, -h), (w, h)].map { CGPoint(x: center.x + $0.0, y: center.y + $0.1) }
        path.move(to: corners[0])
        for (p0, p3) in zip(corners, corners.dropFirst()) {
            let third = CGPoint(x: (p3.x - p0.x) / 3, y: (p3.y - p0.y) / 3)
            path.addCurve(
                to: p3, control1: CGPoint(x: p0.x + third.x, y: p0.y + third.y),
                control2: CGPoint(x: p3.x - third.x, y: p3.y - third.y))
        }
        path.closeSubpath()
    }
}
