import CoreGraphics

/// The usage gauges above the wordmark plate (SPEC 11.12), drawn on page "pli · gauges · round 1", section "Gauges,
/// round 4d". Lengths are in the drawn 84 pt dial. On a narrow card the radii shrink and the strokes and type hold, as
/// the gauge report asks. On a wide one the whole dial grows, strokes and type with it.
extension Metrics {
    public enum Gauge {
        public static let diameter: CGFloat = 84
        /// Below this a dial drops its minor ticks, the order Porsche's small dials shed marks in.
        public static let minorTicksFloor: CGFloat = 78
        /// Under this the reading crowds the scale, so the container leaves the card rather than shrink further.
        public static let smallest: CGFloat = 64
        public static let cardAllowance: CGFloat = 60
        public static let largest: CGFloat = 157
        /// A grown dial takes this share of its half of the card, so it sits a little inside its room.
        public static let grownShare: CGFloat = 0.86
        /// Between two grown dials, so the larger pair still reads as two.
        public static let grownGutter: CGFloat = 24

        /// Degrees clockwise from 12 o'clock: zero at 8, the limit at 4. The third of the face below is the needle's
        /// gap, which the label and the reading take.
        public static let start: CGFloat = -120
        public static let sweep: CGFloat = 240

        public static let center: CGFloat = 42
        public static let ringWeight: CGFloat = 1.5
        public static let tickOuter: CGFloat = 36
        public static let minorInner: CGFloat = 33.5
        public static let majorInner: CGFloat = 30.5
        /// The printed limit band runs along the majors' inner ends.
        public static let bandRadius: CGFloat = 29.4
        /// The pace mark is a triangle outside the scale, its point inward.
        public static let paceTip: CGFloat = 37
        public static let paceBase: CGFloat = 40
        public static let paceHalfWidth: CGFloat = 2.2
        public static let needleTip: CGFloat = 33.5
        public static let needleTail: CGFloat = 6.5
        public static let needleTipHalfWidth: CGFloat = 0.45
        public static let needleTailHalfWidth: CGFloat = 1.4
        public static let hub: CGFloat = 9
        public static let pin: CGFloat = 3

        public static let minorWeight: CGFloat = 1
        public static let majorWeight: CGFloat = 1.75
        public static let bandWeight: CGFloat = 1.5

        public static let numeral: CGFloat = 14
        public static let label: CGFloat = 8.5
        public static let labelTracking: CGFloat = 0.10
        /// How far below the hub the label's and the reading's capitals center.
        public static let labelDrop: CGFloat = 14
        public static let readingDrop: CGFloat = 27
        /// A reading wider than this, such as an amount, shrinks to fit the gap.
        public static let readingWidth: CGFloat = 38

        /// Between the two dials, which sit centered on the card.
        public static let gap: CGFloat = 22

        public static let majors: [Double] = (0...10).map { Double($0) / 10 }
        public static let minors: [Double] = (0..<10).map { (Double($0) + 0.5) / 10 }
        public static let limitFrom: Double = 0.8

        /// CodexBar's guard: nine minutes into a window any burst would read as running ahead.
        public static let paceGuard: Double = 0.03
        public static let warnMargin: Double = 0.10

        public static func diameter(cardWidth: CGFloat) -> CGFloat {
            let grown = ((cardWidth - 2 * Metrics.Sidebar.padding - grownGutter) / 2 * grownShare).rounded(.down)
            if grown > diameter { return min(largest, grown) }
            return max(0, min(diameter, ((cardWidth - cardAllowance) / 2).rounded(.down)))
        }

        /// What strokes, type and the fill around the dial multiply by: the dial's own scale once it grows past the
        /// drawn size.
        public static func growth(_ diameter: CGFloat) -> CGFloat { max(1, scale(diameter)) }

        public static func scale(_ diameter: CGFloat) -> CGFloat { diameter / Self.diameter }

        /// The dials' band: their height, since nothing surrounds them.
        public static func band(_ diameter: CGFloat) -> CGFloat { diameter }

        /// Both dials and the gap between them, which grows with a grown dial.
        public static func pairWidth(_ diameter: CGFloat) -> CGFloat { 2 * diameter + gap * growth(diameter) }

        /// The face sits behind its ring: a shade from above and a faint lift at its foot, both inside the face. A dark
        /// face takes a deeper shade and a fainter lift, so the depth reads on either plate.
        public static func faceDepth(dark: Bool) -> (shade: ShadowLayer, lift: ShadowLayer) {
            (ShadowLayer(offsetY: 2.5, blur: 7, spread: 0, color: SRGB(hex: 0x000000), alpha: dark ? 0.6 : 0.26),
             ShadowLayer(offsetY: -1, blur: 2, spread: 0, color: SRGB(hex: 0xFFFFFF), alpha: dark ? 0.06 : 0.5))
        }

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
