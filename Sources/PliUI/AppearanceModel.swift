import AppKit
import PliDesign

/// Where the palette reaches AppKit's own chrome. The app sets `NSApp`, and tests record what they are handed.
@MainActor
public protocol SystemAppearanceSource: AnyObject {
    /// The palette the system draws in before pli hands it one.
    var appearance: Appearance { get }
    /// Takes pli's palette, so the chrome the system draws, such as alerts and menus, matches it.
    func follow(_ appearance: Appearance)
}

/// `NSApp.appearance`, dark for any dark palette and light for the rest.
@MainActor
public final class ApplicationAppearance: SystemAppearanceSource {
    private let application: NSApplication

    public init(_ application: NSApplication = .shared) {
        self.application = application
    }

    public var appearance: Appearance { Appearance(application.effectiveAppearance) }

    public func follow(_ appearance: Appearance) {
        let wanted = NSAppearance(named: appearance.isDark ? .darkAqua : .aqua)
        if application.appearance?.name != wanted?.name { application.appearance = wanted }
    }
}

/// The palette pli draws in now. The room on screen decides it, Day for Work and Graphite for Personal, so the owner never
/// chooses one (SPEC 11.13). Until the first room shows, it is the system's.
@MainActor
public final class AppearanceModel {
    public private(set) var appearance: Appearance
    private let system: any SystemAppearanceSource
    private let observers = Observers<Appearance>()

    public convenience init() {
        self.init(system: ApplicationAppearance())
    }

    public init(system: any SystemAppearanceSource) {
        self.system = system
        appearance = system.appearance
    }

    /// The tokens of the current appearance.
    public var tokens: AppearanceTokens { .of(appearance) }

    /// Shows `appearance` everywhere pli draws, and in the system's chrome.
    public func show(_ appearance: Appearance) {
        system.follow(appearance)
        guard appearance != self.appearance else { return }
        self.appearance = appearance
        observers.notify(appearance)
    }

    /// Calls `handler` after each change of the appearance, until the observation is cancelled or let go.
    public func observe(_ handler: @escaping @MainActor (Appearance) -> Void) -> Observation {
        observers.add(handler)
    }
}
