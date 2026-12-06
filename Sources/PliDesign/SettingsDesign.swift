import CoreGraphics

/// The settings card's sizes (SPEC 11.5). The card, its tiles and its rings are provisional until the owner sees them.
extension Metrics {
    public enum Settings {
        public static let width: CGFloat = 480
        public static let padding: CGFloat = 24
        /// From the title to the first section.
        public static let titleGap: CGFloat = 20
        public static let sectionGap: CGFloat = 28
        /// From a section's label to its control.
        public static let labelGap: CGFloat = 12
        public static let labelLine: CGFloat = 14
        public static let titleLine: CGFloat = 24
        public static let tile: CGFloat = 96
        public static let tileGap: CGFloat = 24
        /// From a tile's foot to its name.
        public static let nameGap: CGFloat = 8
        public static let nameLine: CGFloat = 14
        public static let chosenRing: CGFloat = 2
        public static let ringOffset: CGFloat = 3
        public static let hoverRing: CGFloat = 1
        /// The keyboard ring on a tile sits outside the chosen ring.
        public static let focusOffset: CGFloat = 6
        public static let stepperWidth: CGFloat = 144
        public static let resetGap: CGFloat = 12
        public static let noteGap: CGFloat = 8
        /// The window's content stays this far larger than the card on every side, so Done is never cut off.
        public static let windowMargin: CGFloat = 24
        public static let doneSize = CGSize(width: 64, height: 28)
        /// Between two hairline buttons side by side, as the quit card sets them.
        public static let actionGap: CGFloat = 8
        /// The wordmark's hit area is at least this far across each way.
        public static let hit: CGFloat = 44
        public static let stepperGlyph: CGFloat = 10
        public static let stepperStroke: CGFloat = 1.5

        public static var contentWidth: CGFloat { width - 2 * padding }
    }
}

extension Typography {
    /// The text size stepper's value, in SF Mono.
    public static let stepperValue: CGFloat = 13
}

/// The scrim over the window while settings are open: a blur of what lies behind it, under a tint of `bg`. Both are
/// provisional (SPEC 11.5).
public struct Scrim: Sendable, Hashable {
    /// The Gaussian radius, in points.
    public let blur: CGFloat
    /// The alpha of `bg` over the blur.
    public let tint: CGFloat
}

extension Appearance {
    public var scrim: Scrim {
        switch self {
        case .graphite: Scrim(blur: 12, tint: 0.60)
        case .day: Scrim(blur: 12, tint: 0.55)
        }
    }
}
