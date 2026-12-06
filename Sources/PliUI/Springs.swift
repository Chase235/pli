import PliDesign
import QuartzCore

extension Spring {
    /// This spring as Core Animation runs it on `keyPath`, lasting until it settles. With no bounce it never
    /// overshoots, so the even gap between frames holds (SPEC 12.2).
    public func animation(keyPath: String) -> CASpringAnimation {
        let spring = CASpringAnimation(perceptualDuration: perceptualDuration, bounce: bounce)
        spring.keyPath = keyPath
        spring.allowsOverdamping = true
        spring.duration = spring.settlingDuration
        return spring
    }
}

extension TimingCurve {
    public var timingFunction: CAMediaTimingFunction {
        CAMediaTimingFunction(controlPoints: x1, y1, x2, y2)
    }
}

extension CALayer {
    /// Sets a scalar such as `opacity` or `sublayerTransform.translation.y` with actions off, so nothing animates
    /// unless a spring is given. With one, an additive spring under a key of its own runs from the old value, so a
    /// retarget in flight starts from what shows and keeps its velocity (SPEC 12.2). Each spring removes itself
    /// once it settles. With no spring the change cuts, and ends every spring still playing on `keyPath`.
    public func move(_ keyPath: String, to value: CGFloat, spring: Spring?) {
        let old = (self.value(forKeyPath: keyPath) as? NSNumber).map { CGFloat($0.doubleValue) } ?? value
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if spring == nil { removeMoves(keyPath) }
        setValue(NSNumber(value: Double(value)), forKeyPath: keyPath)
        if let spring, old != value {
            let animation = spring.animation(keyPath: keyPath)
            animation.isAdditive = true
            animation.fromValue = NSNumber(value: Double(old - value))
            animation.toValue = NSNumber(value: 0)
            add(animation, forKey: "pli.\(keyPath).\(UUID().uuidString)")
        }
        CATransaction.commit()
    }

    /// Ends every animation `move` started on `keyPath`, for a change that cuts.
    func removeMoves(_ keyPath: String) {
        for key in animationKeys() ?? [] where key.hasPrefix("pli.\(keyPath).") {
            removeAnimation(forKey: key)
        }
    }
}

/// A layer that never animates on its own. A caller that wants motion adds it.
class QuietLayer: CALayer {
    override func action(forKey event: String) -> (any CAAction)? { nil }
}

/// A shape layer that never animates on its own.
class QuietShapeLayer: CAShapeLayer {
    override func action(forKey event: String) -> (any CAAction)? { nil }
}
