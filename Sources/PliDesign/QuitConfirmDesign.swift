import CoreGraphics

/// The quit confirmation's lengths (SPEC 11.10). Most are settings' own lengths, so the card reads as the settings card
/// at a smaller size. Provisional until the owner sees it.
extension Metrics {
    public enum QuitConfirm {
        /// Settings' width, which the line fits with 2 pt to spare.
        public static let width: CGFloat = Settings.width
        public static let padding: CGFloat = Settings.padding
        public static let titleLine: CGFloat = Settings.titleLine
        /// From the title to the line.
        public static let lineGap: CGFloat = 8
        public static let line: CGFloat = 18
        /// From the line to the buttons.
        public static let footGap: CGFloat = Settings.sectionGap
        public static let button: CGSize = Settings.doneSize
        public static let buttonGap: CGFloat = Settings.actionGap

        public static var contentWidth: CGFloat { width - 2 * padding }
        public static var height: CGFloat { padding + titleLine + lineGap + line + footGap + button.height + padding }
    }
}

/// What the card says, in the owner's frame word and with pli in lowercase.
public enum QuitConfirmText {
    public static let title = "Quit pli?"
    public static let line = "Your sessions keep running, and pli picks them up when it opens again."
    public static let cancel = "Cancel"
    public static let quit = "Quit"
    /// The line's width in SF Pro 13, rounded up, as the card was measured on macOS 27. A test in PliUI measures it again.
    public static let lineWidth: CGFloat = 430
}

extension Appearance {
    /// The fill of the one primary control in a view (RUL-CORE-014). It takes the ink and spends no accent, since the
    /// accent marks what is active.
    public var primaryFill: ColorToken { .text }

    /// The label on that fill: the overlay card's own fill, so the label reads as a cut through the button.
    public var primaryLabel: ColorToken { depth.overlayFill }
}
