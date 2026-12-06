import CoreGraphics

/// The command palette's sizes (SPEC 13). Its width, anchor and field follow Ghostty's palette, which the interface
/// research measured; the rest keep the sidebar's padding and row radius. Provisional.
extension Metrics {
    public enum CommandPalette {
        /// The card is never wider than this.
        public static let maxWidth: CGFloat = 500
        /// The card's top edge, as a fraction of the window's height.
        public static let top: CGFloat = 0.05
        public static let padding: CGFloat = 16
        public static let headerHeight: CGFloat = 28
        public static let fieldHeight: CGFloat = 48
        /// Above and below a row's text.
        public static let rowPadding: CGFloat = 8
        public static let rowTextHeight: CGFloat = 16
        public static let rowGap: CGFloat = 4
        /// Between the list's edge and its rows, and under the last row.
        public static let listInset: CGFloat = 8
        /// More matches scroll inside the list.
        public static let maxRows = 8
        /// Between a row's action, its target and its shortcut.
        public static let columnGap: CGFloat = 12

        public static let rowHeight: CGFloat = 2 * rowPadding + rowTextHeight
        public static let rowPitch: CGFloat = rowHeight + rowGap
    }
}

extension Typography {
    /// The palette's query field, in light SF Pro.
    public static let paletteField: CGFloat = 20
}

extension Appearance {
    /// The fill under the palette's selected row. Everything on it takes `text`, which reads 9.2 to 1 in Graphite
    /// and 8.5 to 1 in Day, and it parts from the overlay fill by 1.39 to 1 in both.
    public var paletteSelection: ColorToken {
        switch self {
        case .graphite: .hairlineActive
        case .day: .hairline
        }
    }
}
