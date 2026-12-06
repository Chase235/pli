import CoreGraphics
import Foundation

public struct Spring: Sendable, Hashable {
    public let perceptualDuration: TimeInterval
    public let bounce: Double
}

public struct TimingCurve: Sendable, Hashable {
    public let x1: Float
    public let y1: Float
    public let x2: Float
    public let y2: Float

    public init(x1: Float, y1: Float, x2: Float, y2: Float) {
        self.x1 = x1
        self.y1 = y1
        self.x2 = x2
        self.y2 = y2
    }
}

/// SPEC 12. No spring bounces, because a keystroke carries no momentum and an overshoot breaks the even gap,
/// and exits run faster than entrances.
public enum Motion {
    public static let relayout = Spring(perceptualDuration: 0.25, bounce: 0)
    public static let exit = Spring(perceptualDuration: 0.18, bounce: 0)
    public static let markDuration: TimeInterval = 0.15
    public static let markCurve = TimingCurve(x1: 0.23, y1: 0.88, x2: 0.26, y2: 0.92)
    /// Long enough that a pointer crossing a folder row on its way elsewhere lifts nothing.
    public static let liftDwell: TimeInterval = 0.1
    public static let liftedScrim: CGFloat = 0.15

    /// Day fades less than Graphite, so faded text still reads 4.5 to 1 in both.
    public static func inactiveScrim(_ appearance: Appearance) -> CGFloat {
        switch appearance {
        case .graphite: 0.48
        case .day: 0.30
        }
    }
}
