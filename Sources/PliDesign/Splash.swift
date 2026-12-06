import CoreGraphics
import Foundation

extension TimingCurve {
    /// The output at `x` along the clock, solved on the same cubic Bezier Core Animation draws.
    public func progress(at x: Double) -> Double {
        if x <= 0 { return 0 }
        if x >= 1 { return 1 }
        func bezier(_ t: Double, _ a: Double, _ b: Double) -> Double {
            let u = 1 - t
            return 3 * u * u * t * a + 3 * u * t * t * b + t * t * t
        }
        var low = 0.0, high = 1.0
        for _ in 0..<40 {
            let mid = (low + high) / 2
            if bezier(mid, Double(x1), Double(x2)) < x { low = mid } else { high = mid }
        }
        return bezier((low + high) / 2, Double(y1), Double(y2))
    }
}

/// SPEC 12.5. Lengths are points. The source is 1440 x 816 px and draws two pixels to a point, so a file of another
/// density and the same aspect replaces it with no change here but the measurements below.
public enum Splash {
    public static let size = CGSize(width: 720, height: 408)
    public static let cornerRadius: CGFloat = 16
    public static let shadowMargin: CGFloat = 64
    public static var windowSize: CGSize {
        CGSize(width: size.width + 2 * shadowMargin, height: size.height + 2 * shadowMargin)
    }

    /// The inner ring's inner edge, fitted to the pixels of the 1440 x 816 `splash.png` (244.5 px across, its center
    /// 6.0 px right of the image's center and 4.0 px above it, halved to points).
    public static let innerCircleDiameter: CGFloat = 122.3
    public static let innerCircleOffset = CGPoint(x: 3.0, y: 2.0)

    /// Where the drawing's horizontal and vertical lines cross, measured from the same pixels (725.98 px across and
    /// 390.57 px down, halved to points), in points from the image's top left. It sits 3.0 pt right of the image's
    /// center and 8.7 pt above it, so 6.7 pt above the inner circle's center, and the bar is centered on it.
    public static let crossing = CGPoint(x: 363.0, y: 195.3)
    public static var crossingAboveCenter: CGFloat { size.height / 2 - crossing.y }

    /// The length of the drawn horizontal line inside the ring: the chord of the inner circle at the line's height.
    public static var lineChord: CGFloat {
        let rise = crossingAboveCenter - innerCircleOffset.y
        return 2 * (innerCircleDiameter * innerCircleDiameter / 4 - rise * rise).squareRoot()
    }

    public static var center: CGPoint { CGPoint(x: size.width / 2, y: size.height / 2) }

    public enum Bar {
        public static let width: CGFloat = 121.5
        public static let height: CGFloat = 3
        public static let track = SRGB(hex: 0xFFFFFF)
        public static let trackAlpha: CGFloat = 0.28
        /// The mean of the brightest 3 percent of the pixels in the mist's light.
        public static let fill = SRGB(hex: 0xFEEFCE)
        public static let warmFill = SRGB(hex: 0xF8D6A6)
    }

    public struct Halo: Sendable, Hashable {
        public let spread: CGFloat
        public let blur: CGFloat
        public let alpha: CGFloat

        public var shadowRadius: CGFloat { blur / 2 }
    }

    /// The owner's exception to SPEC 15.4's no glows, for the splash only.
    public enum Glow {
        public static let color = SRGB(hex: 0xE4B57D)
        public static let halos = [
            Halo(spread: 3, blur: 8, alpha: 1),
            Halo(spread: 7, blur: 18, alpha: 1),
            Halo(spread: 13, blur: 34, alpha: 1),
            Halo(spread: 22, blur: 56, alpha: 0.8),
            Halo(spread: 34, blur: 84, alpha: 0.5),
        ]
    }

    public static var shadow: [ShadowLayer] { Depth.graphite.overlay }

    public enum Time {
        public static let fadeInEnd: TimeInterval = 0.2
        public static let firstEighthEnd: TimeInterval = 2.2
        public static let fullEnd: TimeInterval = 2.9
        public static let glowEnd: TimeInterval = 3.4
        public static let goneAt: TimeInterval = 4.0
    }

    public static let firstShare: CGFloat = 1.0 / 8.0

    /// The motion doctrine's system holds no symmetric curve, so this is a named gap, set to CSS's ease-in-out. It
    /// lets the bar settle into its eighth before the kick.
    public static let slowCurve = TimingCurve(x1: 0.42, y1: 0, x2: 0.58, y2: 1)
    /// `nextjs-dev-tools`: state changes use one short curve. It decelerates into a soft landing.
    public static let swiftCurve = Motion.markCurve

    public enum Channel: CaseIterable, Sendable {
        case fill, glow, opacity
    }

    public struct Step: Sendable, Hashable {
        public let time: TimeInterval
        public let fill: CGFloat
        public let glow: CGFloat
        public let opacity: CGFloat
        public let curve: TimingCurve?

        func value(_ channel: Channel) -> CGFloat {
            switch channel {
            case .fill: fill
            case .glow: glow
            case .opacity: opacity
            }
        }
    }

    public static let steps: [Step] = [
        Step(time: 0, fill: 0, glow: 0, opacity: 0, curve: nil),
        Step(time: Time.fadeInEnd, fill: 0, glow: 0, opacity: 1, curve: swiftCurve),
        Step(time: Time.firstEighthEnd, fill: firstShare, glow: 0, opacity: 1, curve: slowCurve),
        Step(time: Time.fullEnd, fill: 1, glow: 0, opacity: 1, curve: swiftCurve),
        Step(time: Time.glowEnd, fill: 1, glow: 1, opacity: 1, curve: swiftCurve),
        Step(time: Time.goneAt, fill: 1, glow: 1, opacity: 0, curve: swiftCurve),
    ]

    public struct Keyframes: Sendable, Hashable {
        public let times: [TimeInterval]
        public let values: [CGFloat]
        public let curves: [TimingCurve]

        public init(times: [TimeInterval], values: [CGFloat], curves: [TimingCurve]) {
            self.times = times
            self.values = values
            self.curves = curves
        }

        public var duration: TimeInterval { times.last ?? 0 }

        public func value(at time: TimeInterval) -> CGFloat {
            guard let last = times.indices.last else { return 0 }
            if time <= times[0] { return values[0] }
            if time >= times[last] - 1e-9 { return values[last] }
            let index = times.lastIndex { $0 <= time + 1e-9 } ?? 0
            let span = times[index + 1] - times[index]
            let eased = curves[index].progress(at: (time - times[index]) / span)
            return values[index] + (values[index + 1] - values[index]) * CGFloat(eased)
        }
    }

    public static func keyframes(_ channel: Channel) -> Keyframes {
        let lastChange = steps.indices.dropFirst().last { steps[$0].value(channel) != steps[$0 - 1].value(channel) } ?? 0
        let kept = steps[...lastChange]
        return Keyframes(
            times: kept.map(\.time), values: kept.map { $0.value(channel) }, curves: kept.dropFirst().compactMap(\.curve))
    }

    public static let reducedGlowAt = Time.fullEnd
}
