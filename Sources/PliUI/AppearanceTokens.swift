import AppKit
import PliDesign

/// One appearance's design tokens as Core Graphics and AppKit colors, built once per appearance, so a recolor never
/// allocates (SPEC 15.1 and 15.4).
public final class AppearanceTokens: Sendable {
    public let appearance: Appearance
    public let colors: ColorTokens
    public let depth: Depth
    /// The line of light inside a card's top edge, white at its alpha.
    public let highlight: CGColor
    /// The fill behind selected text, the palette's own (SPEC 15.1).
    public let selection: NSColor
    /// How much of an inactive frame's content the scrim hides.
    public let inactiveScrim: CGFloat
    private let cgColors: [ColorToken: CGColor]
    private let nsColors: [ColorToken: NSColor]
    private let shadowColors: [SRGB: CGColor]

    fileprivate init(_ appearance: Appearance) {
        self.appearance = appearance
        colors = appearance.colors
        depth = appearance.depth
        highlight = depth.highlight.color.cgColor(alpha: depth.highlight.alpha)
        selection = NSColor(cgColor: appearance.terminal.selection.cgColor()) ?? .selectedTextBackgroundColor
        inactiveScrim = Motion.inactiveScrim(appearance)
        let colors = self.colors
        cgColors = Dictionary(uniqueKeysWithValues: ColorToken.allCases.map { ($0, colors[$0].cgColor()) })
        let cgColors = self.cgColors
        nsColors = cgColors.compactMapValues { NSColor(cgColor: $0) }
        let layers = Elevation.allCases.flatMap { appearance.depth[$0] }
        shadowColors = Dictionary(layers.map { ($0.color, $0.color.cgColor()) }) { first, _ in first }
    }

    public subscript(token: ColorToken) -> CGColor {
        cgColors[token] ?? colors[token].cgColor()
    }

    /// For text drawn through AppKit.
    public func nsColor(_ token: ColorToken) -> NSColor {
        nsColors[token] ?? NSColor(cgColor: self[token]) ?? .textColor
    }

    /// The layer's color, opaque. Its alpha is the layer's `shadowOpacity`.
    public func shadowColor(_ layer: ShadowLayer) -> CGColor {
        shadowColors[layer.color] ?? layer.color.cgColor()
    }

    public static let graphite = AppearanceTokens(.graphite)
    public static let day = AppearanceTokens(.day)

    public static func of(_ appearance: Appearance) -> AppearanceTokens {
        if appearance == .graphite { return graphite }
        if appearance == .day { return day }
        return AppearanceTokensCache.shared.tokens(appearance)
    }
}

extension Appearance {
    public var tokens: AppearanceTokens { .of(self) }

    /// Graphite for any dark appearance and Day for any light one, high contrast included.
    public init(_ appearance: NSAppearance) {
        self = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? .graphite : .day
    }
}

/// Tokens for registered palettes, made once each. Touched only under `lock`.
final class AppearanceTokensCache: @unchecked Sendable {
    static let shared = AppearanceTokensCache()
    private let lock = NSLock()
    private var made: [Appearance: AppearanceTokens] = [:]

    func tokens(_ appearance: Appearance) -> AppearanceTokens {
        lock.withLock {
            if let tokens = made[appearance] { return tokens }
            let tokens = AppearanceTokens(appearance)
            made[appearance] = tokens
            return tokens
        }
    }
}
