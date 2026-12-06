import AppKit
import ImageIO
import PliDesign
import QuartzCore

/// Where the launch image lives, found the way the app icons are (SPEC 12.5).
@MainActor
enum SplashImage {
    static var searchFolders: [URL] = []

    static func url() -> URL? {
        var candidates = Bundle.main.resourceURL.map { [$0.appending(path: "splash.png")] } ?? []
        candidates += searchFolders.map { $0.appending(path: "splash.png") }
        var folder = Bundle.main.executableURL?.deletingLastPathComponent()
        for _ in 0..<8 {
            guard let current = folder else { break }
            candidates.append(current.appending(path: "Resources/splash.png"))
            folder = current.deletingLastPathComponent()
        }
        return candidates.first { FileManager.default.fileExists(atPath: $0.path) }
    }

    /// Read afresh each time and held by nothing but the splash's own layer, so it leaves memory with the splash.
    static func load() -> CGImage? {
        guard let url = url(), let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }
}

/// Runs a closure when an animation ends, which Core Animation reports from the render server with no timer here.
private final class Completion: NSObject, CAAnimationDelegate {
    private let body: @MainActor () -> Void

    init(_ body: @escaping @MainActor () -> Void) {
        self.body = body
    }

    func animationDidStop(_ animation: CAAnimation, finished: Bool) {
        guard finished else { return }
        MainActor.assumeIsolated(body)
    }
}

/// The splash's layers, from the bottom: three shadow plates, the image, the bar's track, the glow's halos and the
/// fill. Points count up from the bottom left, as in a window's own layer tree. The whole scene is one window-sized
/// root, so fading its opacity fades the shadow with the image. Every shadow and halo casts from a `shadowPath`, and
/// nothing is rasterized.
@MainActor
final class SplashScene {
    let root: CALayer
    let plates: [CALayer]
    let picture: CALayer
    let track: CALayer
    let halos: [CALayer]
    let fill: CALayer

    private let margin = Splash.shadowMargin
    private var bar: CGRect {
        let center = CGPoint(x: margin + Splash.crossing.x, y: margin + Splash.size.height - Splash.crossing.y)
        return CGRect(
            x: center.x - Splash.Bar.width / 2, y: center.y - Splash.Bar.height / 2, width: Splash.Bar.width, height: Splash.Bar.height)
    }

    var imageRect: CGRect { CGRect(origin: CGPoint(x: margin, y: margin), size: Splash.size) }

    init(image: CGImage?) {
        root = QuietLayer()
        picture = QuietLayer()
        track = QuietLayer()
        fill = QuietLayer()
        plates = Splash.shadow.map { _ in QuietLayer() }
        halos = Splash.Glow.halos.map { _ in QuietLayer() }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        root.anchorPoint = .zero
        root.bounds = CGRect(origin: .zero, size: Splash.windowSize)
        root.position = .zero
        buildShadows()
        buildPicture(image)
        buildBar()
        CATransaction.commit()
    }

    private func place(_ layer: CALayer, in rect: CGRect, anchor: CGPoint = CGPoint(x: 0.5, y: 0.5)) {
        layer.anchorPoint = anchor
        layer.bounds = CGRect(origin: .zero, size: rect.size)
        layer.position = CGPoint(x: rect.minX + rect.width * anchor.x, y: rect.minY + rect.height * anchor.y)
    }

    private func buildShadows() {
        let outline = CardShape.path(in: CGRect(origin: .zero, size: Splash.size), radius: Splash.cornerRadius)
        for (plate, layer) in zip(plates, Splash.shadow) {
            place(plate, in: imageRect)
            plate.shadowPath = outline
            plate.shadowColor = layer.color.cgColor()
            plate.shadowOpacity = Float(layer.alpha)
            plate.shadowRadius = layer.shadowRadius
            plate.shadowOffset = CGSize(width: 0, height: -layer.offsetY)
            root.addSublayer(plate)
        }
    }

    private func buildPicture(_ image: CGImage?) {
        place(picture, in: imageRect)
        picture.contents = image
        picture.contentsGravity = .resize
        picture.magnificationFilter = .linear
        picture.minificationFilter = .trilinear
        picture.backgroundColor = ColorTokens.graphite[.bg].cgColor()
        picture.cornerRadius = Splash.cornerRadius
        picture.cornerCurve = .continuous
        picture.masksToBounds = true
        root.addSublayer(picture)
    }

    private func buildBar() {
        let capsule = Splash.Bar.height / 2
        place(track, in: bar)
        track.backgroundColor = Splash.Bar.track.cgColor(alpha: Splash.Bar.trackAlpha)
        track.cornerRadius = capsule
        root.addSublayer(track)
        for (halo, spec) in zip(halos, Splash.Glow.halos) {
            place(halo, in: bar)
            let outset = CGRect(origin: .zero, size: bar.size).insetBy(dx: -spec.spread, dy: -spec.spread)
            halo.shadowPath = CGPath(roundedRect: outset, cornerWidth: outset.height / 2, cornerHeight: outset.height / 2, transform: nil)
            halo.shadowColor = Splash.Glow.color.cgColor()
            halo.shadowOpacity = Float(spec.alpha)
            halo.shadowRadius = spec.shadowRadius
            halo.shadowOffset = .zero
            root.addSublayer(halo)
        }
        place(fill, in: bar, anchor: CGPoint(x: 0, y: 0.5))
        fill.backgroundColor = Splash.Bar.fill.cgColor()
        fill.cornerRadius = capsule
        root.addSublayer(fill)
    }

    /// Hands every motion to Core Animation, from `begin`, in the root's own time. `glowEnded` runs when the glow's
    /// animation ends and `faded` when the fade out does. Under Reduce Motion the fades are cuts, so the splash shows
    /// whole from its first frame and the controller's wake removes it, and the glow cuts in without growing. The
    /// glow's animation still runs to its end, so `glowEnded` comes at the same moment.
    func play(reducesMotion: Bool, begin: CFTimeInterval, glowEnded: @escaping @MainActor () -> Void, faded: @escaping @MainActor () -> Void) {
        let fillKeys = Splash.keyframes(.fill)
        let glowKeys = Splash.keyframes(.glow)
        let width = Splash.Bar.width
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        fill.add(
            animation("bounds.size.width", fillKeys, begin: begin) { $0 * width }, forKey: "pli.splash.fill")
        let glow = reducesMotion ? cut(glowKeys, at: Splash.reducedGlowAt) : glowKeys
        let warmth = animation("backgroundColor", glow, begin: begin) { Self.warmer($0) }
        warmth.delegate = Completion(glowEnded)
        fill.add(warmth, forKey: "pli.splash.warmth")
        for halo in halos {
            halo.add(animation("opacity", glow, begin: begin) { $0 }, forKey: "pli.splash.glow")
            if !reducesMotion {
                halo.add(animation("transform.scale.y", glow, begin: begin) { 0.1 + 0.9 * $0 }, forKey: "pli.splash.swell")
            }
        }
        if !reducesMotion {
            let fade = animation("opacity", Splash.keyframes(.opacity), begin: begin) { $0 }
            fade.delegate = Completion(faded)
            root.add(fade, forKey: "pli.splash.fade")
        }
        CATransaction.commit()
    }

    private func cut(_ keys: Splash.Keyframes, at time: TimeInterval) -> Splash.Keyframes {
        let edge = 0.001
        return Splash.Keyframes(
            times: [0, time - edge, time, keys.duration], values: [0, 0, keys.values.last ?? 1, keys.values.last ?? 1],
            curves: Array(repeating: TimingCurve(x1: 0, y1: 0, x2: 1, y2: 1), count: 3))
    }

    private func animation(
        _ keyPath: String, _ keys: Splash.Keyframes, begin: CFTimeInterval, value: (CGFloat) -> Any
    ) -> CAKeyframeAnimation {
        let animation = CAKeyframeAnimation(keyPath: keyPath)
        animation.values = keys.values.map(value)
        animation.keyTimes = keys.times.map { NSNumber(value: $0 / keys.duration) }
        animation.timingFunctions = keys.curves.map(\.timingFunction)
        animation.duration = keys.duration
        animation.beginTime = begin
        animation.fillMode = .both
        animation.isRemovedOnCompletion = false
        return animation
    }

    private static func warmer(_ glow: CGFloat) -> CGColor {
        let (from, to) = (Splash.Bar.fill, Splash.Bar.warmFill)
        func mix(_ a: UInt8, _ b: UInt8) -> CGFloat { (CGFloat(a) + (CGFloat(b) - CGFloat(a)) * glow) / 255 }
        return CGColor(srgbRed: mix(from.red, to.red), green: mix(from.green, to.green), blue: mix(from.blue, to.blue), alpha: 1)
    }
}
