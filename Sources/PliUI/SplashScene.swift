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

/// The splash's layers, from the bottom: three shadow plates, the image and the logo. Points count up from the bottom
/// left, as in a window's own layer tree. The whole scene is one window-sized root, so fading its opacity fades the
/// shadow with the image. Every shadow casts from a `shadowPath`, and nothing is rasterized.
@MainActor
final class SplashScene {
    let root: CALayer
    let plates: [CALayer]
    let picture: CALayer
    let logo: WordmarkLayer

    private let margin = Splash.shadowMargin

    var imageRect: CGRect { CGRect(origin: CGPoint(x: margin, y: margin), size: Splash.size) }

    /// The logo's box in the root, counted up from the bottom.
    var logoRect: CGRect {
        let size = Splash.Loader.size, origin = Splash.Loader.origin
        return CGRect(x: margin + origin.x, y: margin + Splash.size.height - origin.y - size.height, width: size.width, height: size.height)
    }

    init(image: CGImage?) {
        root = QuietLayer()
        picture = QuietLayer()
        logo = WordmarkLayer(scale: Splash.Loader.scale)
        plates = Splash.shadow.map { _ in QuietLayer() }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        root.anchorPoint = .zero
        root.bounds = CGRect(origin: .zero, size: Splash.windowSize)
        root.position = .zero
        buildShadows()
        buildPicture(image)
        buildLogo()
        CATransaction.commit()
    }

    private func place(_ layer: CALayer, in rect: CGRect) {
        layer.bounds = CGRect(origin: .zero, size: rect.size)
        layer.position = CGPoint(x: rect.midX, y: rect.midY)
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

    private func buildLogo() {
        let loader = Splash.Loader.self
        logo.paint(
            ink: loader.track.cgColor(alpha: loader.trackAlpha), fill: loader.fill.cgColor(), hues: loader.hues.map { $0.cgColor() })
        logo.frame = logoRect
        root.addSublayer(logo)
        logo.layoutIfNeeded()
    }

    /// Hands every motion to Core Animation, from `begin`, in the root's own time. `warmed` runs when the fill's warmth
    /// ends and `faded` when the fade out does. Under Reduce Motion the logo shows its last frame from the first, warm,
    /// and the fades are cuts, so the controller's wake removes the splash. The warmth's animation still runs to its
    /// end, held at its last value, so `warmed` comes at the same moment.
    func play(reducesMotion: Bool, begin: CFTimeInterval, warmed: @escaping @MainActor () -> Void, faded: @escaping @MainActor () -> Void) {
        let warmKeys = Splash.keyframes(.warmth)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if reducesMotion { logo.hold() } else { logo.play(.splash, begin: begin) }
        logo.fill.fillColor = Self.warmer(1)
        let warmth = animation("fillColor", reducesMotion ? held(warmKeys) : warmKeys, begin: begin) { Self.warmer($0) }
        warmth.delegate = Completion(warmed)
        logo.fill.add(warmth, forKey: "pli.splash.warmth")
        if !reducesMotion {
            let fade = animation("opacity", Splash.keyframes(.opacity), begin: begin) { $0 }
            fade.delegate = Completion(faded)
            root.add(fade, forKey: "pli.splash.fade")
        }
        CATransaction.commit()
    }

    /// The same span, held at its last value throughout.
    private func held(_ keys: Splash.Keyframes) -> Splash.Keyframes {
        let last = keys.values.last ?? 1
        return Splash.Keyframes(
            times: [0, keys.duration], values: [last, last], curves: [TimingCurve(x1: 0, y1: 0, x2: 1, y2: 1)])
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

    static func warmer(_ warmth: CGFloat) -> CGColor {
        let (from, to) = (Splash.Loader.fill, Splash.Loader.warmFill)
        func mix(_ a: UInt8, _ b: UInt8) -> CGFloat { (CGFloat(a) + (CGFloat(b) - CGFloat(a)) * warmth) / 255 }
        return CGColor(srgbRed: mix(from.red, to.red), green: mix(from.green, to.green), blue: mix(from.blue, to.blue), alpha: 1)
    }
}
