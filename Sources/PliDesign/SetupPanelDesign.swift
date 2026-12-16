import CoreGraphics

/// The install panel's lengths, from Figma round 1, frame C (2098:425589), the owner's pick of 2026-12-15.
extension Metrics {
    public enum SetupPanel {
        public static let titleLine: CGFloat = 20
        public static let line: CGFloat = 19
        /// From the title to the line.
        public static let lineGap: CGFloat = 8
        /// From the line to the button.
        public static let buttonGap: CGFloat = 22
        public static let buttonHeight: CGFloat = 30
        /// Each side of the button's label.
        public static let buttonPadding: CGFloat = 14
        public static let buttonRadius: CGFloat = ViewSwitch.radius

        public static var height: CGFloat { titleLine + lineGap + line + buttonGap + buttonHeight }
    }
}
