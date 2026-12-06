/// pli follows the system between the two unless a setting pins one (SPEC 15.1).
public enum Appearance: Sendable, CaseIterable {
    case graphite
    case day
}

extension Appearance {
    /// What a program that asks the terminal for its color scheme is told (SPEC 8.6).
    public var isDark: Bool {
        switch self {
        case .graphite: true
        case .day: false
        }
    }
}

extension Appearance {
    /// The other palette: the sidebar's plate sets the wordmark in it (SPEC 11.4).
    public var opposite: Appearance {
        switch self {
        case .graphite: .day
        case .day: .graphite
        }
    }
}
