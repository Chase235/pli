import AppKit
import CoreText
import QuartzCore
@testable import PliUI

extension CATextLayer {
    /// What the layer says, whether it holds a plain string or an attributed one.
    var text: String? { (string as? String) ?? (string as? NSAttributedString)?.string }

    /// The face it draws in, set on the layer for a plain string or carried by an attributed one.
    var face: NSFont? {
        guard let attributed = string as? NSAttributedString else { return font as? NSFont }
        guard attributed.length > 0 else { return nil }
        return attributed.attribute(NSAttributedString.Key(kCTFontAttributeName as String), at: 0, effectiveRange: nil) as? NSFont
    }

    /// The color it draws in, likewise.
    var ink: CGColor? {
        guard let attributed = string as? NSAttributedString else { return foregroundColor }
        guard attributed.length > 0 else { return nil }
        let value = attributed.attribute(NSAttributedString.Key(kCTForegroundColorAttributeName as String), at: 0, effectiveRange: nil)
        return value.map { $0 as! CGColor }
    }
}

/// The text layers under `root` that are showing, in order of depth.
func shownTexts(_ root: CALayer) -> [String] {
    var found: [String] = []
    func walk(_ layer: CALayer) {
        guard !layer.isHidden else { return }
        if let text = layer as? CATextLayer, let words = text.text { found.append(words) }
        for child in layer.sublayers ?? [] { walk(child) }
    }
    walk(root)
    return found
}
