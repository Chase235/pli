import AppKit
import PliDesign
import PliLayout
import PliState
import QuartzCore

/// A text layer that never animates on its own.
final class QuietTextLayer: CATextLayer {
    override func action(forKey event: String) -> (any CAAction)? { nil }
}

/// The 48 pt strip across a frame's top (SPEC 8.5): the state mark 20 pt from the left edge, the repository and
/// worktree name after it in SF Mono 11 `textDim`, and the frame number right-aligned 20 pt from the right edge in SF Mono
/// 11 `textFaint`. All three center on the strip's midline. A miniature too small for the whole strip shows the mark
/// alone where the strip's mark sits, or nothing (SPEC 8.5), and in a strip too narrow for the name and the number the
/// number goes first and then the name, since the mark is what a person scans for. The name and the number sit in the card's faded content;
/// the mark sits above the scrim at full strength, so a ring that needs the user never fades.
@MainActor
final class LabelStrip {
    /// Between the mark's right edge and the name.
    private static let markGap: CGFloat = 8
    /// The number's layer, wide enough for any frame number.
    private static let numberWidth: CGFloat = 48

    let markLayer: MarkLayer
    let nameLayer = QuietTextLayer()
    let numberLayer = QuietTextLayer()

    var number = 0 {
        didSet {
            guard number != oldValue else { return }
            drawNumber()
            place()
        }
    }

    var name = "" {
        didSet { if name != oldValue { drawName() } }
    }

    /// The mark. A change after the first runs the mark transition (SPEC 12.1).
    var mark: Mark {
        get { markLayer.mark }
        set { setMark(newValue, animated: hasShownMark) }
    }

    /// The palette it draws in. A change recolors at once.
    var appearance = Appearance.graphite {
        didSet {
            guard appearance != oldValue else { return }
            markLayer.appearance = appearance
            drawName()
            drawNumber()
        }
    }

    /// The backing scale its text draws at.
    var scale: CGFloat = 2 {
        didSet {
            guard scale != oldValue else { return }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            nameLayer.contentsScale = scale
            numberLayer.contentsScale = scale
            CATransaction.commit()
        }
    }

    /// A miniature's strip lets its name run up to the number's own digits, where a text frame's keeps room for any
    /// frame number, since a miniature's strip can be a few dozen points across.
    var isCompact = false {
        didSet { if isCompact != oldValue { place() } }
    }

    /// What of the strip shows. A text frame always shows the whole strip.
    var form = LabelForm.strip {
        didSet { if form != oldValue { place() } }
    }

    private var hasShownMark = false
    private var strip = CGRect.zero

    init(content: CALayer, steady: CALayer, mark: Mark = .smallDimDot) {
        markLayer = MarkLayer(mark: mark)
        for text in [nameLayer, numberLayer] {
            text.isWrapped = false
            text.truncationMode = .end
            text.contentsScale = scale
            content.addSublayer(text)
        }
        nameLayer.alignmentMode = .left
        nameLayer.contentsGravity = .topLeft
        numberLayer.alignmentMode = .right
        numberLayer.contentsGravity = .topRight
        steady.addSublayer(markLayer)
        drawName()
        drawNumber()
    }

    func setMark(_ mark: Mark, animated: Bool) {
        markLayer.setMark(mark, animated: animated)
        hasShownMark = true
    }

    /// Places the three parts on the strip, in the card's coordinates counted from its top left.
    func layout(in strip: CGRect) {
        self.strip = strip
        place()
    }

    private func place() {
        let lineHeight = Self.lineHeight
        let top = (strip.midY - lineHeight / 2).rounded(.down)
        let markSize = Metrics.Mark.diameter
        let nameLeft = strip.minX + markSize + Self.markGap
        let numberLeft = strip.maxX - Self.numberWidth
        let digits = Self.digitsWidth(number)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        markLayer.frame = CGRect(x: strip.minX, y: strip.midY - markSize / 2, width: markSize, height: markSize)
        nameLayer.frame = CGRect(
            x: nameLeft, y: top, width: max(0, (isCompact ? strip.maxX - digits : numberLeft) - Self.markGap - nameLeft),
            height: lineHeight)
        numberLayer.frame = CGRect(x: numberLeft, y: top, width: Self.numberWidth, height: lineHeight)
        let whole = form == .strip
        let numberFits = whole && strip.width >= markSize + Self.markGap + digits
        let nameFits = numberFits && nameLayer.frame.width >= Metrics.Miniature.nameLeast
        markLayer.isHidden = form == .none
        numberLayer.isHidden = !numberFits
        nameLayer.isHidden = !nameFits
        CATransaction.commit()
    }

    private static func digitsWidth(_ number: Int) -> CGFloat {
        let font = Fonts.data
        let glyph = font.maximumAdvancement.width
        return glyph * CGFloat(String(number).count)
    }

    private static var lineHeight: CGFloat {
        let font = Fonts.data
        return (font.ascender - font.descender + font.leading).rounded(.up)
    }

    /// What the frame's room adds after its name, such as the model it runs.
    var detail: String? {
        didSet { if detail != oldValue { drawName() } }
    }

    private func drawName() {
        draw(nameLayer, text: [name, detail].compactMap(\.self).joined(separator: " \u{B7} "), token: .textDim)
    }

    private func drawNumber() {
        draw(numberLayer, text: number > 0 ? "\(number)" : "", token: .textFaint)
    }

    /// A plain string with the face and color on the layer. Core Animation draws nothing for an attributed string that
    /// carries its own font once it must cut the line short, so a name wider than its layer would show no name at all.
    private func draw(_ layer: CATextLayer, text: String, token: ColorToken) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.font = Fonts.data
        layer.fontSize = Fonts.data.pointSize
        layer.foregroundColor = appearance.tokens[token]
        layer.string = text
        CATransaction.commit()
    }
}
