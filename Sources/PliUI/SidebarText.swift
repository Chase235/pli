import AppKit
import CoreText
import PliDesign
import QuartzCore

/// A line of text in a layer that never animates on its own. It takes its color from a token's CGColor, so a recolor
/// is one call, and it sizes itself to one line of its face so a caller can center it.
///
/// A line holds a plain string with its face and color on the layer, because Core Animation draws nothing for an
/// attributed string that carries its own font once the line must be cut short. Only a tracked line, which a plain
/// string cannot carry, is attributed, and those are short words that are never cut.
final class TextLayer: CATextLayer {
    private(set) var lineHeight: CGFloat = 0
    private var key: Key?

    private struct Key: Equatable {
        var text: String
        var font: String
        var size: CGFloat
        var color: CGColor
        var kern: CGFloat
        var alignment: CATextLayerAlignmentMode
        var scale: CGFloat
    }

    override init() {
        super.init()
        isWrapped = false
        truncationMode = .end
        allowsFontSubpixelQuantization = true
    }

    /// Core Animation copies the layer for its presentation tree.
    override init(layer: Any) {
        super.init(layer: layer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func action(forKey event: String) -> (any CAAction)? { nil }

    /// Sets the text, and does nothing when nothing changed.
    func set(
        _ text: String, font: NSFont, color: CGColor, kern: CGFloat = 0, alignment: CATextLayerAlignmentMode = .left, scale: CGFloat
    ) {
        let next = Key(text: text, font: font.fontName, size: font.pointSize, color: color, kern: kern, alignment: alignment, scale: scale)
        guard next != key else { return }
        key = next
        if kern != 0 {
            let attributes: [NSAttributedString.Key: Any] = [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): color,
                NSAttributedString.Key(kCTKernAttributeName as String): kern,
            ]
            string = NSAttributedString(string: text, attributes: attributes)
        } else {
            self.font = font
            fontSize = font.pointSize
            foregroundColor = color
            string = text
        }
        alignmentMode = alignment
        contentsScale = scale
        lineHeight = (font.ascender - font.descender + font.leading).rounded(.up)
    }

    /// Centers the line on `centerY`, `width` wide from `x`.
    func place(x: CGFloat, centerY: CGFloat, width: CGFloat) {
        frame = CGRect(x: x, y: centerY - lineHeight / 2, width: max(0, width), height: lineHeight)
    }

    /// Core Animation draws the first baseline one ascender below the layer's top.
    func place(x: CGFloat, baseline: CGFloat, width: CGFloat, font: NSFont) {
        frame = CGRect(x: x, y: baseline - font.ascender, width: max(0, width), height: lineHeight)
    }
}

enum SidebarText {
    /// The width a line of `text` takes in `font`, with `kern` after each letter.
    static func width(_ text: String, font: NSFont, kern: CGFloat = 0) -> CGFloat {
        var attributes: [NSAttributedString.Key: Any] = [.font: font]
        if kern != 0 { attributes[.kern] = kern }
        return NSAttributedString(string: text, attributes: attributes).size().width.rounded(.up)
    }

    /// How many lines `text` takes in `font` when it wraps to `width`.
    static func lines(_ text: String, font: NSFont, width: CGFloat) -> Int {
        guard width > 0 else { return 1 }
        let rect = NSAttributedString(string: text, attributes: [.font: font]).boundingRect(
            with: CGSize(width: width, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin])
        let line = (font.ascender - font.descender + font.leading).rounded(.up)
        return max(1, Int((rect.height / line).rounded()))
    }
}
