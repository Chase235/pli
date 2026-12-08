import Foundation

/// A palette pli draws in (SPEC 15.1). Graphite and Day come with every build, and a build may register more; each is
/// defined by its tokens, its terminal colors, its depth and its polarity.
public struct Appearance: Hashable, Sendable, CaseIterable, CustomStringConvertible {
    public let id: String

    /// Inside the module, so two palettes can name each other as opposites before both are registered.
    init(id: String) { self.id = id }

    public static let graphite = Appearance(id: "graphite")
    public static let day = Appearance(id: "day")

    public var description: String { id }

    /// Every listed palette, Graphite and Day first, then registered ones in the order they came.
    public static var allCases: [Appearance] { AppearanceRegistry.shared.listed }

    /// Every palette that resolves, listed or not.
    public static var registered: [Appearance] { AppearanceRegistry.shared.all }

    /// Adds a palette, or returns the one already under `id`. An unlisted palette resolves but no loop over every
    /// palette meets it.
    @discardableResult
    public static func register(_ id: String, _ definition: AppearanceDefinition, listed: Bool = true) -> Appearance {
        AppearanceRegistry.shared.register(Appearance(id: id), definition, listed: listed)
    }

    public var definition: AppearanceDefinition { AppearanceRegistry.shared.definition(self) }

    /// What a program that asks the terminal for its color scheme is told (SPEC 8.6).
    public var isDark: Bool { definition.isDark }

    /// The palette the sidebar's plate sets the wordmark in (SPEC 11.4).
    public var opposite: Appearance { definition.opposite }
}

public struct AppearanceDefinition: Sendable {
    public let isDark: Bool
    public let opposite: Appearance
    public let colors: ColorTokens
    public let terminal: TerminalPalette
    public let depth: Depth
    /// How far an inactive frame's content fades toward the ground (SPEC 12).
    public let inactiveScrim: CGFloat
    public let scrim: Scrim
    /// The token under the command palette's selected row.
    public let paletteSelection: ColorToken

    public init(
        isDark: Bool, opposite: Appearance, colors: ColorTokens, terminal: TerminalPalette, depth: Depth, inactiveScrim: CGFloat,
        scrim: Scrim, paletteSelection: ColorToken
    ) {
        self.isDark = isDark
        self.opposite = opposite
        self.colors = colors
        self.terminal = terminal
        self.depth = depth
        self.inactiveScrim = inactiveScrim
        self.scrim = scrim
        self.paletteSelection = paletteSelection
    }
}

/// The palettes that resolve. Touched only under `lock`.
final class AppearanceRegistry: @unchecked Sendable {
    static let shared = AppearanceRegistry()

    private let lock = NSLock()
    private var definitions: [Appearance: AppearanceDefinition]
    private var order: [(appearance: Appearance, listed: Bool)]

    private init() {
        definitions = [
            .graphite: AppearanceDefinition(
                isDark: true, opposite: .day, colors: .graphite, terminal: .graphite, depth: .graphite, inactiveScrim: 0.48,
                scrim: Scrim(blur: 12, tint: 0.60), paletteSelection: .hairlineActive),
            .day: AppearanceDefinition(
                isDark: false, opposite: .graphite, colors: .day, terminal: .day, depth: .day, inactiveScrim: 0.30,
                scrim: Scrim(blur: 12, tint: 0.55), paletteSelection: .hairline),
        ]
        order = [(.graphite, true), (.day, true)]
    }

    var listed: [Appearance] { lock.withLock { order.filter(\.listed).map(\.appearance) } }
    var all: [Appearance] { lock.withLock { order.map(\.appearance) } }

    func register(_ appearance: Appearance, _ definition: AppearanceDefinition, listed: Bool) -> Appearance {
        lock.withLock {
            guard definitions[appearance] == nil else { return appearance }
            definitions[appearance] = definition
            order.append((appearance, listed))
            return appearance
        }
    }

    func definition(_ appearance: Appearance) -> AppearanceDefinition {
        lock.withLock { definitions[appearance] ?? definitions[.graphite]! }
    }
}
