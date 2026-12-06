import CoreGraphics

/// The plate the wordmark sits on at the sidebar card's foot (SPEC 11.4). Its size comes from the wordmark's height and
/// the golden ratio, so nothing here is typed in but the optical center, which is measured.
extension Metrics {
    public enum Plate {
        /// The golden ratio. PliLayout's `GoldenRatio.phi` is the same number, and a test holds the two together.
        public static let ratio: CGFloat = (1 + CGFloat(5).squareRoot()) / 2
        /// Above and below the wordmark's box: its height times the golden ratio.
        public static let padding: CGFloat = ratio * Wordmark.size.height
        /// From the plate's top edge to the card's bottom edge.
        public static let height: CGFloat = Wordmark.size.height + 2 * padding
        /// Where the eye reads the wordmark's center, in the drawing's own points from its top left: the centroid of the
        /// filled area of the three paths, holes taken out. A test measures it again from the path data.
        public static let opticalCenter = CGPoint(x: 23.563, y: 17.070)
        /// How far that is from the center of the drawing's box.
        public static var opticalOffset: CGSize {
            CGSize(width: opticalCenter.x - Wordmark.size.width / 2, height: opticalCenter.y - Wordmark.size.height / 2)
        }
    }
}
