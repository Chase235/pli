import CoreGraphics

/// The usage card's sizes (SPEC 11.14). It takes settings' padding, title, labels, foot and Done, so the two cards read
/// as one kit. Provisional until the owner sees it.
extension Metrics {
    public enum UsageCard {
        public static let width: CGFloat = 560
        public static let padding: CGFloat = Settings.padding
        public static let titleLine: CGFloat = Settings.titleLine
        public static let titleGap: CGFloat = Settings.titleGap
        public static let sectionGap: CGFloat = Settings.sectionGap
        public static let labelLine: CGFloat = Settings.labelLine
        public static let labelGap: CGFloat = Settings.labelGap
        public static let tabsWidth: CGFloat = 240

        public static let nameLine: CGFloat = 18
        public static let detailGap: CGFloat = 2
        public static let detailLine: CGFloat = 14
        public static let barGap: CGFloat = 10
        public static let bar: CGFloat = 6
        public static let rowGap: CGFloat = 24
        public static let paceWidth: CGFloat = 2
        public static let paceReach: CGFloat = 2

        public static let cell: CGFloat = 12
        public static let cellGap: CGFloat = 3
        public static let cellRadius: CGFloat = 2
        /// `text` at these alphas fills the four busier quarters of the active days; an empty day takes `hairline`.
        public static let heat: [CGFloat] = [0.22, 0.42, 0.66, 1]
        public static let datesGap: CGFloat = 8
        public static let tableRow: CGFloat = 24
        public static let tableColumn: CGFloat = 112
        public static let factsGap: CGFloat = 12

        public static let models = 5

        public static var contentWidth: CGFloat { width - 2 * padding }
    }
}
