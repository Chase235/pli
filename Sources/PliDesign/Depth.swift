import CoreGraphics
import Foundation

/// One layer as CSS and Figma write it. Every layer falls straight down from one light overhead, so x is 0.
public struct ShadowLayer: Sendable, Hashable, CustomStringConvertible {
    public let offsetY: CGFloat
    public let blur: CGFloat
    public let spread: CGFloat
    public let color: SRGB
    public let alpha: CGFloat

    public init(offsetY: CGFloat, blur: CGFloat, spread: CGFloat, color: SRGB, alpha: CGFloat) {
        self.offsetY = offsetY
        self.blur = blur
        self.spread = spread
        self.color = color
        self.alpha = alpha
    }

    /// Core Animation's `shadowRadius` is half the CSS blur.
    public var shadowRadius: CGFloat {
        blur / 2
    }

    public var description: String {
        "0 \(written(offsetY)) \(written(blur)) \(written(spread)) \(color) \(hundredths(alpha))"
    }
}

/// A line of light just inside a card's top edge, drawn within the card's own shape and never as a shadow, so no
/// light falls outside a card to read as a glow. It describes itself in CSS's inset form, which draws the same line.
public struct Highlight: Sendable, Hashable, CustomStringConvertible {
    public let width: CGFloat
    public let color: SRGB
    public let alpha: CGFloat

    public init(width: CGFloat, color: SRGB, alpha: CGFloat) {
        self.width = width
        self.color = color
        self.alpha = alpha
    }

    public var description: String {
        "inset 0 \(written(width)) 0 0 \(color) \(hundredths(alpha))"
    }
}

/// A length as the spec writes it: 10, not 10.0. Infinity and values past `Int`'s range print as doubles.
private func written(_ length: CGFloat) -> String {
    Int(exactly: length).map(String.init) ?? String(Double(length))
}

private func hundredths(_ alpha: CGFloat) -> String {
    String(format: "%.2f", Double(alpha))
}

public enum Elevation: Sendable, CaseIterable {
    case rest
    case lifted
    case overlay
}

/// SPEC 15.4. Day casts its own ink, never black, so its shadows keep the ground's warm hue.
public struct Depth: Sendable, Hashable {
    public let rest: [ShadowLayer]
    public let lifted: [ShadowLayer]
    public let overlay: [ShadowLayer]
    public let highlight: Highlight
    /// The fill an overlay card floats on.
    public let overlayFill: ColorToken

    public subscript(level: Elevation) -> [ShadowLayer] {
        switch level {
        case .rest: rest
        case .lifted: lifted
        case .overlay: overlay
        }
    }

    public static let graphite: Depth = {
        let black = SRGB(hex: 0x000000)
        return Depth(
            rest: [
                ShadowLayer(offsetY: 1, blur: 2, spread: 0, color: black, alpha: 0.40),
                ShadowLayer(offsetY: 3, blur: 6, spread: 0, color: black, alpha: 0.30),
            ],
            lifted: [
                ShadowLayer(offsetY: 2, blur: 4, spread: 0, color: black, alpha: 0.36),
                ShadowLayer(offsetY: 5, blur: 10, spread: 0, color: black, alpha: 0.45),
            ],
            overlay: [
                ShadowLayer(offsetY: 2, blur: 4, spread: 0, color: black, alpha: 0.36),
                ShadowLayer(offsetY: 8, blur: 16, spread: 0, color: black, alpha: 0.40),
                ShadowLayer(offsetY: 16, blur: 32, spread: 0, color: black, alpha: 0.50),
            ],
            highlight: Highlight(width: 1, color: SRGB(hex: 0xFFFFFF), alpha: 0.04),
            overlayFill: .surfaceRaised
        )
    }()

    public static let day: Depth = {
        let ink = ColorTokens.day.text
        return Depth(
            rest: [
                ShadowLayer(offsetY: 1, blur: 2, spread: 0, color: ink, alpha: 0.10),
                ShadowLayer(offsetY: 3, blur: 6, spread: 0, color: ink, alpha: 0.06),
            ],
            lifted: [
                ShadowLayer(offsetY: 2, blur: 4, spread: 0, color: ink, alpha: 0.08),
                ShadowLayer(offsetY: 5, blur: 10, spread: 0, color: ink, alpha: 0.10),
            ],
            overlay: [
                ShadowLayer(offsetY: 2, blur: 4, spread: 0, color: ink, alpha: 0.08),
                ShadowLayer(offsetY: 8, blur: 16, spread: 0, color: ink, alpha: 0.08),
                ShadowLayer(offsetY: 16, blur: 32, spread: 0, color: ink, alpha: 0.10),
            ],
            highlight: Highlight(width: 1, color: SRGB(hex: 0xFFFFFF), alpha: 0.55),
            overlayFill: .surfaceLifted
        )
    }()
}

extension Appearance {
    public var depth: Depth {
        switch self {
        case .graphite: .graphite
        case .day: .day
        }
    }
}
