import CoreGraphics

/// The usage gauges above the wordmark plate (SPEC 11.12). On a narrow card the radii shrink and the strokes and type
/// hold, as the gauge report asks. On a wide one the whole dial grows, strokes and type with it, up to double.
extension Metrics {
    public enum Gauge {
        public static let diameter: CGFloat = 92
        /// Below this a dial drops its minor ticks, the order Porsche's small dials shed marks in.
        public static let minorTicksFloor: CGFloat = 86
        /// Under this the numeral crowds the arc, so the band leaves the card rather than shrink further.
        public static let smallest: CGFloat = 64
        public static let cardAllowance: CGFloat = 44
        /// The largest dial, which a 32 inch display at full screen reaches.
        public static let largest: CGFloat = 172
        /// A grown dial takes this share of its half of the card, so it sits a little inside its room.
        public static let grownShare: CGFloat = 0.94
        /// Between two grown dials, twice the narrow card's gutter, so the larger pair still reads as two.
        public static let grownGutter: CGFloat = 24

        /// Degrees clockwise from 12 o'clock: zero at 8, the limit at 4.
        public static let start: CGFloat = -120
        public static let sweep: CGFloat = 240

        public static let tickOuter: CGFloat = 46
        public static let minorInner: CGFloat = 43
        public static let majorInner: CGFloat = 41.5
        public static let fillRadius: CGFloat = 38.5
        public static let paceInner: CGFloat = 35
        public static let paceOuter: CGFloat = 42

        public static let minorWeight: CGFloat = 1
        public static let majorWeight: CGFloat = 1.5
        public static let fillWeight: CGFloat = 3
        public static let paceWeight: CGFloat = 2
        public static let numeral: CGFloat = 20

        public static let center: CGFloat = 46
        public static let cell: CGFloat = 70
        public static let labelRise: CGFloat = 13
        /// From the dial's cell to the reset line's cap, scaled with a grown dial so the caption never crowds the arc.
        public static let resetGap: CGFloat = 16
        public static let resetCap: CGFloat = 8
        public static let resetDescent: CGFloat = 3
        /// Baseline to baseline from the reset line to the updated line under it, the usage card's detail line.
        public static let lineGap: CGFloat = 14

        public static let majors: [Double] = [0, 0.5]
        public static let minors: [Double] = [0.1, 0.2, 0.3, 0.4, 0.6, 0.7, 0.8, 0.9]
        public static let limit: Double = 1

        /// CodexBar's guard: nine minutes into a window any burst would read as running ahead.
        public static let paceGuard: Double = 0.03
        public static let warnMargin: Double = 0.10

        public static func diameter(cardWidth: CGFloat) -> CGFloat {
            let grown = ((cardWidth - 2 * Metrics.Sidebar.padding - grownGutter) / 2 * grownShare).rounded(.down)
            if grown > diameter { return min(largest, grown) }
            return max(0, min(diameter, ((cardWidth - cardAllowance) / 2).rounded(.down)))
        }

        /// What strokes, type and the label's rise multiply by: the dial's own scale once it grows past the drawn size.
        public static func growth(_ diameter: CGFloat) -> CGFloat { max(1, scale(diameter)) }

        public static func scale(_ diameter: CGFloat) -> CGFloat { diameter / Self.diameter }

        public static func cell(_ diameter: CGFloat) -> CGFloat { cell * scale(diameter) }

        public static func resetBaseline(_ diameter: CGFloat) -> CGFloat { cell(diameter) + resetGap * growth(diameter) + resetCap }

        public static func updatedBaseline(_ diameter: CGFloat) -> CGFloat { resetBaseline(diameter) + lineGap }

        public static func band(_ diameter: CGFloat) -> CGFloat { updatedBaseline(diameter) + resetDescent }

        public static func angle(_ share: Double) -> CGFloat {
            start + sweep * CGFloat(min(max(share, 0), 1))
        }

        /// y grows downward, as in the sidebar card's layers.
        public static func point(_ share: Double, radius: CGFloat, center: CGPoint) -> CGPoint {
            let radians = angle(share) * .pi / 180
            return CGPoint(x: center.x + radius * sin(radians), y: center.y - radius * cos(radians))
        }

        public static func warns(used: Double, elapsed: Double) -> Bool {
            used >= 1 || (elapsed >= paceGuard && used - elapsed >= warnMargin)
        }

        public static func showsPace(elapsed: Double) -> Bool { elapsed >= paceGuard }
    }
}
