import AppKit
import PliDesign
import QuartzCore

/// A button as the cards draw it: a hairline edge in the view switch's radius and its title centered in `text`. It
/// draws nothing until told, and nothing in it animates.
final class HairlineButtonLayer: QuietLayer {
    /// Quiet is a hairline edge and a `text` label. Primary is the one filled control in a view (RUL-CORE-014), in the
    /// palette's ink with the card's own fill as its label.
    enum Emphasis { case quiet, primary }

    private let title = TextLayer()

    override init() {
        super.init()
        cornerRadius = Metrics.ViewSwitch.radius
        cornerCurve = .continuous
        borderWidth = Metrics.hairline
        addSublayer(title)
    }

    override init(layer: Any) { super.init(layer: layer) }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    /// Shows the button at `rect`, or hides it. A disabled button dims its label.
    @MainActor
    func update(
        _ text: String, in rect: CGRect, shown: Bool = true, emphasis: Emphasis = .quiet, enabled: Bool = true, font: NSFont = Fonts.name,
        tokens: AppearanceTokens, scale: CGFloat
    ) {
        isHidden = !shown
        guard shown else { return }
        frame = rect
        let primary = emphasis == .primary
        let appearance = tokens.appearance
        backgroundColor = primary ? tokens[appearance.primaryFill] : nil
        borderColor = primary ? tokens[appearance.primaryFill] : tokens[.hairline]
        let ink: ColorToken = !enabled ? .textDim : primary ? appearance.primaryLabel : .text
        title.set(text, font: font, color: tokens[ink], alignment: .center, scale: scale)
        title.place(x: 0, centerY: rect.height / 2, width: rect.width)
    }
}
