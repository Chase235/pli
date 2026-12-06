import AppKit
import PliDesign
import QuartzCore

extension Spring {
    /// How long Core Animation takes to settle this spring, which is when its motion has ended.
    public var settlingDuration: TimeInterval {
        animation(keyPath: "position").duration
    }
}

extension CALayer {
    /// Adds a spring that carries `keyPath` from `delta` away from its model value back to it, additively, under a key
    /// of its own. A layer whose model jumped by `-delta` shows no jump, and a second move in flight keeps the first
    /// one's velocity because the springs add up (SPEC 12.2). Each removes itself once it settles.
    func addSpring(_ keyPath: String, delta: CGFloat, spring: Spring) {
        let animation = spring.animation(keyPath: keyPath)
        animation.isAdditive = true
        animation.fromValue = NSNumber(value: Double(delta))
        animation.toValue = NSNumber(value: 0)
        add(animation, forKey: "pli.\(keyPath).\(UUID().uuidString)")
    }
}

/// The position and size of every layer in a tree at one moment. A frame that changes geometry takes a snapshot,
/// moves its layers to where they belong at once, and asks the snapshot to carry each layer from where it was to where
/// it is on the relayout spring (SPEC 12.1). Every layer moves on additive springs, so the models are already final, a
/// move that comes in flight keeps its velocity, and a layer born after the snapshot simply appears.
///
/// A text layer moves but never changes size on the way, since its text is drawn once at its final width and a
/// stretched bitmap would smear.
@MainActor
struct GeometrySnapshot {
    private struct Entry {
        let layer: CALayer
        let position: CGPoint
        let size: CGSize
    }

    private var entries: [Entry] = []

    init(_ root: CALayer) {
        gather(root)
    }

    private mutating func gather(_ layer: CALayer) {
        entries.append(Entry(layer: layer, position: layer.position, size: layer.bounds.size))
        for sublayer in layer.sublayers ?? [] { gather(sublayer) }
    }

    /// Carries every layer that moved or changed size from the snapshot's geometry to its current one.
    func animateChanges(spring: Spring) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for entry in entries {
            let layer = entry.layer
            let position = layer.position, size = layer.bounds.size
            if position.x != entry.position.x {
                layer.addSpring("position.x", delta: entry.position.x - position.x, spring: spring)
            }
            if position.y != entry.position.y {
                layer.addSpring("position.y", delta: entry.position.y - position.y, spring: spring)
            }
            guard !(layer is CATextLayer) else { continue }
            if size.width != entry.size.width {
                layer.addSpring("bounds.size.width", delta: entry.size.width - size.width, spring: spring)
            }
            if size.height != entry.size.height {
                layer.addSpring("bounds.size.height", delta: entry.size.height - size.height, spring: spring)
            }
        }
        CATransaction.commit()
    }
}
